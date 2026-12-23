"""Base dos modelos de cenário do AnyFire (Blender 5.2, sem janela): acumulador de malha, peças (viga, tábua, tubo,
fita, cartão), materiais com as texturas de build/tex, oclusão por vértice e exportação em GLB.

Tudo em metros, Z para cima (o glTF sai com Y para cima: Godot (x, y, z) = Blender (x, z, -y)). As UV repetem a textura
na escala real dela, então a densidade de detalhe é a mesma em qualquer peça. A cor por vértice (COLOR_0) guarda a
oclusão larga e a variação de tom de cada peça e multiplica o albedo (o Godot liga isso sozinho ao importar).
"""

import json
import math
import os
import random
import struct
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector, noise
from mathutils.bvhtree import BVHTree

sys.dont_write_bytecode = True
AQUI = os.path.dirname(os.path.abspath(__file__))
RAIZ = os.path.normpath(os.path.join(AQUI, "..", "..", ".."))
TEX = os.path.join(AQUI, "build", "tex")
SAIDA = os.path.join(RAIZ, "assets", "models", "anyfire")

# metros por repetição de cada textura
ESCALA = {"palha_teto": 1.5, "reboco": 2.0, "pedra_seca": 1.6, "casca": 0.8, "feno": 0.8, "juta": 0.25, "tabua": 0.6,
          "carvalho": 0.7, "madeira_seca": 0.7, "rocha": 1.2, "calcario": 1.0, "ferro": 0.5}

Z = Vector((0, 0, 1))


def V(*a):
    return Vector(a)


def sstep(a, b, x):
    t = min(max((x - a) / (b - a), 0.0), 1.0)
    return t * t * (3 - 2 * t)


def mix(a, b, t):
    return a + (b - a) * t


def ruido(p, s=1.0, semente=0.0):
    return noise.noise(Vector((p[0] * s + semente * 7.13, p[1] * s - semente * 3.7, p[2] * s + semente * 1.9)))


def fbm(p, s=1.0, semente=0.0, n=4):
    r, a, t = 0.0, 1.0, 0.0
    for i in range(n):
        r += a * ruido(p, s * 2 ** i, semente + i * 1.7)
        t += a
        a *= 0.5
    return r / t


class Altura:
    """Lê a altura de uma textura (build/tex/<nome>_altura.png) em metros de UV, com repetição."""

    def __init__(self, nome):
        im = bpy.data.images.load(os.path.join(TEX, nome + "_altura.png"))
        im.colorspace_settings.name = "Non-Color"
        w, h = im.size
        a = np.empty(w * h * 4, dtype=np.float32)
        im.pixels.foreach_get(a)
        self.a = a.reshape(h, w, 4)[..., 0]
        self.n = w
        bpy.data.images.remove(im)

    def __call__(self, u, v):
        x, y = (u % 1.0) * self.n, (v % 1.0) * self.n
        x0, y0 = int(x), int(y)
        fx, fy = x - x0, y - y0
        a, n = self.a, self.n
        p = lambda i, j: float(a[j % n, i % n])
        return (mix(mix(p(x0, y0), p(x0 + 1, y0), fx), mix(p(x0, y0 + 1), p(x0 + 1, y0 + 1), fx), fy) - 0.5) * 2


class Malha:
    """Acumula peças numa malha só. Cada face tem material, UV por canto e cor por vértice."""

    def __init__(self):
        self.v, self.cor, self.f, self.uv, self.mat, self.nor = [], [], [], [], [], {}

    def add(self, verts, faces, uvs, cor=(1, 1, 1), mat=0, normais=None):
        b = len(self.v)
        self.v.extend(Vector(p) for p in verts)
        if cor and isinstance(cor[0], (int, float)):
            cor = [cor] * len(verts)
        self.cor.extend(cor)
        if normais is not None:
            for i, n in enumerate(normais):
                self.nor[b + i] = Vector(n).normalized()
        for f, u in zip(faces, uvs):
            self.f.append(tuple(b + i for i in f))
            self.uv.append(u)
            self.mat.append(mat)
        return b

    def tris(self):
        return sum(len(f) - 2 for f in self.f)

    def objeto(self, nome, materiais, angulo=38.0):
        me = bpy.data.meshes.new(nome)
        me.from_pydata(self.v, [], self.f)
        me.materials.clear()
        for m in materiais:
            me.materials.append(m)
        me.polygons.foreach_set("material_index", self.mat)
        uv = me.uv_layers.new(name="UVMap")
        uv.data.foreach_set("uv", [c for f in self.uv for p in f for c in p])
        ca = me.color_attributes.new(name="Cor", type="FLOAT_COLOR", domain="CORNER")
        ca.data.foreach_set("color", [c for f in self.f for i in f for c in (*self.cor[i], 1.0)])
        me.color_attributes.active_color = ca
        me.color_attributes.render_color_index = 0
        me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))
        me.update()
        if angulo < 179:
            me.set_sharp_from_angle(angle=math.radians(angulo))
        ob = bpy.data.objects.new(nome, me)
        bpy.context.scene.collection.objects.link(ob)
        if self.nor:
            cn = [Vector(n) for n in (c.vector for c in me.corner_normals)]
            for li, l in enumerate(me.loops):
                if l.vertex_index in self.nor:
                    cn[li] = self.nor[l.vertex_index]
            me.normals_split_custom_set(cn)
        me.validate(verbose=False)
        return ob


# ---------------------------------------------------------------- peças

def referencial(t, cima=None):
    t = t.normalized()
    if cima is None or abs(t.dot(Vector(cima).normalized())) > 0.98:
        cima = Vector((0, 0, 1)) if abs(t.z) < 0.9 else Vector((0, 1, 0))
    lado = t.cross(Vector(cima)).normalized()
    return lado, lado.cross(t).normalized()


def viga(M, p0, p1, larg, alt, tex, cima=None, cham=0.012, passo=0.45, torto=0.006, tom=1.0, mat=0, rng=random,
         afina=1.0, arco=0.0, tampa=0.72, quina=0.0):
    """Peça de madeira de p0 a p1: seção retangular chanfrada, veio ao longo do comprimento, faces que ondulam.
    `larg` é a medida no eixo lateral, `alt` no eixo `cima`. `arco`: flecha no sentido de `cima` (escora curva).
    `quina`: quanto lascar as arestas."""
    p0, p1 = Vector(p0), Vector(p1)
    comp = (p1 - p0).length
    t = (p1 - p0) / comp
    lado, up = referencial(t, cima)
    n = max(1, int(round(comp / passo)))
    s = rng.uniform(0, 100)
    c = min(cham, larg * 0.3, alt * 0.3)
    w, h = larg / 2, alt / 2
    sec = [(-w + c, -h), (w - c, -h), (w, -h + c), (w, h - c), (w - c, h), (-w + c, h), (-w, h - c), (-w, -h + c)]
    per = [0.0]
    for i in range(8):
        a, b = sec[i], sec[(i + 1) % 8]
        per.append(per[-1] + math.hypot(b[0] - a[0], b[1] - a[1]))
    esc = ESCALA[tex]
    u0, v0 = rng.random(), rng.random()
    vs, fs, uvs, cs = [], [], [], []
    tons = tom if isinstance(tom, tuple) else (tom, tom, tom)
    for j in range(n + 1):
        f = j / n
        o = p0 + t * (comp * f) + up * (arco * 4 * f * (1 - f))
        k = mix(1.0, afina, f)
        for i, (a, b) in enumerate(sec):
            q = Vector((a * 9 + s, b * 9, comp * f * 1.7))
            da = torto * noise.noise(q + Vector((3, 0, 0)))
            db = torto * noise.noise(q + Vector((0, 7, 1)))
            lasca = 1.0 - quina * max(0.0, noise.noise(Vector((i // 2 * 5.1 + s, 2.0, comp * f * 6))))
            vs.append(o + lado * (a * k * lasca + da) + up * (b * k * lasca + db))
            cs.append(tons)
    for j in range(n):
        for i in range(8):
            i2 = (i + 1) % 8
            # (lado, cima, t) é um triedro esquerdo: a volta da secção é horária vista da ponta
            fs.append((j * 8 + i, j * 8 + 8 + i, j * 8 + 8 + i2, j * 8 + i2))
            a, b = u0 + per[i] / esc, u0 + per[i + 1] / esc
            va, vb = v0 + comp * j / n / esc, v0 + comp * (j + 1) / n / esc
            uvs.append(((a, va), (a, vb), (b, vb), (b, va)))
    M.add(vs, fs, uvs, cs, mat)
    # topos: vértices próprios (aresta viva) e um pouco mais escuros
    for ini in (True, False):
        anel = vs[:8] if ini else vs[-8:]
        idx = tuple(range(8)) if ini else tuple(range(8))[::-1]
        uvc = [(u0 + sec[i][0] / esc * 0.6, v0 + sec[i][1] / esc * 0.25) for i in idx]
        M.add(anel, [idx], [uvc], tuple(x * tampa for x in tons), mat)


def quadros(pts):
    """Referenciais de transporte paralelo ao longo de uma linha."""
    n = len(pts)
    tg = [(pts[min(i + 1, n - 1)] - pts[max(i - 1, 0)]).normalized() for i in range(n)]
    a, _ = referencial(tg[0])
    out = []
    for i in range(n):
        if i:
            a = tg[i - 1].rotation_difference(tg[i]) @ a      # menor rotação: não torce nem em curva fechada
        a = (a - tg[i] * a.dot(tg[i])).normalized()
        out.append((a, tg[i].cross(a).normalized()))
    return tg, out


def tubo(M, pts, raios, lados, tex, mat=0, cor=(1, 1, 1), rng=random, relevo=0.0, altura=None, v0=None, ponta=True,
         base=False, amassa=0.0, forma=None, cor_f=None, volta_min=1, escala=None, atlas=None, disco=None):
    """Tubo ao longo de pontos (galho, tora, corda). A textura dá um número inteiro de voltas; `relevo` desloca pela
    altura da textura; `forma(j, th)` devolve um fator de raio; `cor_f(p)` a cor do vértice.
    `atlas`: (u0, u1), faixa da textura que dá a volta no tubo; `disco`: (u, v, raio), topo de tora no atlas."""
    pts = [Vector(p) for p in pts]
    tg, qd = quadros(pts)
    esc = escala or ESCALA[tex]
    voltas = max(volta_min, round(2 * math.pi * raios[0] / esc))
    v0 = rng.random() if v0 is None else v0
    u0 = rng.random()
    s = rng.uniform(0, 100)
    vs, cs, vv = [], [], []
    comp = 0.0
    for j, (p, r) in enumerate(zip(pts, raios)):
        if j:
            comp += (p - pts[j - 1]).length
        # a escala em v acompanha a de u (o raio muda ao longo do galho)
        vv.append(v0 + comp / esc)
        a, b = qd[j]
        for i in range(lados):
            th = 2 * math.pi * i / lados
            d = a * math.cos(th) + b * math.sin(th)
            rr = r * (forma(j, th) if forma else 1.0)
            if amassa:
                rr *= 1 + amassa * noise.noise(Vector((math.cos(th) * 1.3 + s, math.sin(th) * 1.3, comp * 2.2 / max(r, 0.02) * 0.2)))
            if altura:
                rr += relevo * min(1.0, r / 0.10) * altura(u0 + voltas * i / lados, vv[-1])     # some na ponta fina
            q = p + d * rr
            vs.append(q)
            cs.append(cor_f(q) if cor_f else cor)
    fs, uvs = [], []
    n = len(pts)
    for j in range(n - 1):
        for i in range(lados):
            k = (i + 1) % lados
            fs.append((j * lados + i, j * lados + k, (j + 1) * lados + k, (j + 1) * lados + i))
            a, b = u0 + voltas * i / lados, u0 + voltas * (i + 1) / lados
            if atlas:
                a, b = mix(*atlas, i / lados), mix(*atlas, (i + 1) / lados)
            uvs.append(((a, vv[j]), (b, vv[j]), (b, vv[j + 1]), (a, vv[j + 1])))
    M.add(vs, fs, uvs, cs, mat)
    for ligar, j, ini in ((base, 0, True), (ponta, n - 1, False)):
        if not ligar:
            continue
        anel = vs[j * lados:(j + 1) * lados]
        idx = tuple(range(lados))
        idx = idx[::-1] if ini else idx
        uvc = [(u0 + 0.5 * raios[j] / esc * math.cos(2 * math.pi * i / lados),
                v0 + 0.5 * raios[j] / esc * math.sin(2 * math.pi * i / lados)) for i in idx]
        if disco:
            uvc = [(disco[0] + disco[2] * math.cos(2 * math.pi * i / lados), disco[1] + disco[2] * math.sin(2 * math.pi * i / lados)) for i in idx]
        cc = tuple(c * 0.8 for c in cs[j * lados])
        M.add(anel, [idx], [uvc], cc, mat)


def grade(M, nu, nv, pos, uv, mat=0, cor=None, inverter=False, fecha_u=False):
    """Superfície (nu × nv faces): pos(i, j) → ponto, uv(i, j) → (u, v), cor(i, j, p) → tom."""
    W = nu if fecha_u else nu + 1
    vs, cs = [], []
    for j in range(nv + 1):
        for i in range(W):
            p = pos(i, j)
            vs.append(p)
            cs.append(cor(i, j, p) if cor else (1, 1, 1))
    fs, uvs = [], []
    for j in range(nv):
        for i in range(nu):
            k = (i + 1) % W
            f = (j * W + i, j * W + k, (j + 1) * W + k, (j + 1) * W + i)
            q = (uv(i, j), uv(i + 1, j), uv(i + 1, j + 1), uv(i, j + 1))
            if inverter:
                f, q = f[::-1], q[::-1]
            fs.append(f)
            uvs.append(q)
    M.add(vs, fs, uvs, cs, mat)
    return vs


def tufo(M, base, direcao, tam, rng, mat=0, tom=1.0, larg=None, curva=0.25, normal=None, face=None, cai=0.18, piso=None):
    """Cartão de palha solta (textura palha_fios, atlas 2 × 2): duas partes dobradas ao longo do comprimento."""
    d = Vector(direcao).normalized()
    larg = larg or tam
    # `face`: para onde o cartão olha (sem ela, sorteia)
    a, b = referencial(d, Vector(face) if face is not None else Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-1, 1))))
    q = rng.randrange(4)
    ox, oy = (q % 2) * 0.5, (q // 2) * 0.5
    vs, uv = [], []
    for j in range(3):
        f = j / 2
        c = Vector(base) + d * (tam * f) + b * (curva * tam * f * f * rng.uniform(0.6, 1.4)) + Vector((0, 0, -cai * tam * f * f))
        for i in (-1, 1):
            p = c + a * (i * larg / 2)
            if piso is not None and p.z < piso:
                p.z = piso + 0.004 * f
            vs.append(p)
            uv.append((ox + 0.25 + i * 0.245, 1 - (oy + 0.5) + 0.002 + f * 0.496))
    fs = [(0, 1, 3, 2), (2, 3, 5, 4)]
    # as duas faces são malha, com a mesma normal: num material de dupla face o Godot viraria a normal do verso
    n = Vector(normal).normalized() if normal is not None else Vector((0, 0, 1))
    g = (vs[1] - vs[0]).cross(vs[2] - vs[0]).normalized() * 0.001
    t = tom * rng.uniform(0.88, 1.1)
    for sinal in (1, -1):
        ff = fs if sinal > 0 else [f[::-1] for f in fs]
        M.add([v + g * sinal for v in vs], ff, [tuple(uv[i] for i in f) for f in ff],
              [(t * 0.72,) * 3] * 2 + [(t,) * 3] * 4, mat, normais=[n + d * 0.25] * 6)


def caixa_esfera(M, centro, meia, tex, rng, ruido_amp=0.06, sub=2, mat=0, tom=1.0, rot=None, potencia=4.0):
    """Pedra solta: icosfera levada para uma superelipse e deslocada por ruído. UV por projeção no eixo dominante."""
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=sub, radius=1.0)
    s = rng.uniform(0, 100)
    R = rot or Matrix.Identity(3)
    m = max(meia)
    for v in bm.verts:
        d = v.co.normalized()
        k = (abs(d.x) ** potencia + abs(d.y) ** potencia + abs(d.z) ** potencia) ** (-1 / potencia)
        p = d * k
        p *= 1 + ruido_amp * 2.0 * noise.noise(p * 1.3 + Vector((s, 0, 0))) + ruido_amp * noise.noise(p * 3.1 + Vector((0, s, 0)))
        v.co = R @ Vector((p.x * meia[0], p.y * meia[1], p.z * meia[2])) + Vector(centro)
    bm.normal_update()
    bm.verts.index_update()
    esc = ESCALA[tex]
    ou, ov = rng.random(), rng.random()
    vs = [v.co.copy() for v in bm.verts]
    fs, uvs = [], []
    for f in bm.faces:
        n = R.transposed() @ f.normal
        ax = max(range(3), key=lambda i: abs(n[i]) / 1.0)
        q = []
        for v in f.verts:
            l = R.transposed() @ (v.co - Vector(centro))
            c = (l.y, l.z) if ax == 0 else (l.x, l.z) if ax == 1 else (l.x, l.y)
            q.append((ou + c[0] / esc, ov + c[1] / esc))
        fs.append(tuple(v.index for v in f.verts))
        uvs.append(tuple(q))
    M.add(vs, fs, uvs, (tom, tom, tom) if not isinstance(tom, tuple) else tom, mat)
    bm.free()
    del m


# ---------------------------------------------------------------- materiais

def _imagem(arq, cor):
    p = os.path.join(TEX, arq)
    im = bpy.data.images.load(p, check_existing=True)
    im.colorspace_settings.name = "sRGB" if cor else "Non-Color"
    return im


def _achar(tex, mapa, meia=False):
    if meia:
        return f"meia/{tex}_{mapa}.jpg"
    for ext in (".jpg", ".png"):
        if os.path.exists(os.path.join(TEX, f"{tex}_{mapa}{ext}")):
            return f"{tex}_{mapa}{ext}"
    raise FileNotFoundError(f"{tex}_{mapa}: rode texturas.py antes")


def _gltf_saida(nt):
    nome = "glTF Material Output"
    g = bpy.data.node_groups.get(nome)
    if g is None:
        g = bpy.data.node_groups.new(nome, "ShaderNodeTree")
        g.interface.new_socket("Occlusion", in_out="INPUT", socket_type="NodeSocketFloat")
    n = nt.nodes.new("ShaderNodeGroup")
    n.node_tree = g
    return n


def material(nome, tex, corte=None, dupla=False, normal=1.0, meia=False):
    """Material PBR com as texturas build/tex/<tex>_*. `corte`: recorte por alfa (glTF MASK);
    `meia`: versão de 512 px (peças pequenas)."""
    m = bpy.data.materials.new(nome)
    m.use_nodes = True
    m.use_backface_culling = not dupla
    nt = m.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    alb = nt.nodes.new("ShaderNodeTexImage")
    alb.image = _imagem(_achar(tex, "albedo", meia), True)
    nt.links.new(alb.outputs["Color"], bsdf.inputs["Base Color"])
    if corte is not None:
        lt = nt.nodes.new("ShaderNodeMath")
        lt.operation = "LESS_THAN"
        lt.inputs[1].default_value = corte
        sub = nt.nodes.new("ShaderNodeMath")
        sub.operation = "SUBTRACT"
        sub.inputs[0].default_value = 1.0
        nt.links.new(alb.outputs["Alpha"], lt.inputs[0])
        nt.links.new(lt.outputs[0], sub.inputs[1])
        nt.links.new(sub.outputs[0], bsdf.inputs["Alpha"])
    orm = nt.nodes.new("ShaderNodeTexImage")
    orm.image = _imagem(_achar(tex, "orm", meia), False)
    sep = nt.nodes.new("ShaderNodeSeparateColor")
    nt.links.new(orm.outputs["Color"], sep.inputs["Color"])
    nt.links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])
    nt.links.new(sep.outputs["Blue"], bsdf.inputs["Metallic"])
    nt.links.new(sep.outputs["Red"], _gltf_saida(nt).inputs["Occlusion"])
    nor = nt.nodes.new("ShaderNodeTexImage")
    nor.image = _imagem(_achar(tex, "normal", meia), False)
    nm = nt.nodes.new("ShaderNodeNormalMap")
    nm.inputs["Strength"].default_value = normal
    nt.links.new(nor.outputs["Color"], nm.inputs["Color"])
    nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    return m


# ---------------------------------------------------------------- oclusão por vértice

def assar_ao(obs, dist=0.6, raios=28, minimo=0.38, chao=True, fora=(), recebe_fora=False):
    """Multiplica a cor de cada canto pela fração do hemisfério livre até `dist` metros (raio que bate perto pesa mais).
    `fora`: objetos (cartões) que não fazem sombra nem recebem."""
    vs, fs = [], []
    for ob in obs:
        if ob.name in fora:
            continue
        b = len(vs)
        vs.extend(v.co.copy() for v in ob.data.vertices)
        fs.extend(tuple(b + i for i in p.vertices) for p in ob.data.polygons)
    if chao:
        b = len(vs)
        L = 60
        vs.extend((Vector((-L, -L, -0.002)), Vector((L, -L, -0.002)), Vector((L, L, -0.002)), Vector((-L, L, -0.002))))
        fs.append((b, b + 1, b + 2, b + 3))
    bvh = BVHTree.FromPolygons(vs, fs)
    # direções de cosseno (espiral de Fibonacci no disco)
    dirs = []
    for i in range(raios):
        r = math.sqrt((i + 0.5) / raios)
        th = i * 2.399963
        dirs.append((r * math.cos(th), r * math.sin(th), math.sqrt(max(0, 1 - r * r))))
    for ob in obs:
        if ob.name in fora and not recebe_fora:
            continue
        me = ob.data
        ca = me.color_attributes["Cor"]
        cn = me.corner_normals
        cache = {}
        for li, l in enumerate(me.loops):
            n = cn[li].vector
            ch = (l.vertex_index, round(n.x, 1), round(n.y, 1), round(n.z, 1))
            ao = cache.get(ch)
            if ao is None:
                n = Vector(n)
                p = me.vertices[l.vertex_index].co + n * 0.006
                a, b = referencial(n)
                s = 0.0
                for x, y, z in dirs:
                    h = bvh.ray_cast(p, a * x + b * y + n * z, dist)
                    if h[0] is not None:
                        s += 1 - (h[3] / dist) ** 0.7
                ao = mix(minimo, 1.0, 1 - s / raios)
                cache[ch] = ao
            c = ca.data[li].color
            ca.data[li].color = (c[0] * ao, c[1] * ao, c[2] * ao, 1.0)


# ---------------------------------------------------------------- cena e exportação

def limpar():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.preferences.filepaths.save_version = 0


def exportar(obs, pasta, nome=None, blend=True):
    nome = nome or pasta
    dest = os.path.join(SAIDA, pasta)
    os.makedirs(dest, exist_ok=True)
    glb = os.path.join(dest, nome + ".glb")
    for ob in obs:
        bm = bmesh.new()
        bm.from_mesh(ob.data)
        del bm
    if blend:
        os.makedirs(os.path.join(AQUI, "blend"), exist_ok=True)
        bpy.ops.wm.save_as_mainfile(filepath=os.path.join(AQUI, "blend", nome + ".blend"), relative_remap=True, compress=True)
    for o in bpy.context.scene.objects:
        o.select_set(o in obs)
    bpy.context.view_layer.objects.active = obs[0]
    bpy.ops.export_scene.gltf(
        filepath=glb, export_format="GLB", use_selection=True, export_yup=True, export_apply=True,
        export_texcoords=True, export_normals=True, export_tangents=False, export_materials="EXPORT",
        export_image_format="AUTO", export_vertex_color="ACTIVE", export_all_vertex_colors=False,
        export_animations=False, export_skins=False, export_morph=False)
    print("GLB", glb, round(os.path.getsize(glb) / 1e6, 2), "MB")
    resumo(glb)


def ler_glb(caminho):
    with open(caminho, "rb") as f:
        d = f.read()
    n = struct.unpack("<I", d[12:16])[0]
    return json.loads(d[20:20 + n])


def resumo(glb):
    """Confere o GLB pelo próprio JSON: objetos, materiais, triângulos e caixa (já em coordenadas do Godot)."""
    j = ler_glb(glb)
    tot = 0
    g0, g1 = [1e9] * 3, [-1e9] * 3
    for nd in j["nodes"]:
        if "mesh" not in nd:
            continue
        me = j["meshes"][nd["mesh"]]
        lo, hi, t = [1e9] * 3, [-1e9] * 3, 0
        mats = []
        for p in me["primitives"]:
            a = j["accessors"][p["attributes"]["POSITION"]]
            lo = [min(x, y) for x, y in zip(lo, a["min"])]
            hi = [max(x, y) for x, y in zip(hi, a["max"])]
            t += j["accessors"][p["indices"]]["count"] // 3
            mats.append(j["materials"][p["material"]]["name"])
        tot += t
        g0 = [min(x, y) for x, y in zip(g0, lo)]
        g1 = [max(x, y) for x, y in zip(g1, hi)]
        extra = [k for k in ("translation", "rotation", "scale") if k in nd]
        print("  OBJ", nd["name"], mats, t, "tri", [round(x, 2) for x in lo], [round(x, 2) for x in hi],
              sorted(me["primitives"][0]["attributes"]), extra or "")
    print("  TOTAL", tot, "tri; caixa", [round(x, 2) for x in g0], [round(x, 2) for x in g1])
    for m in j["materials"]:
        print("  MAT", m["name"], m.get("alphaMode", "OPAQUE"), "corte", m.get("alphaCutoff"), "dupla", m.get("doubleSided", False),
              "ao" if "occlusionTexture" in m else "", "normal" if "normalTexture" in m else "")
    print("  IMG", [(i.get("name"), i["mimeType"]) for i in j.get("images", [])])
