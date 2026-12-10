"""Escudo medieval de ferro (alvo que derrete): escudo de cavaleiro (heater) numa estaca.

Rodar (sem janela):
    "D:\\Program Files\\Blender_5_2\\client\\blender.exe" -b --python tools/modelos/escudo.py

Gera assets/models/escudo/escudo.glb e escudo.blend. Medidas em metros; no Blender Z é para
cima (o glTF sai com +Y para cima). O dragão fica em -X: a frente do escudo olha para -X.

Peças (no plano YZ, escudo plano e centrado na origem):
- chapa de 1,6 m × 2,0 m com o contorno do escudo (topo reto, lados em arco até a ponta),
  4,5 cm de espessura (o jato chega com ~2 m de largura: o escudo tem de cobrir boa parte dele);
- borda saliente na frente (6,5 cm de espessura no total, 7 cm de largura);
- umbo (calota) de 40 cm no centro, saindo 9 cm para a frente;
- duas travessas atrás, onde a estaca se apoia.
Essas peças viram uma malha só no primeiro remesh por voxel (fino); depois a chapa é curvada
(convexa para -X), inclinada 8° para trás e levada para o centro a 1,35 m de altura. A estaca,
inclinada junto, vai até o chão (base plana em z = 0) e entra no segundo remesh, que une tudo
numa superfície só com a densidade final.
"""

import math
import os
import sys

import bmesh
import bpy
from mathutils import Vector

AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, AQUI)
import comum  # noqa: E402

RAIZ = os.path.normpath(os.path.join(AQUI, "..", ".."))
SAIDA = os.path.join(RAIZ, "assets", "models", "escudo")

LARGURA = 1.60
ALTURA = 2.00
Z_OMBRO = 0.29       # onde os lados retos começam a curvar (z local, centro = 0)
ESPESSURA = 0.045    # chapa
BORDA_LARG = 0.07
BORDA_FRENTE = 0.020  # quanto a borda sai à frente da chapa
BORDA_TRAS = 0.0     # e atrás
UMBO_RAIO = 0.20
UMBO_SAIDA = 0.09
CURVA = 0.09         # quanto as laterais ficam atrás do centro (convexo para -X)
INCLINACAO = math.radians(8.0)
CENTRO_Z = 1.35
ESTACA_LADO = 0.08
VOXEL_FINO = 0.008
VOXEL = 0.020        # densidade final: ~2 cm de aresta média, 12 a 30 mil vértices


def meia_largura(z):
    w = LARGURA / 2
    if z >= Z_OMBRO:
        return w
    s = min((Z_OMBRO - z) / (Z_OMBRO + ALTURA / 2), 1.0)
    return w * max(math.cos(s * math.pi / 2), 0.0)


def contorno(n=220):
    """Contorno do escudo no plano (y, z), anti-horário visto de -X, sem pontos repetidos."""
    topo = ALTURA / 2
    base = -ALTURA / 2
    pts = []
    # lado direito, de cima para baixo
    for i in range(n + 1):
        z = topo - (topo - base) * i / n
        pts.append((meia_largura(z), z))
    # ponta já incluída (y = 0); lado esquerdo de baixo para cima
    for i in range(n - 1, -1, -1):
        z = topo - (topo - base) * i / n
        pts.append((-meia_largura(z), z))
    # tira o ponto da ponta duplicado e pontos muito próximos
    limpo = []
    for p in pts:
        if not limpo or (Vector(p) - Vector(limpo[-1])).length > 1e-4:
            limpo.append(p)
    if (Vector(limpo[0]) - Vector(limpo[-1])).length < 1e-4:
        limpo.pop()
    return limpo


def deslocar(pts, d):
    """Desloca o contorno (convexo) d para fora (d > 0) ou para dentro (d < 0), em esquadria."""
    n = len(pts)
    area = sum(pts[i][0] * pts[(i + 1) % n][1] - pts[(i + 1) % n][0] * pts[i][1] for i in range(n))
    sentido = 1.0 if area > 0 else -1.0
    out = []
    for i in range(n):
        a = Vector(pts[i - 1])
        b = Vector(pts[i])
        c = Vector(pts[(i + 1) % n])
        t1 = (b - a).normalized()
        t2 = (c - b).normalized()
        n1 = Vector((t1.y, -t1.x)) * sentido
        n2 = Vector((t2.y, -t2.x)) * sentido
        m = (n1 + n2)
        if m.length < 1e-6:
            m = n1
        m.normalize()
        k = 1.0 / max(m.dot(n1), 0.3)
        out.append(tuple(b + m * d * k))
    return out


def prisma(pts, x0, x1, nome):
    bm = bmesh.new()
    frente = [bm.verts.new((x0, y, z)) for y, z in pts]
    tras = [bm.verts.new((x1, y, z)) for y, z in pts]
    bm.faces.new(frente)
    bm.faces.new(list(reversed(tras)))
    n = len(pts)
    for i in range(n):
        k = (i + 1) % n
        bm.faces.new((frente[i], tras[i], tras[k], frente[k]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return comum.objeto_de_bmesh(bm, nome)


def anel(fora, dentro, x0, x1, nome):
    """Prisma em anel entre dois contornos com o mesmo número de pontos (a borda do escudo)."""
    bm = bmesh.new()
    n = len(fora)
    fa = [bm.verts.new((x0, y, z)) for y, z in fora]
    fb = [bm.verts.new((x1, y, z)) for y, z in fora]
    da = [bm.verts.new((x0, y, z)) for y, z in dentro]
    db = [bm.verts.new((x1, y, z)) for y, z in dentro]
    for i in range(n):
        k = (i + 1) % n
        bm.faces.new((fa[i], fa[k], da[k], da[i]))  # frente
        bm.faces.new((fb[i], db[i], db[k], fb[k]))  # trás
        bm.faces.new((fa[i], fb[i], fb[k], fa[k]))  # parede de fora
        bm.faces.new((da[i], da[k], db[k], db[i]))  # parede de dentro
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return comum.objeto_de_bmesh(bm, nome)


def caixa(x0, x1, y0, y1, z0, z1, nome):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co = Vector((
            x0 if v.co.x < 0 else x1,
            y0 if v.co.y < 0 else y1,
            z0 if v.co.z < 0 else z1,
        ))
    return comum.objeto_de_bmesh(bm, nome)


def umbo():
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=48, v_segments=24, radius=UMBO_RAIO)
    for v in bm.verts:
        v.co.x = v.co.x * (UMBO_SAIDA / UMBO_RAIO) - ESPESSURA / 2
    return comum.objeto_de_bmesh(bm, "umbo")


def estaca(base_x, topo_local_z):
    """Barra quadrada inclinada junto com o escudo, da base plana em z = 0 até atrás do escudo."""
    d = Vector((math.sin(INCLINACAO), 0.0, math.cos(INCLINACAO)))  # eixo do escudo inclinado
    nx = Vector((math.cos(INCLINACAO), 0.0, -math.sin(INCLINACAO)))  # normal das costas
    centro = Vector((0.0, 0.0, CENTRO_Z))
    # eixo da estaca: paralelo ao escudo, encostado nas costas (entra 0,5 cm nelas)
    p0 = centro + nx * (ESPESSURA / 2 + ESTACA_LADO / 2 - 0.005)
    topo = p0 + d * topo_local_z
    t = (0.0 - p0.z) / d.z
    base = p0 + d * t
    h = ESTACA_LADO / 2
    bm = bmesh.new()
    vs = []
    for c in (base, topo):
        for sy in (-1, 1):
            for sx in (-1, 1):
                vs.append(bm.verts.new((c.x + sx * h, sy * h, c.z)))
    bmesh.ops.convex_hull(bm, input=vs)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return comum.objeto_de_bmesh(bm, "estaca")


def main():
    comum.limpar_cena()
    os.makedirs(SAIDA, exist_ok=True)

    pts = contorno()
    x_frente = -ESPESSURA / 2
    x_tras = ESPESSURA / 2
    chapa = prisma(pts, x_frente, x_tras, "chapa")

    # borda: anel entre o contorno (um pouco para fora) e o contorno recuado 7 cm
    borda = anel(deslocar(pts, 0.004), deslocar(pts, -BORDA_LARG),
                 x_frente - BORDA_FRENTE, x_tras + BORDA_TRAS, "borda")

    bossa = umbo()
    # travessas atrás (a estaca se apoia nelas); entram 0,5 cm na chapa
    trav = [
        caixa(x_tras - 0.005, x_tras + 0.040, -0.55, 0.55, -0.04, 0.04, "travessa1"),
        caixa(x_tras - 0.005, x_tras + 0.040, -0.60, 0.60, 0.51, 0.59, "travessa2"),
    ]
    escudo = comum.juntar([chapa, borda, bossa] + trav, "escudo")
    comum.remesh_voxel(escudo, VOXEL_FINO)

    # curva convexa para -X (laterais para trás), inclinação para trás e altura do centro
    k = CURVA / (LARGURA / 2) ** 2
    ci, si = math.cos(INCLINACAO), math.sin(INCLINACAO)
    for v in escudo.data.vertices:
        x, y, z = v.co
        x += k * y * y
        # rotação em torno de Y: o topo vai para +X (para trás)
        xr = x * ci + z * si
        zr = -x * si + z * ci
        v.co = Vector((xr, y, zr + CENTRO_Z))

    # a estaca encosta nas costas pelo eixo do escudo (sem vão estreito entre ela e a chapa,
    # que o remesh fecharia pela metade) e atravessa as duas travessas
    est = estaca(0.0, 0.70)
    ob = comum.juntar([escudo, est], "escudo")
    comum.remesh_voxel(ob, VOXEL)
    comum.relaxar_tangencial(ob, iteracoes=4, fator=0.5)
    comum.triangular(ob)
    desloc = comum.assentar_no_chao(ob)
    # centro da frente da chapa e eixos do escudo, em coordenadas do glTF/Godot (x, z, -y do
    # Blender): é onde o TextureCraft põe o decalque do brasão (tools/modelos/escudo_texturecraft.json)
    frente = Vector((-math.cos(INCLINACAO), 0.0, math.sin(INCLINACAO)))
    cima = Vector((math.sin(INCLINACAO), 0.0, math.cos(INCLINACAO)))
    c = Vector((0.0, 0.0, CENTRO_Z)) + desloc + frente * (ESPESSURA / 2)
    g = lambda v: [round(v.x, 4), round(v.z, 4), round(-v.y, 4)]  # noqa: E731
    print("DECALQUE", {"position": g(c), "normal": g(frente), "up": g(cima)})
    comum.desembrulhar(ob)
    comum.material_simples(ob, "escudo", (0.12, 0.12, 0.13))
    for p in ob.data.polygons:
        p.use_smooth = True
    print("CHECAGEM_BLENDER", comum.checar(ob))
    glb = os.path.join(SAIDA, "escudo.glb")
    comum.exportar(ob, glb, os.path.join(SAIDA, "escudo.blend"))
    print("CHECAGEM_GLB", comum.checar_glb(glb))


main()
