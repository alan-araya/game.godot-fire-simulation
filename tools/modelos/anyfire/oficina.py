"""Oficina dos props do AnyFire: malha, UV, materiais procedurais, bake e exportação (Blender 5.2).

Cada prop é um módulo com `construir()`, que devolve um dicionário:
    pecas:   lista de `Malha` (cada uma vira um objeto do GLB, com o nome dado)
    mats:    {nome do material: função(Nos) -> (cor, rugosidade, metal, altura em metros)}
    origens: {nome da peça: origem no Blender} (opcional; sem isso a origem é 0,0,0)
    ancoras: {nome: (x, y, z) no Godot} (opcional; vai para o relatório)
`gerar.py` faz o resto: junta tudo, desdobra num atlas só, assa cor / normal / ORM no Cycles,
separa de novo em objetos, exporta o GLB com as texturas embutidas (JPEG), reimporta para conferir
e renderiza a prévia.

Eixos: tudo aqui é Blender (Z para cima). O glTF troca: Godot (x, y, z) = Blender (x, z, -y).
"""

import math
import os
import random
import subprocess

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector, noise

AQUI = os.path.dirname(os.path.abspath(__file__))
RAIZ = os.path.normpath(os.path.join(AQUI, "..", "..", ".."))
SAIDA = os.path.join(RAIZ, "addons", "anyfire", "props")
BUILD = os.path.join(AQUI, "build")
FERRO = os.path.join(RAIZ, "assets", "models", "tocha", "ref", "ferro_forjado.png")
MADEIRA = os.path.join(RAIZ, "assets", "models", "tocha", "ref", "madeira_cabo.png")
PANO = os.path.join(RAIZ, "assets", "models", "tocha", "ref", "pano_trama.png")
LAVRADA = os.path.join(RAIZ, "assets", "models", "tora", "ref", "madeira_lavrada.png")
MARTELADO = os.path.join(RAIZ, "assets", "models", "escudo", "ref", "ferro_martelado.png")
ROCHA = os.path.join(RAIZ, "assets", "textures", "rock.png")
DUAS_PI = 2 * math.pi


def godot(p):
    """Blender → Godot."""
    return (round(p[0], 4), round(p[2], 4), round(-p[1], 4))


def sstep(a, b, x):
    t = min(max((x - a) / (b - a), 0.0), 1.0)
    return t * t * (3 - 2 * t)


def ruido(p, escala=1.0, semente=0.0):
    return noise.noise(Vector(p) * escala + Vector((semente * 7.13, semente * 3.77, semente * 5.41)))


def rot(eixo, graus):
    return Matrix.Rotation(math.radians(graus), 4, eixo)


def mover(x, y=None, z=None):
    return Matrix.Translation(Vector(x) if y is None else Vector((x, y, z)))


def alinhar(origem, direcao, giro=0.0):
    """Matriz que leva o eixo Z local para `direcao`, com a origem em `origem`."""
    q = Vector(direcao).normalized().to_track_quat("Z", "Y")
    return Matrix.Translation(Vector(origem)) @ q.to_matrix().to_4x4() @ Matrix.Rotation(giro, 4, "Z")


# ---- formas: devolvem (vértices, faces, costuras) em coordenadas locais ------------------------

def torno(perfil, n=32, fechado=False, tampas=(True, True), fn=None):
    """Gira o perfil [(raio, z)] em volta de Z. `fechado` liga o fim ao começo (parede com
    espessura). `fn(r, z, ang, j) -> (r, z)` deforma cada ponto. Raio 0 vira polo."""
    vs, aneis, cost = [], [], set()
    for j, (r, z) in enumerate(perfil):
        if r <= 1e-7:
            vs.append(Vector((0, 0, z)))
            aneis.append([len(vs) - 1])
            continue
        anel = []
        for i in range(n):
            a = DUAS_PI * i / n
            rr, zz = fn(r, z, a, j) if fn else (r, z)
            vs.append(Vector((rr * math.cos(a), rr * math.sin(a), zz)))
            anel.append(len(vs) - 1)
        aneis.append(anel)
    fs = []
    m = len(aneis)
    for j in range(m if fechado else m - 1):
        a, b = aneis[j], aneis[(j + 1) % m]
        if len(a) == 1 and len(b) == 1:
            continue
        cost.add((a[0], b[0]))
        for i in range(n):
            k = (i + 1) % n
            if len(a) == 1:
                fs.append((a[0], b[k], b[i]))
            elif len(b) == 1:
                fs.append((a[i], a[k], b[0]))
            else:
                fs.append((a[i], a[k], b[k], b[i]))
    if not fechado:
        if tampas[0] and len(aneis[0]) > 1:
            fs.append(tuple(reversed(aneis[0])))
        if tampas[1] and len(aneis[-1]) > 1:
            fs.append(tuple(aneis[-1]))
    return vs, fs, cost


def helice(z0, z1, passo, n, fases, raio, onda=None):
    """Faixa enrolada em espiral (couro, pano, corda): `fases` = [(s, dr)], s de 0 a 1 dentro da
    volta; as fileiras da malha seguem a espiral, então o degrau da faixa fica nítido com poucos
    triângulos. `raio(z, ang)` é o corpo; as pontas ficam presas em z0 e z1 (cubra com argolas)."""
    k = len(fases)
    voltas = int(math.ceil((z1 - z0) / passo)) + 2
    total = voltas * n
    vs, fs = [], []
    for i in range(total + 1):
        a = DUAS_PI * i / n
        for s, dr in fases:
            z = z0 + passo * (i / n - 1.0 + s + (onda(a % DUAS_PI) if onda else 0.0))
            zz = min(max(z, z0), z1)
            r = max(raio(zz, a % DUAS_PI) + dr, 0.0008)
            vs.append(Vector((r * math.cos(a), r * math.sin(a), zz)))
    for i in range(total):
        for q in range(k):
            a, b = i * k + q, (i + 1) * k + q
            if q < k - 1:
                c, d = b + 1, a + 1
            elif i + n + 1 <= total:
                c, d = (i + 1 + n) * k, (i + n) * k
            else:
                continue
            ps = [vs[j] for j in (a, b, c, d)]
            if (ps[2] - ps[0]).cross(ps[3] - ps[1]).length > 1e-9:
                fs.append((a, b, c, d))
    usados = sorted({i for f in fs for i in f})
    mapa = {v: i for i, v in enumerate(usados)}
    return [vs[i] for i in usados], [tuple(mapa[i] for i in f) for f in fs], set()


def circulo(r, n, fase=0.0):
    return [(r * math.cos(DUAS_PI * i / n + fase), r * math.sin(DUAS_PI * i / n + fase)) for i in range(n)]


def retangulo(w, h, c=0.0):
    """Seção retangular com cantos chanfrados."""
    w, h = w / 2, h / 2
    if c <= 0:
        return [(-w, -h), (w, -h), (w, h), (-w, h)]
    return [(-w + c, -h), (w - c, -h), (w, -h + c), (w, h - c), (w - c, h), (-w + c, h), (-w, h - c), (-w, -h + c)]


def tubo(pts, secao, escala=None, torcao=None, cima=None, fechado=False):
    """Varre uma seção 2D ao longo de uma polilinha (transporte paralelo). A posição local fica com
    z = comprimento percorrido (o veio da madeira e os riscos do metal seguem a peça)."""
    pts = [Vector(p) for p in pts]
    m, n = len(pts), len(secao)
    tans = []
    for i in range(m):
        if fechado:
            t = pts[(i + 1) % m] - pts[i - 1]
        else:
            t = pts[min(i + 1, m - 1)] - pts[max(i - 1, 0)]
        tans.append(t.normalized())
    ref = Vector(cima) if cima is not None else (Vector((0, 0, 1)) if abs(tans[0].z) < 0.9 else Vector((1, 0, 0)))
    u = (ref - tans[0] * ref.dot(tans[0])).normalized()
    vs, lps, aneis, cost, s = [], [], [], set(), 0.0
    for i in range(m):
        if i:
            s += (pts[i] - pts[i - 1]).length
            if cima is not None:
                u = Vector(cima)
            u = (u - tans[i] * u.dot(tans[i])).normalized()
        v = tans[i].cross(u)
        f = i / (m - 1)
        e = escala(f) if escala else 1.0
        g = torcao(f) if torcao else 0.0
        cg, sg = math.cos(g), math.sin(g)
        anel = []
        for a, b in secao:
            x, y = (a * cg - b * sg) * e, (a * sg + b * cg) * e
            vs.append(pts[i] + v * x + u * y)
            lps.append(Vector((x, y, s)))
            anel.append(len(vs) - 1)
        aneis.append(anel)
    fs = []
    for j in range(m if fechado else m - 1):
        a, b = aneis[j], aneis[(j + 1) % m]
        cost.add((a[0], b[0]))
        for i in range(n):
            k = (i + 1) % n
            fs.append((a[i], a[k], b[k], b[i]))
    if not fechado:
        fs.append(tuple(reversed(aneis[0])))
        fs.append(tuple(aneis[-1]))
    return vs, fs, cost, lps


def de_bm(bm):
    bm.verts.index_update()
    r = [v.co.copy() for v in bm.verts], [tuple(v.index for v in f.verts) for f in bm.faces], set()
    bm.free()
    return r


def caixa(sx, sy, sz, chanfro=0.002, seg=1, fn=None, cortes=0):
    """Caixa centrada na origem com as arestas chanfradas."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Diagonal((sx, sy, sz, 1)))
    if chanfro > 0:
        bmesh.ops.bevel(bm, geom=bm.edges[:], offset=chanfro, segments=seg, profile=0.5, affect="EDGES")
    if cortes:
        eixo = max(range(3), key=lambda i: (sx, sy, sz)[i])
        longas = [e for e in bm.edges if abs((e.verts[0].co - e.verts[1].co)[eixo]) > (sx, sy, sz)[eixo] * 0.8]
        bmesh.ops.subdivide_edges(bm, edges=longas, cuts=cortes, use_grid_fill=True)
    if fn:
        for v in bm.verts:
            v.co = Vector(fn(v.co))
    return de_bm(bm)


def reduzir(bm, alvo):
    """Decimate até ~`alvo` triângulos."""
    me = bpy.data.meshes.new("tmp")
    bm.to_mesh(me)
    ob = bpy.data.objects.new("tmp", me)
    bpy.context.scene.collection.objects.link(ob)
    mod = ob.modifiers.new("d", "DECIMATE")
    mod.ratio = min(1.0, alvo / sum(len(p.vertices) - 2 for p in me.polygons))
    dg = bpy.context.evaluated_depsgraph_get()
    bm.clear()
    bm.from_mesh(ob.evaluated_get(dg).to_mesh())
    bpy.data.objects.remove(ob)


def furar(forma, ferramentas):
    """Diferença booleana: tira as `ferramentas` (lista de formas fechadas) da `forma` fechada."""
    def ob(nome, formas):
        bm = bmesh.new()
        for vs, fs in formas:
            b = [bm.verts.new(v) for v in vs]
            for f in fs:
                bm.faces.new([b[i] for i in f])
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        me = bpy.data.meshes.new(nome)
        bm.to_mesh(me)
        bm.free()
        o = bpy.data.objects.new(nome, me)
        bpy.context.scene.collection.objects.link(o)
        return o
    a, b = ob("a", [forma[:2]]), ob("b", [f[:2] for f in ferramentas])
    md = a.modifiers.new("furo", "BOOLEAN")
    md.operation, md.object, md.solver = "DIFFERENCE", b, "EXACT"
    md.use_self = True
    bm = bmesh.new()
    bm.from_mesh(a.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh())
    bpy.data.objects.remove(a)
    bpy.data.objects.remove(b)
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-5)
    return de_bm(bm)


def pedra(raio, semente, sub=3, planos=9, folga=(0.62, 0.9), rug=0.10, escala=(1, 1, 1), alvo=None):
    """Pedra: icosfera deformada por ruído e lascada por planos (projeta o que passa do plano)."""
    rnd = random.Random(semente)
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=sub, radius=1.0)
    ps = []
    for _ in range(planos):
        d = Vector((rnd.gauss(0, 1), rnd.gauss(0, 1), rnd.gauss(0, 1))).normalized()
        ps.append((d, rnd.uniform(*folga)))
    for v in bm.verts:
        p = v.co.copy()
        p *= 1.0 + 0.22 * ruido(p, 1.1, semente)
        for d, h in ps:
            k = p.dot(d) - h
            if k > 0:
                p -= d * k * 0.92
        p *= 1.0 + rug * ruido(p, 3.1, semente + 3) + rug * 0.5 * ruido(p, 7.0, semente + 9)
        v.co = Vector((p.x * escala[0], p.y * escala[1], p.z * escala[2])) * raio
    if alvo:
        reduzir(bm, alvo)
    return de_bm(bm)


def parafuso(r, h, lados=6):
    """Cabeça sextavada chanfrada (lados=6) ou rebite abaulado (lados>=8)."""
    if lados >= 8:
        return torno([(r, 0), (r * 0.92, h * 0.45), (r * 0.6, h * 0.85), (0, h)], lados, tampas=(True, False))
    return torno([(r, 0), (r, h * 0.78), (r * 0.82, h)], lados, tampas=(False, True))


def arco(centro, raio, a0, a1, n, eixo_u=(1, 0, 0), eixo_v=(0, 1, 0)):
    c, u, v = Vector(centro), Vector(eixo_u), Vector(eixo_v)
    return [c + u * (raio * math.cos(a0 + (a1 - a0) * i / n)) + v * (raio * math.sin(a0 + (a1 - a0) * i / n))
            for i in range(n + 1)]


def bezier(p0, p1, p2, p3, n):
    p0, p1, p2, p3 = map(Vector, (p0, p1, p2, p3))
    r = []
    for i in range(n + 1):
        t = i / n
        r.append(p0 * (1 - t) ** 3 + p1 * 3 * (1 - t) ** 2 * t + p2 * 3 * (1 - t) * t * t + p3 * t ** 3)
    return r


def catmull(pts, n):
    """Curva suave (Catmull-Rom) que passa por todos os pontos, com `n` trechos entre eles."""
    pts = [Vector(p) for p in pts]
    p = [pts[0] * 2 - pts[1]] + pts + [pts[-1] * 2 - pts[-2]]
    r = []
    for i in range(1, len(p) - 2):
        for k in range(n):
            t = k / n
            a, b, c, d = p[i - 1], p[i], p[i + 1], p[i + 2]
            r.append(0.5 * ((2 * b) + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t
                            + (3 * b - a - 3 * c + d) * t ** 3))
    r.append(pts[-1].copy())
    return r


class Malha:
    """Um objeto do GLB, montado por pedaços. Cada pedaço guarda a posição local (`lp`: o material
    segue a peça e não o mundo), um número aleatório (`rnd`: variação de cor por peça) e, nas faces
    com mais de 4 lados (tampas de tubos e tornos), `tag` = 1 (topo da madeira, por exemplo)."""

    def __init__(self, nome):
        self.nome = nome
        self.mats = []
        self.bm = bmesh.new()
        self.l_lp = self.bm.verts.layers.float_vector.new("lp")
        self.l_rnd = self.bm.verts.layers.float.new("rnd")
        self.l_uvm = self.bm.faces.layers.int.new("uvm")
        self.l_den = self.bm.faces.layers.float.new("den")
        self.l_tag = self.bm.faces.layers.float.new("tag")
        self.dado = random.Random(nome)

    def add(self, forma, mat, mtx=None, costurado=False, den=1.0, rnd=None, fn=None, tag=None):
        """`costurado`: UV pelas costuras (tornos e tubos longos); senão smart project. `den`:
        densidade de textura relativa. `fn(ponto, lp)` deforma depois da matriz. `tag`: valor
        único ou lista com um valor por face (senão, 1 nas tampas e 0 no resto)."""
        vs, fs, cost = forma[0], forma[1], forma[2]
        lps = forma[3] if len(forma) > 3 else vs
        if mat not in self.mats:
            self.mats.append(mat)
        mi = self.mats.index(mat)
        rnd = self.dado.random() if rnd is None else rnd
        mtx = mtx or Matrix.Identity(4)
        bvs = []
        for v, l in zip(vs, lps):
            p = mtx @ Vector(v)
            if fn:
                p = Vector(fn(p, l))
            b = self.bm.verts.new(p)
            b[self.l_lp] = Vector(l)
            b[self.l_rnd] = rnd
            bvs.append(b)
        novas = []
        for fi, f in enumerate(fs):
            try:
                bf = self.bm.faces.new([bvs[i] for i in f])
            except ValueError:
                continue
            bf.material_index = mi
            bf.smooth = True
            bf[self.l_uvm] = 1 if costurado else 0
            bf[self.l_den] = den
            bf[self.l_tag] = (1.0 if len(f) > 4 else 0.0) if tag is None else (tag[fi] if hasattr(tag, "__len__") else tag)
            novas.append(bf)
        if costurado:
            for a, b in cost:
                e = self.bm.edges.get((bvs[a], bvs[b]))
                if e:
                    e.seam = True
        bmesh.ops.recalc_face_normals(self.bm, faces=novas)
        return bvs

    def add_dois(self, casca, outras, mat_a, mat_b, den_b=0.7):
        """Casca com dois materiais e vértices comuns: `casca` = (vértices, faces, posições locais)
        no material A; `outras` = faces (dos mesmos vértices) no material B. Normais já orientadas."""
        vs, fs, lps = casca
        rnd = self.dado.random()
        bvs = []
        for v, l in zip(vs, lps):
            b = self.bm.verts.new(v)
            b[self.l_lp] = Vector(l)
            b[self.l_rnd] = rnd
            bvs.append(b)
        for mat, faces, den in ((mat_a, fs, 1.0), (mat_b, outras, den_b)):
            if mat not in self.mats:
                self.mats.append(mat)
            for f in faces:
                bf = self.bm.faces.new([bvs[i] for i in f])
                bf.material_index = self.mats.index(mat)
                bf.smooth = True
                bf[self.l_den] = den

    def tris(self):
        return sum(len(f.verts) - 2 for f in self.bm.faces)

    def objeto(self, angulo=40.0):
        bmesh.ops.triangulate(self.bm, faces=self.bm.faces[:], quad_method="BEAUTY", ngon_method="BEAUTY")
        self.bm.normal_update()
        for e in self.bm.edges:
            if len(e.link_faces) == 2 and e.link_faces[0][self.l_uvm] == 1 and e.calc_face_angle(0.0) > math.radians(52):
                e.seam = True
        me = bpy.data.meshes.new(self.nome)
        self.bm.to_mesh(me)
        self.bm.free()
        me.set_sharp_from_angle(angle=math.radians(angulo))
        ob = bpy.data.objects.new(self.nome, me)
        bpy.context.scene.collection.objects.link(ob)
        return ob


# ---- nós de material ---------------------------------------------------------------------------

class Nos:
    """Atalhos para montar o material procedural. Tudo aceita número, tupla ou soquete."""

    def __init__(self, mat):
        self.nt = mat.node_tree
        self._geo = None
        self._lp = None
        self.arredonda = 0.0015     # raio do nó Bevel (arredonda as quinas no mapa de normal)

    def no(self, tipo, **props):
        n = self.nt.nodes.new(tipo)
        for k, v in props.items():
            setattr(n, k, v)
        return n

    def por(self, soq, val):
        if val is None:
            return
        if isinstance(val, bpy.types.NodeSocket):
            self.nt.links.new(val, soq)
        elif hasattr(soq, "default_value"):
            if soq.type == "RGBA" and not hasattr(val, "__len__"):
                val = (val, val, val)
            if soq.type == "RGBA" and len(val) == 3:
                val = (*val, 1.0)
            soq.default_value = val

    def m(self, op, a, b=None, c=None, limita=False):
        n = self.no("ShaderNodeMath", operation=op, use_clamp=limita)
        for s, v in zip(n.inputs, (a, b, c)):
            self.por(s, v)
        return n.outputs[0]

    def soma(self, *xs):
        r = xs[0]
        for x in xs[1:]:
            r = self.m("ADD", r, x)
        return r

    def vezes(self, *xs):
        r = xs[0]
        for x in xs[1:]:
            r = self.m("MULTIPLY", r, x)
        return r

    def inv(self, a):
        return self.m("SUBTRACT", 1.0, a)

    def maior(self, a, b):
        return self.m("MAXIMUM", a, b)

    def menor(self, a, b):
        return self.m("MINIMUM", a, b)

    def v(self, op, a, b):
        n = self.no("ShaderNodeVectorMath", operation=op)
        self.por(n.inputs[0], a)
        self.por(n.inputs[1], b)
        return n.outputs["Value"] if op in ("LENGTH", "DOT_PRODUCT", "DISTANCE") else n.outputs["Vector"]

    def pos(self):
        if self._geo is None:
            self._geo = self.no("ShaderNodeNewGeometry")
        return self._geo.outputs["Position"]

    def normal(self):
        self.pos()
        return self._geo.outputs["Normal"]

    def atributo(self, nome, saida="Vector"):
        return self.no("ShaderNodeAttribute", attribute_name=nome).outputs[saida]

    def lp0(self):
        """Posição local da peça."""
        return self.atributo("lp")

    def lp(self):
        """Posição local deslocada por peça (cada uma pega outro pedaço da textura e do ruído)."""
        if self._lp is None:
            r = self.rnd()
            d = self.junta(self.m("MULTIPLY", r, 37.3), self.m("MULTIPLY", r, 71.9), self.m("MULTIPLY", r, 13.7))
            self._lp = self.v("ADD", self.atributo("lp"), d)
        return self._lp

    def tag(self):
        return self.atributo("tag", "Fac")

    def rnd(self):
        return self.atributo("rnd", "Fac")

    def sep(self, vec):
        n = self.no("ShaderNodeSeparateXYZ")
        self.por(n.inputs[0], vec)
        return n.outputs[0], n.outputs[1], n.outputs[2]

    def junta(self, x, y, z):
        n = self.no("ShaderNodeCombineXYZ")
        for s, a in zip(n.inputs, (x, y, z)):
            self.por(s, a)
        return n.outputs[0]

    def ruido(self, vec, escala, det=4.0, rug=0.55, dist=0.0):
        n = self.no("ShaderNodeTexNoise")
        self.por(n.inputs["Vector"], vec)
        self.por(n.inputs["Scale"], escala)
        self.por(n.inputs["Detail"], det)
        self.por(n.inputs["Roughness"], rug)
        self.por(n.inputs["Distortion"], dist)
        return n.outputs[0]

    def voronoi(self, vec, escala, tipo="F1", acaso=1.0, saida="Distance"):
        n = self.no("ShaderNodeTexVoronoi", feature=tipo)
        self.por(n.inputs["Vector"], vec)
        self.por(n.inputs["Scale"], escala)
        self.por(n.inputs["Randomness"], acaso)
        return n.outputs[saida]

    def faixa(self, x, a, b, c=0.0, d=1.0):
        """De a..b para c..d com curva suave, limitado."""
        n = self.no("ShaderNodeMapRange", interpolation_type="SMOOTHSTEP")
        for s, val in zip(n.inputs, (x, a, b, c, d)):
            self.por(s, val)
        return n.outputs[0]

    def cor(self, a, b, f, modo="MIX"):
        n = self.no("ShaderNodeMix", data_type="RGBA", blend_type=modo)
        s = {i.identifier: i for i in n.inputs}
        self.por(s["Factor_Float"], f)
        self.por(s["A_Color"], a)
        self.por(s["B_Color"], b)
        return next(o for o in n.outputs if o.identifier == "Result_Color")

    def num(self, a, b, f):
        n = self.no("ShaderNodeMix", data_type="FLOAT")
        s = {i.identifier: i for i in n.inputs}
        self.por(s["Factor_Float"], f)
        self.por(s["A_Float"], a)
        self.por(s["B_Float"], b)
        return next(o for o in n.outputs if o.identifier == "Result_Float")

    def rampa(self, x, paradas):
        n = self.no("ShaderNodeValToRGB")
        self.por(n.inputs[0], x)
        el = n.color_ramp.elements
        while len(el) < len(paradas):
            el.new(0.5)
        for e, (p, c) in zip(el, paradas):
            e.position = p
            e.color = (*c, 1.0) if hasattr(c, "__len__") else (c, c, c, 1.0)
        return n.outputs[0]

    def foto(self, arq, vec, escala=1.0, caixa=True, nao_cor=False, saida="Color", ext="REPEAT"):
        im = bpy.data.images.load(arq, check_existing=True)
        if nao_cor:
            im.colorspace_settings.name = "Non-Color"
        n = self.no("ShaderNodeTexImage", image=im, extension=ext)
        if caixa:
            n.projection = "BOX"
            n.projection_blend = 0.3
        esc = escala if hasattr(escala, "__len__") else (escala,) * 3
        self.por(n.inputs["Vector"], self.v("MULTIPLY", vec, esc))
        return n.outputs[saida]

    def cinza(self, c):
        n = self.no("ShaderNodeRGBToBW")
        self.por(n.inputs[0], c)
        return n.outputs[0]

    def ajuste(self, c, sat=1.0, val=1.0, matiz=0.5):
        n = self.no("ShaderNodeHueSaturation")
        self.por(n.inputs["Color"], c)
        self.por(n.inputs["Hue"], matiz)
        self.por(n.inputs["Saturation"], sat)
        self.por(n.inputs["Value"], val)
        return n.outputs[0]

    def ocl(self, dist, dentro=False, am=8):
        """0 = ocluído (fresta); com `dentro`, 0 = quina viva."""
        n = self.no("ShaderNodeAmbientOcclusion", samples=am, inside=dentro)
        self.por(n.inputs["Distance"], dist)
        return n.outputs["AO"]

    def quina(self, dist, a=0.12, b=0.45):
        """Máscara das quinas vivas (desgaste): 1 na aresta."""
        return self.faixa(self.inv(self.ocl(dist, True)), a, b)

    def fresta(self, dist, a=0.25, b=0.75):
        """Máscara das frestas (sujeira): 1 no fundo."""
        return self.faixa(self.inv(self.ocl(dist)), a, b)


# ---- montagem, UV e bake -----------------------------------------------------------------------

def limpar():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.preferences.filepaths.save_version = 0


def so(obs):
    for o in bpy.context.scene.objects:
        o.select_set(False)
    for o in obs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = obs[0]


def pesar_normais(ob):
    so([ob])
    md = ob.modifiers.new("wn", "WEIGHTED_NORMAL")
    md.keep_sharp = True
    md.mode = "FACE_AREA"
    bpy.ops.object.modifier_apply(modifier=md.name)


def juntar(obs, nome):
    for i, o in enumerate(obs):
        at = o.data.attributes.new("peca", "INT", "FACE")
        at.data.foreach_set("value", [i] * len(o.data.polygons))
    so(obs)
    if len(obs) > 1:
        bpy.ops.object.join()
    ob = bpy.context.view_layer.objects.active
    ob.name = nome
    return ob


def ler_uv(me):
    u = np.zeros(len(me.loops) * 2, dtype=np.float32)
    me.uv_layers.active.data.foreach_get("uv", u)
    return u.reshape(-1, 2)


def desdobrar(ob, margem=0.0035, angulo=62.0):
    me = ob.data
    if not me.uv_layers:
        me.uv_layers.new(name="UVMap")
    so([ob])
    uvm = np.zeros(len(me.polygons), dtype=np.int32)
    me.attributes["uvm"].data.foreach_get("value", uvm)
    bpy.context.scene.tool_settings.use_uv_select_sync = True
    bpy.context.scene.tool_settings.mesh_select_mode = (False, False, True)
    for modo in (0, 1):
        if not (uvm == modo).any():
            continue
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="DESELECT")
        bpy.ops.object.mode_set(mode="OBJECT")
        me.polygons.foreach_set("select", (uvm == modo))
        bpy.ops.object.mode_set(mode="EDIT")
        if modo == 0:
            bpy.ops.uv.smart_project(angle_limit=math.radians(angulo), island_margin=0.002, area_weight=0.0,
                                     correct_aspect=True, scale_to_bounds=False)
        else:
            bpy.ops.uv.unwrap(method="ANGLE_BASED", margin=0.002)
        bpy.ops.object.mode_set(mode="OBJECT")
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.average_islands_scale()
    bpy.ops.object.mode_set(mode="OBJECT")
    den = np.zeros(len(me.polygons), dtype=np.float32)
    me.attributes["den"].data.foreach_get("value", den)
    lt = np.zeros(len(me.polygons), dtype=np.int32)
    me.polygons.foreach_get("loop_total", lt)
    uv = ler_uv(me) * np.repeat(den, lt)[:, None]
    me.uv_layers.active.data.foreach_set("uv", uv.ravel())
    me.update()
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.pack_islands(rotate=True, scale=True, margin_method="FRACTION", margin=margem, shape_method="CONCAVE")
    bpy.ops.object.mode_set(mode="OBJECT")
    u = ler_uv(me)
    t = u.reshape(-1, 3, 2)
    a = np.abs((t[:, 1, 0] - t[:, 0, 0]) * (t[:, 2, 1] - t[:, 0, 1])
               - (t[:, 2, 0] - t[:, 0, 0]) * (t[:, 1, 1] - t[:, 0, 1])) / 2
    return {"uv_min": round(float(u.min()), 3), "uv_max": round(float(u.max()), 3), "uso": round(float(a.sum()), 3)}


def montar_material(nome, fn, ao_dist):
    """Material procedural completo (Principled) mais as saídas que o bake emite."""
    mat = bpy.data.materials.new(nome)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    ns = Nos(mat)
    cor, rug, metal, alt = fn(ns)
    saida = ns.no("ShaderNodeOutputMaterial")
    bsdf = ns.no("ShaderNodeBsdfPrincipled")
    ns.por(bsdf.inputs["Base Color"], cor)
    ns.por(bsdf.inputs["Roughness"], rug)
    ns.por(bsdf.inputs["Metallic"], metal)
    bump = ns.no("ShaderNodeBump")
    bump.inputs["Distance"].default_value = 1.0
    bump.inputs["Strength"].default_value = 1.0
    ns.por(bump.inputs["Height"], alt)
    if ns.arredonda > 0:
        bev = ns.no("ShaderNodeBevel", samples=6)
        bev.inputs["Radius"].default_value = ns.arredonda
        nt.links.new(bev.outputs[0], bump.inputs["Normal"])
    nt.links.new(bump.outputs[0], bsdf.inputs["Normal"])
    emi = ns.no("ShaderNodeEmission")
    rm = ns.no("ShaderNodeCombineColor")
    ns.por(rm.inputs[1], ns.m("ADD", rug, 0.0, limita=True))
    ns.por(rm.inputs[2], ns.m("ADD", metal, 0.0, limita=True))
    ao = ns.ocl(ao_dist, am=16)
    nt.links.new(bsdf.outputs[0], saida.inputs[0])
    return mat, {"cor": ns.cor(cor, cor, 0.0), "rm": rm.outputs[0], "ao": ao, "emi": emi, "bsdf": bsdf, "saida": saida}


def assar(ob, prop, passes, res, amostras):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.render.threads_mode = "FIXED"
    sc.render.threads = 18
    sc.cycles.use_denoising = False
    sc.cycles.samples = amostras
    sc.render.bake.margin = max(6, res // 128)
    sc.render.bake.margin_type = "EXTEND"
    sc.render.bake.use_clear = True
    pasta = os.path.join(BUILD, prop)
    os.makedirs(pasta, exist_ok=True)
    so([ob])
    for p in ("cor", "rm", "ao", "normal"):
        im = bpy.data.images.new("bake_" + p, res, res, alpha=False, float_buffer=False)
        im.colorspace_settings.name = "sRGB" if p == "cor" else "Non-Color"
        for slot in ob.material_slots:
            nt = slot.material.node_tree
            nos = passes[slot.material.name]
            alvo = nt.nodes.get("alvo") or nt.nodes.new("ShaderNodeTexImage")
            alvo.name = "alvo"
            alvo.image = im
            for n in nt.nodes:
                n.select = False
            alvo.select = True
            nt.nodes.active = alvo
            if p == "normal":
                nt.links.new(nos["bsdf"].outputs[0], nos["saida"].inputs[0])
            else:
                nt.links.new(nos[p], nos["emi"].inputs[0])
                nt.links.new(nos["emi"].outputs[0], nos["saida"].inputs[0])
        bpy.ops.object.bake(type="NORMAL" if p == "normal" else "EMIT")
        im.filepath_raw = os.path.join(pasta, p + ".png")
        im.file_format = "PNG"
        im.save()
    amb = {k: v for k, v in os.environ.items() if not k.upper().startswith("PYTHON")}
    subprocess.run(["python", os.path.join(AQUI, "empacotar.py"), pasta], check=True, env=amb)
    return {k: os.path.join(pasta, k + ".jpg") for k in ("albedo", "normal", "orm")}


def material_final(nome, tex):
    mat = bpy.data.materials.new(nome)
    mat.use_nodes = True
    mat.use_backface_culling = True
    nt = mat.node_tree
    bsdf = nt.nodes["Principled BSDF"]

    def img(k, cor):
        im = bpy.data.images.load(tex[k], check_existing=True)
        im.name = k
        im.colorspace_settings.name = "sRGB" if cor else "Non-Color"
        n = nt.nodes.new("ShaderNodeTexImage")
        n.image = im
        return n.outputs["Color"]

    nt.links.new(img("albedo", True), bsdf.inputs["Base Color"])
    sep = nt.nodes.new("ShaderNodeSeparateColor")
    nt.links.new(img("orm", False), sep.inputs[0])
    nt.links.new(sep.outputs[1], bsdf.inputs["Roughness"])
    nt.links.new(sep.outputs[2], bsdf.inputs["Metallic"])
    g = bpy.data.node_groups.get("glTF Material Output")
    if g is None:
        g = bpy.data.node_groups.new("glTF Material Output", "ShaderNodeTree")
        g.interface.new_socket("Occlusion", in_out="INPUT", socket_type="NodeSocketFloat")
    gn = nt.nodes.new("ShaderNodeGroup")
    gn.node_tree = g
    nt.links.new(sep.outputs[0], gn.inputs["Occlusion"])
    nm = nt.nodes.new("ShaderNodeNormalMap")
    nt.links.new(img("normal", False), nm.inputs["Color"])
    nt.links.new(nm.outputs[0], bsdf.inputs["Normal"])
    return mat


def separar(ob, nomes, origens):
    """Desfaz a junção: um objeto por peça, com a origem pedida e só os materiais que usa."""
    res = []
    for i, nome in enumerate(nomes):
        me = ob.data.copy()
        if "custom_normal" in me.attributes:
            me.attributes.remove(me.attributes["custom_normal"])
        bm = bmesh.new()
        bm.from_mesh(me)
        lp = bm.faces.layers.int["peca"]
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if f[lp] != i], context="FACES")
        o = Vector(origens.get(nome, (0, 0, 0)))
        bmesh.ops.translate(bm, verts=bm.verts[:], vec=-o)
        bm.to_mesh(me)
        bm.free()
        novo = bpy.data.objects.new(nome, me)
        novo.location = o
        bpy.context.scene.collection.objects.link(novo)
        res.append(novo)
    velha = ob.data
    bpy.data.objects.remove(ob)
    bpy.data.meshes.remove(velha)
    for novo, nome in zip(res, nomes):
        novo.name = nome
        novo.data.name = nome
        so([novo])
        bpy.ops.object.material_slot_remove_unused()
        pesar_normais(novo)
        for a in ("lp", "rnd", "uvm", "den", "tag", "peca"):
            if a in novo.data.attributes:
                novo.data.attributes.remove(novo.data.attributes[a])
    return res


def exportar(obs, caminho):
    os.makedirs(os.path.dirname(caminho), exist_ok=True)
    so(obs)
    bpy.ops.export_scene.gltf(
        filepath=caminho, export_format="GLB", use_selection=True, export_yup=True, export_apply=True,
        export_texcoords=True, export_normals=True, export_tangents=True, export_materials="EXPORT",
        export_image_format="AUTO", export_animations=False)
