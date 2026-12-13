"""Tocha de parede medieval: suporte de ferro forjado, cabo de madeira e ponta de pano com piche.

Rodar (sem janela):
    "D:\\Program Files\\Blender_5_2\\client\\blender.exe" -b --python tools/modelos/tocha.py
    bash tools/modelos/texturizar.sh tocha
    "D:\\Program Files\\Blender_5_2\\client\\blender.exe" -b --python tools/modelos/tocha.py -- --conferir

(o último só relê os GLBs finais e imprime a checagem: eixos, caixas, encaixe da ponta no
cabo e a malha da ponta soldada a 0,5 mm.)

Gera (só a malha, sem texturas; as texturas vêm do TextureCraft e entram no GLB final por
tools/modelos/tocha_montar.py, chamado por `bash tools/modelos/texturizar.sh tocha`):
- build/modelos/tocha_base.glb: "Suporte" (material tocha_ferro) e "Cabo" (tocha_madeira),
  a malha que o TextureCraft texturiza;
- assets/models/tocha/tocha_ponta.glb: só a "Ponta" (material tocha_ponta), o corpo que queima;
- assets/models/tocha/tocha.blend: as três peças;
- build/modelos/tocha_ponta_fibras.png: máscara das fibras soltas no espaço UV da ponta.

Referencial (o mesmo nos dois GLBs), em coordenadas do Godot (+Y para cima): a superfície da
parede é o plano z = 0, a tocha sai para +Z e a origem é o centro da chapa de fixação, na
superfície da parede. No Blender Z é para cima e o glTF troca os eixos (Godot x, y, z =
Blender x, z, -y): por isso toda a geometria é escrita aqui em coordenadas do Godot e
convertida por `gb()`: (x, y, z) do Godot → (x, -z, y) do Blender.

Peças:
- Suporte: chapa de 7 × 16 × 1 cm com dois cravos de cabeça piramidal, braço de barra quadrada
  que sai da parede até um colar (anel achatado de 4,8 cm de diâmetro interno, a 13 cm da
  parede), voluta na ponta de fora do colar e um braço de baixo que desce até um copo onde o
  pé do cabo se apoia. Tudo vira uma malha só (remesh por voxel), recebe marcas de martelo
  (ruído pela normal) e é reduzida (decimate).
- Cabo: bastão de 50 cm, 3,2 cm de diâmetro embaixo e 4 cm em cima, inclinado 20° da vertical
  com o topo mais longe da parede, passando pelo colar e com o pé no copo. Facetas leves de
  faca; UV própria (o lado ocupa u 0..0,25, v 0..1: com escala 4 no TextureCraft a textura
  fecha a volta sem emenda e repete 4 vezes no comprimento).
- Ponta: bojo de 8 cm de diâmetro e 13 cm de altura no topo do cabo, mesmo eixo, com faixas
  de pano enroladas em espiral (degrau de ~2,5 mm na borda de baixo de cada volta), caroços de
  piche e topo arredondado. A máscara das fibras soltas nas bordas das faixas sai da mesma
  espiral (`mascara_fibras`). Regras do Burnable: uma malha fechada (2-variedade, normais para
  fora), arestas de 3 a 4 mm, 4 a 8 mil vértices depois de soldar: remesh por voxel +
  relaxação tangencial + triangulação, UV por smart project, checagem de comum.py.
"""

import json
import math
import os
import random
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Vector, noise
from mathutils.bvhtree import BVHTree

AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, AQUI)
import comum  # noqa: E402

RAIZ = os.path.normpath(os.path.join(AQUI, "..", ".."))
SAIDA = os.path.join(RAIZ, "assets", "models", "tocha")
BUILD = os.path.join(RAIZ, "build", "modelos")

SEMENTE = 11
random.seed(SEMENTE)

# ---- eixo do cabo (coordenadas do Godot) -------------------------------------
INCL = math.radians(20.0)
EIXO = Vector((0.0, math.cos(INCL), math.sin(INCL)))      # do pé para o topo
EX = Vector((1.0, 0.0, 0.0))                               # perpendicular, ao longo da parede
EV = EIXO.cross(EX)                                        # perpendicular, para a parede e para cima
COMP = 0.50            # comprimento do cabo
TOPO_Y = 0.34          # altura do topo do cabo acima da origem
COLAR_Y = 0.03         # altura do centro do colar
COLAR_Z = 0.13         # distância do centro do colar à parede
T_COLAR = COMP - (TOPO_Y - COLAR_Y) / EIXO.y
BASE = Vector((0.0, COLAR_Y, COLAR_Z)) - EIXO * T_COLAR   # pé do cabo (t = 0)
R_PE, R_TOPO = 0.016, 0.020

# ---- ponta ---------------------------------------------------------------------
PONTA_T0 = 0.40        # onde começa o bojo, ao longo do cabo
PONTA_H = 0.13
PONTA_R = 0.040
PASSO = 0.024          # quanto a espiral sobe por volta (largura das faixas)
RELEVO = 0.0045
VOXEL_PONTA = 0.0034   # ~3,1 mm de aresta média depois de relaxar e triangular

# ---- suporte -----------------------------------------------------------------
VOXEL_SUPORTE = 0.0010
TRIS_SUPORTE = 24000


def gb(p):
    """Godot (x, y, z) → Blender (x, -z, y)."""
    return Vector((p[0], -p[2], p[1]))


def eixo(t):
    return BASE + EIXO * t


def r_cabo(t):
    return R_PE + (R_TOPO - R_PE) * t / COMP


def sstep(a, b, x):
    t = min(max((x - a) / (b - a), 0.0), 1.0)
    return t * t * (3 - 2 * t)


def fract(x):
    return x - math.floor(x)


# ---- construtores ------------------------------------------------------------

def malha_aneis(aneis, nome, tampa_ini=True, tampa_fim=True, polo_ini=None, polo_fim=None):
    """Malha de anéis (listas de pontos Godot, mesma quantidade) fechada nas pontas: por um
    polo (ponto dado) ou por uma n-gon plana."""
    bm = bmesh.new()
    vs = [[bm.verts.new(gb(p)) for p in anel] for anel in aneis]
    n = len(aneis[0])
    for j in range(len(vs) - 1):
        a, b = vs[j], vs[j + 1]
        for i in range(n):
            k = (i + 1) % n
            bm.faces.new((a[i], a[k], b[k], b[i]))
    for anel, polo, ligar in ((vs[0], polo_ini, tampa_ini), (vs[-1], polo_fim, tampa_fim)):
        if not ligar:
            continue
        if polo is None:
            bm.faces.new(anel)
        else:
            c = bm.verts.new(gb(polo))
            for i in range(n):
                bm.faces.new((anel[i], anel[(i + 1) % n], c))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return comum.objeto_de_bmesh(bm, nome)


def curva_bezier(p0, p1, p2, p3, n):
    pts, tans = [], []
    for i in range(n + 1):
        u = i / n
        a = (1 - u) ** 3
        b = 3 * (1 - u) ** 2 * u
        c = 3 * (1 - u) * u * u
        d = u ** 3
        pts.append(p0 * a + p1 * b + p2 * c + p3 * d)
        tans.append(((p1 - p0) * 3 * (1 - u) ** 2 + (p2 - p1) * 6 * (1 - u) * u
                     + (p3 - p2) * 3 * u * u).normalized())
    return pts, tans


def barra(pts, tans, secao, nome, torcao=0.0, escala=None):
    """Varre uma seção 2D (pontos em (x, n2)) ao longo de uma curva no plano yz do Godot:
    o eixo x é sempre perpendicular à curva, então serve de referencial fixo."""
    aneis = []
    m = len(pts)
    for j, (c, t) in enumerate(zip(pts, tans)):
        n2 = t.cross(EX).normalized()
        ang = torcao * j / (m - 1)
        ca, sa = math.cos(ang), math.sin(ang)
        s = escala(j / (m - 1)) if escala else 1.0
        anel = []
        for a, b in secao:
            x = (a * ca - b * sa) * s
            y = (a * sa + b * ca) * s
            anel.append(c + EX * x + n2 * y)
        aneis.append(anel)
    return malha_aneis(aneis, nome)


def secao_quadrada(lado, chanfro=0.25, n=6):
    """Quadrado de cantos arredondados (superelipse)."""
    pts = []
    for i in range(4 * n):
        f = 2 * math.pi * i / (4 * n) + math.pi / 4
        c, s = math.cos(f), math.sin(f)
        e = 0.5 - chanfro * 0.5
        pts.append((lado / 2 * math.copysign(abs(c) ** e, c), lado / 2 * math.copysign(abs(s) ** e, s)))
    return pts


def secao_redonda(raio, n=12):
    return [(raio * math.cos(2 * math.pi * i / n), raio * math.sin(2 * math.pi * i / n)) for i in range(n)]


def colar(centro, r_dentro, espessura, altura, nome, n=72):
    """Anel achatado em volta do eixo do cabo (seção de retângulo arredondado)."""
    rc = r_dentro + espessura / 2
    secao = []
    for i in range(24):
        f = 2 * math.pi * i / 24
        c, s = math.cos(f), math.sin(f)
        secao.append((espessura / 2 * math.copysign(abs(c) ** 0.35, c),
                      altura / 2 * math.copysign(abs(s) ** 0.35, s)))
    bm = bmesh.new()
    aneis = []
    for i in range(n):
        th = 2 * math.pi * i / n
        rad = EX * math.cos(th) + EV * math.sin(th)
        aneis.append([bm.verts.new(gb(centro + rad * (rc + a) + EIXO * b)) for a, b in secao])
    m = len(secao)
    for i in range(n):
        a, b = aneis[i], aneis[(i + 1) % n]
        for k in range(m):
            q = (k + 1) % m
            bm.faces.new((a[k], a[q], b[q], b[k]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return comum.objeto_de_bmesh(bm, nome)


def disco(centro, raio, t0, t1, nome, n=48):
    aneis = []
    for t in (t0, t1):
        aneis.append([centro + EIXO * t + (EX * math.cos(2 * math.pi * i / n) + EV * math.sin(2 * math.pi * i / n)) * raio
                      for i in range(n)])
    return malha_aneis(aneis, nome)


def chapa():
    """Chapa de 7 × 16 cm, 1 cm de espessura, cantos arredondados e contorno torto de forja."""
    w, h, rc = 0.035, 0.080, 0.010
    contorno = []
    for cx, cy, a0 in ((w - rc, h - rc, 0), (-w + rc, h - rc, 90), (-w + rc, -h + rc, 180), (w - rc, -h + rc, 270)):
        for i in range(10):
            a = math.radians(a0 + 90 * i / 9)
            contorno.append((cx + rc * math.cos(a), cy + rc * math.sin(a)))
    # subdivide os lados retos para o contorno poder ondular
    denso = []
    for i, p in enumerate(contorno):
        q = contorno[(i + 1) % len(contorno)]
        d = math.hypot(q[0] - p[0], q[1] - p[1])
        k = max(1, int(d / 0.003))
        for j in range(k):
            denso.append((p[0] + (q[0] - p[0]) * j / k, p[1] + (q[1] - p[1]) * j / k))
    aneis = []
    for z in (0.0, 0.0102):
        anel = []
        for x, y in denso:
            o = 0.0012 * noise.noise(Vector((x * 60, y * 60, 0.3)))
            r = math.hypot(x, y)
            zz = z if z == 0.0 else z + 0.0008 * noise.noise(Vector((x * 40, y * 40, 2.0)))
            anel.append(Vector((x + o * x / r, y + o * y / r, zz)))
        aneis.append(anel)
    return malha_aneis(aneis, "chapa")


def cravo(y, nome):
    """Cabeça de cravo forjada: pirâmide truncada de base 1,3 cm."""
    rot = math.radians(random.uniform(-8, 8))
    bm = bmesh.new()
    vs = []
    for z, lado in ((0.0085, 0.0135), (0.0125, 0.0105), (0.0160, 0.0045)):
        for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
            x, yy = sx * lado / 2, sy * lado / 2
            x, yy = x * math.cos(rot) - yy * math.sin(rot), x * math.sin(rot) + yy * math.cos(rot)
            vs.append(bm.verts.new(gb((x + random.uniform(-4e-4, 4e-4), y + yy, z))))
    bmesh.ops.convex_hull(bm, input=vs)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return comum.objeto_de_bmesh(bm, nome)


def suporte():
    pecas = [chapa(), cravo(0.060, "cravo1"), cravo(-0.035, "cravo2")]

    # colar de cima
    c1 = eixo(T_COLAR)
    r1, e1, a1 = 0.024, 0.0065, 0.022
    pecas.append(colar(c1, r1, e1, a1, "colar"))

    # braço de cima: da chapa até o lado de dentro do colar, quase reto, com um pé alargado
    fim = c1 + EV * (r1 + e1 * 0.5)
    ini = Vector((0.0, fim.y - 0.006, 0.002))
    p, t = curva_bezier(ini, ini + Vector((0, 0.0, 0.035)), fim + EV * 0.035, fim, 40)
    pecas.append(barra(p, t, secao_quadrada(0.014), "braco", torcao=math.radians(0),
                       escala=lambda u: 1.0 + 0.45 * (1 - sstep(0.0, 0.18, u)) - 0.12 * sstep(0.5, 1.0, u)))

    # voluta: sai do lado de fora do colar e enrola para baixo
    sai = c1 - EV * (r1 + e1 * 0.5)
    dirv = -EV
    pts = [sai + dirv * (0.022 * i / 10) for i in range(11)]
    centro = pts[-1] + Vector((0.0, -0.012, 0.0))
    ang0 = math.atan2(pts[-1].y - centro.y, pts[-1].z - centro.z)  # ângulo no plano (z, y)
    voltas = 1.6
    for i in range(1, 61):
        u = i / 60
        a = ang0 - voltas * 2 * math.pi * u        # sentido horário visto de +X: desce para fora
        rr = 0.012 * (1 - 0.72 * u)
        pts.append(Vector((0.0, centro.y + rr * math.sin(a), centro.z + rr * math.cos(a))))
    tans = []
    for i in range(len(pts)):
        a = pts[max(i - 1, 0)]
        b = pts[min(i + 1, len(pts) - 1)]
        tans.append((b - a).normalized())
    pecas.append(barra(pts, tans, secao_redonda(0.0050), "voluta",
                       escala=lambda u: 1.0 - 0.55 * sstep(0.1, 1.0, u)))

    # copo de baixo: pé do cabo apoiado num fundo, parede baixa em volta
    cc = eixo(0.0)
    r2, e2 = 0.0182, 0.0040
    pecas.append(colar(eixo(0.010), r2, e2, 0.024, "copo"))
    pecas.append(disco(cc, r2 + e2 * 0.8, -0.0055, 0.0, "fundo"))

    # braço de baixo: sai do pé da chapa, desce e encontra o copo por trás
    fim2 = eixo(0.008) + EV * (r2 + e2 * 0.5)
    ini2 = Vector((0.0, -0.064, 0.002))
    p, t = curva_bezier(ini2, ini2 + Vector((0, -0.004, 0.030)), fim2 + EV * 0.030, fim2, 40)
    pecas.append(barra(p, t, secao_quadrada(0.011), "braco2",
                       escala=lambda u: 1.0 + 0.35 * (1 - sstep(0.0, 0.2, u))))

    ob = comum.juntar(pecas, "Suporte")
    comum.remesh_voxel(ob, VOXEL_SUPORTE)
    martelar(ob)
    dec = ob.modifiers.new("dec", "DECIMATE")
    dec.ratio = min(1.0, TRIS_SUPORTE / max(1, 2 * len(ob.data.vertices)))
    comum.aplicar_modificadores(ob)
    comum.triangular(ob)
    for f in ob.data.polygons:
        f.use_smooth = True
    return ob


def martelar(ob):
    """Marcas de martelo: deslocamento pela normal com ruído de duas escalas."""
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bm.normal_update()
    for v in bm.verts:
        p = v.co
        d = 0.00045 * noise.noise(p * 320.0) + 0.00035 * noise.noise(p * 90.0 + Vector((5, 1, 2)))
        v.co = p + v.normal * d
    bm.to_mesh(ob.data)
    bm.free()


# ---- cabo --------------------------------------------------------------------

def cabo():
    n_th = 40
    ts = [0.0005, 0.0015, 0.003, 0.005]
    ts += [0.005 + (COMP - 0.005) * j / 80 for j in range(1, 81)]
    aneis = []
    for t in ts:
        r = r_cabo(t)
        if t < 0.005:  # pé arredondado
            r *= math.sqrt(max(1 - ((0.005 - t) / 0.0055) ** 2, 0.0))
        anel = []
        for i in range(n_th):
            th = 2 * math.pi * i / n_th
            q = Vector((math.cos(th) * 2.0, math.sin(th) * 2.0, t * 9.0))
            rr = r * (1.0 - 0.010 * abs(math.sin(4.5 * th + 2.0 * t)) + 0.012 * noise.noise(q))
            rad = EX * math.cos(th) + EV * math.sin(th)
            anel.append(eixo(t) + rad * rr)
        aneis.append(anel)
    ob = malha_aneis(aneis, "Cabo", polo_ini=eixo(0.0), polo_fim=eixo(COMP))
    # UV: lado em u 0..0,25 (θ), v 0..1 (t); as tampas em ilhas próprias
    me = ob.data
    uv = me.uv_layers.new(name="UVMap")
    nv = len(ts) * n_th
    for poly in me.polygons:
        ids = [me.loops[li].vertex_index for li in poly.loop_indices]
        if all(i < nv for i in ids):
            js = [i // n_th for i in ids]
            ks = [i % n_th for i in ids]
            # costura: na última coluna de faces, a coluna 0 vira n_th (u = 0,26)
            if max(ks) == n_th - 1 and min(ks) == 0:
                ks = [k if k != 0 else n_th for k in ks]
            for li, j, k in zip(poly.loop_indices, js, ks):
                uv.data[li].uv = (0.01 + 0.25 * k / n_th, 0.005 + 0.99 * ts[j] / COMP)
        else:
            polo = nv if nv in ids else nv + 1
            # tampa: disco numa ilha à parte (pé em u 0,40, topo em u 0,70)
            cu = 0.40 if polo == nv else 0.70
            for li, i in zip(poly.loop_indices, ids):
                if i >= nv:
                    uv.data[li].uv = (cu, 0.85)
                else:
                    th = 2 * math.pi * (i % n_th) / n_th
                    uv.data[li].uv = (cu + 0.08 * math.cos(th), 0.85 + 0.08 * math.sin(th))
    for f in me.polygons:
        f.use_smooth = True
    comum.triangular(ob)
    return ob


# ---- ponta -------------------------------------------------------------------

def raio_ponta(h, th):
    # bojo: estreito embaixo (assenta no cabo), cheio no meio, cúpula no topo
    r = 0.025 + (PONTA_R - 0.025) * sstep(0.004, 0.065, h)
    if h < 0.009:
        r *= math.sqrt(max(1 - ((0.009 - h) / 0.009) ** 2, 0.0))
    dome = 0.045
    if h > PONTA_H - dome:
        r *= math.sqrt(max(1 - ((h - (PONTA_H - dome)) / dome) ** 2, 0.0))
    if r <= 0.0:
        return 0.0
    p = Vector((math.cos(th) * 1.5, math.sin(th) * 1.5, h * 20.0))
    caroco = 0.03 * noise.noise(p + Vector((4.2, 1.0, 0.0))) + 0.02 * noise.noise(p * 2.7)
    # faixas em espiral: degrau (com um sulco raso) na borda de baixo de cada volta, afinando
    # para cima até sumir embaixo da volta seguinte
    fase = h / PASSO + th / (2 * math.pi) + 0.05 * noise.noise(p * 0.8 + Vector((0, 4.0, 0)))
    s = fract(fase)
    k = sstep(0.0, 0.22, s)
    faixa = 0.35 * (1.0 - k) + (1.0 - 0.55 * s) * k
    franja = 0.2 * max(noise.noise(Vector((th * 12.0, fase * 3.0, 0.5))), 0.0) * (1 - sstep(0.0, 0.25, s))
    peso = sstep(0.004, 0.02, h) * (1.0 - 0.5 * sstep(PONTA_H - 0.03, PONTA_H, h))
    piche = 0.0012 * max(noise.noise(p * 3.5 + Vector((0, 0, 7.0))) - 0.25, 0.0) * 3.0
    return r * (1.0 + caroco) + (RELEVO * (faixa + franja) + piche) * peso


def ponta():
    n_th = 240
    n_h = 260
    aneis = []
    for j in range(1, n_h):
        h = PONTA_H * j / n_h
        anel = []
        for i in range(n_th):
            th = 2 * math.pi * i / n_th
            rad = EX * math.cos(th) + EV * math.sin(th)
            anel.append(eixo(PONTA_T0 + h) + rad * raio_ponta(h, th))
        aneis.append(anel)
    ob = malha_aneis(aneis, "Ponta", polo_ini=eixo(PONTA_T0), polo_fim=eixo(PONTA_T0 + PONTA_H))
    comum.remesh_voxel(ob, VOXEL_PONTA)
    comum.relaxar_tangencial(ob, iteracoes=6, fator=0.5)
    comum.triangular(ob)
    comum.desembrulhar(ob, angulo=60.0, margem=0.003)
    for f in ob.data.polygons:
        f.use_smooth = True
    return ob


def mascara_fibras(ob, caminho, res=1024):
    """Máscara das fibras soltas nas bordas das faixas, no espaço UV da ponta (branco = fibra).

    O gerador de quinas do TextureCraft não acha a borda das faixas (o degrau tem só ~1 voxel),
    então a máscara sai da própria espiral: para cada texel, a posição 3D (rasterizando os
    triângulos na UV) dá a fase da espiral. Fibras: uma franja de ~1,5 mm logo acima do degrau
    (a borda de baixo de cada volta) e fios soltos pendurados abaixo dela, de comprimento
    aleatório (0 a 5 mm), um a cada ~0,9 mm ao longo da borda. O TextureCraft usa a imagem como
    mapa de ID e seleciona o branco (tools/modelos/tocha_ponta_texturecraft.json)."""
    me = ob.data
    uvl = me.uv_layers.active.data
    pos = np.zeros((res, res, 3), dtype=np.float64)
    ok = np.zeros((res, res), dtype=bool)
    for poly in me.polygons:
        li = list(poly.loop_indices)
        uv = np.array([uvl[i].uv[:] for i in li]) * res - 0.5
        pg = np.array([[me.vertices[me.loops[i].vertex_index].co.x,
                        me.vertices[me.loops[i].vertex_index].co.z,
                        -me.vertices[me.loops[i].vertex_index].co.y] for i in li])
        x0, y0 = np.floor(uv.min(axis=0)).astype(int)
        x1, y1 = np.ceil(uv.max(axis=0)).astype(int)
        x0, y0 = max(x0, 0), max(y0, 0)
        x1, y1 = min(x1, res - 1), min(y1, res - 1)
        if x1 < x0 or y1 < y0:
            continue
        xs, ys = np.meshgrid(np.arange(x0, x1 + 1), np.arange(y0, y1 + 1))
        (ax, ay), (bx, by), (cx, cy) = uv
        den = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy)
        if abs(den) < 1e-12:
            continue
        w0 = ((by - cy) * (xs - cx) + (cx - bx) * (ys - cy)) / den
        w1 = ((cy - ay) * (xs - cx) + (ax - cx) * (ys - cy)) / den
        w2 = 1 - w0 - w1
        dentro = (w0 >= -0.02) & (w1 >= -0.02) & (w2 >= -0.02)
        p = w0[..., None] * pg[0] + w1[..., None] * pg[1] + w2[..., None] * pg[2]
        sel_y, sel_x = ys[dentro], xs[dentro]
        pos[sel_y, sel_x] = p[dentro]
        ok[sel_y, sel_x] = True
    d = pos - np.array(BASE[:])
    h = d @ np.array(EIXO[:]) - PONTA_T0
    th = np.arctan2(d @ np.array(EV[:]), d @ np.array(EX[:]))
    fase = h / PASSO + th / (2 * np.pi)
    s = fase - np.floor(fase)
    acima = s * PASSO                 # metros acima do degrau desta volta
    abaixo = (1.0 - s) * PASSO        # metros abaixo do degrau da volta de cima

    def acaso(k, semente):
        return np.modf(np.abs(np.sin(k * 12.9898 + semente) * 43758.5453))[0]

    volta = np.floor(fase)
    fio = np.floor((th + np.pi) * 0.040 / 0.0009)          # um fio a cada ~0,9 mm (raio de 4 cm)
    k = fio + 1000.0 * volta
    franja = acima < 0.0006 + 0.0012 * acaso(k, 3.1)
    pendurado = (acaso(k, 7.7) > 0.45) & (abaixo < 0.005 * acaso(k, 1.3) ** 2)
    peso = (h > 0.012) & (h < PONTA_H - 0.012)
    m = ((franja | pendurado) & peso & ok).astype(np.float32)
    # margem: espalha a máscara 3 texels para fora das ilhas (o filtro não pega o fundo)
    vazio = ~ok
    for _ in range(3):
        viz = np.maximum.reduce([np.roll(m, 1, 0), np.roll(m, -1, 0), np.roll(m, 1, 1), np.roll(m, -1, 1)])
        m = np.where(vazio, np.maximum(m, viz), m)
    img = bpy.data.images.new("fibras", res, res, alpha=False)
    rgba = np.ones((res, res, 4), dtype=np.float32)
    rgba[..., 0] = rgba[..., 1] = rgba[..., 2] = m
    img.pixels.foreach_set(rgba.ravel())
    img.filepath_raw = caminho
    img.file_format = "PNG"
    img.save()
    return float(m[ok].mean())


# ---- exportação e checagem ---------------------------------------------------

def material(ob, nome, cor, rug, metal):
    comum.material_simples(ob, nome, cor)
    bsdf = ob.data.materials[0].node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Roughness"].default_value = rug
    bsdf.inputs["Metallic"].default_value = metal


def exportar_glb(obs, caminho):
    for o in bpy.context.scene.objects:
        o.select_set(False)
    for o in obs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = obs[0]
    bpy.ops.export_scene.gltf(
        filepath=caminho, export_format="GLB", use_selection=True, export_yup=True,
        export_apply=True, export_texcoords=True, export_normals=True,
        export_materials="EXPORT", export_image_format="NONE")


def checar_glbs(glb_tocha, glb_ponta):
    """Reimporta os dois GLBs na mesma cena (mesmo referencial) e confere eixos, escala,
    encaixe da ponta no cabo e a malha da ponta depois de soldar a 0,5 mm."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=glb_tocha)
    bpy.ops.import_scene.gltf(filepath=glb_ponta)
    obs = {o.name: o for o in bpy.context.scene.objects if o.type == "MESH"}
    r = {"objetos": sorted(obs)}
    for nome, o in obs.items():
        o.data.transform(o.matrix_world)
        o.matrix_world.identity()
        xs = [v.co for v in o.data.vertices]
        r["caixa_godot_" + nome] = [
            [round(min(p.x for p in xs), 4), round(min(p.z for p in xs), 4), round(-max(p.y for p in xs), 4)],
            [round(max(p.x for p in xs), 4), round(max(p.z for p in xs), 4), round(-min(p.y for p in xs), 4)]]
    pt = obs["Ponta"]
    bm = bmesh.new()
    bm.from_mesh(pt.data)
    r["ponta_vertices_no_glb"] = len(bm.verts)
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=0.0005)
    bm.to_mesh(pt.data)
    bm.free()
    r["ponta"] = comum.checar(pt)
    # centro (média dos vértices) e eixo principal (maior autovetor da covariância), em Godot
    vs = [Vector((v.co.x, v.co.z, -v.co.y)) for v in pt.data.vertices]
    c = sum(vs, Vector()) / len(vs)
    cov = [[sum((p[i] - c[i]) * (p[j] - c[j]) for p in vs) / len(vs) for j in range(3)] for i in range(3)]
    e = Vector((0.0, 1.0, 0.3)).normalized()
    for _ in range(60):
        e = Vector([sum(cov[i][j] * e[j] for j in range(3)) for i in range(3)]).normalized()
    if e.y < 0:
        e = -e
    r["ponta_centro_medio"] = [round(x, 4) for x in c]
    r["ponta_eixo_pca"] = [round(x, 4) for x in e]
    r["ponta_eixo_projeto"] = [round(x, 4) for x in EIXO]
    r["angulo_pca_projeto_graus"] = round(math.degrees(e.angle(EIXO)), 2)
    # encaixe: o topo do cabo tem de estar dentro da ponta
    bvh = BVHTree.FromObject(pt, bpy.context.evaluated_depsgraph_get())

    def dentro(pg):
        pb = gb(pg)
        loc, nor, _, _ = bvh.find_nearest(pb)
        return (pb - loc).dot(nor) < 0

    cab = obs["Cabo"]
    topo = [Vector((v.co.x, v.co.z, -v.co.y)) for v in cab.data.vertices]
    acima = [p for p in topo if (p - BASE).dot(EIXO) > PONTA_T0 + 0.012]
    r["cabo_vertices_acima_da_base_da_ponta"] = len(acima)
    r["desses_dentro_da_ponta"] = sum(1 for p in acima if dentro(p))
    r["topo_do_cabo_dentro_da_ponta"] = dentro(eixo(COMP))
    r["cabo_comprimento_medido"] = round(max((p - BASE).dot(EIXO) for p in topo) - min((p - BASE).dot(EIXO) for p in topo), 4)
    return r


def main():
    if "--conferir" in sys.argv:
        # só confere os GLBs finais (depois de texturizar.sh tocha)
        r = checar_glbs(os.path.join(SAIDA, "tocha.glb"), os.path.join(SAIDA, "tocha_ponta.glb"))
        print("CHECAGEM_FINAL", json.dumps(r, ensure_ascii=False))
        return
    comum.limpar_cena()
    os.makedirs(SAIDA, exist_ok=True)
    os.makedirs(BUILD, exist_ok=True)
    bpy.context.preferences.filepaths.save_version = 0

    sup = suporte()
    comum.desembrulhar(sup, angulo=60.0, margem=0.004)
    material(sup, "tocha_ferro", (0.06, 0.06, 0.065), 0.6, 0.8)
    cb = cabo()
    material(cb, "tocha_madeira", (0.30, 0.18, 0.09), 0.75, 0.0)
    pt = ponta()
    material(pt, "tocha_ponta", (0.05, 0.035, 0.025), 0.35, 0.0)
    cobertura = mascara_fibras(pt, os.path.join(BUILD, "tocha_ponta_fibras.png"))

    rel = {
        "suporte": comum.checar(sup),
        "cabo": comum.checar(cb),
        "ponta_blender": comum.checar(pt),
        "fibras_cobertura": round(cobertura, 3),
        "eixo_godot": [round(x, 4) for x in EIXO],
        "pe_do_cabo_godot": [round(x, 4) for x in BASE],
        "topo_do_cabo_godot": [round(x, 4) for x in eixo(COMP)],
        "ponta_base_godot": [round(x, 4) for x in eixo(PONTA_T0)],
        "ponta_topo_godot": [round(x, 4) for x in eixo(PONTA_T0 + PONTA_H)],
        "ponta_centro_godot": [round(x, 4) for x in eixo(PONTA_T0 + PONTA_H / 2)],
    }
    print("CHECAGEM_BLENDER", json.dumps(rel, ensure_ascii=False))

    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(SAIDA, "tocha.blend"))
    glb_base = os.path.join(BUILD, "tocha_base.glb")
    glb_ponta = os.path.join(SAIDA, "tocha_ponta.glb")
    exportar_glb([sup, cb], glb_base)
    exportar_glb([pt], glb_ponta)
    print("CHECAGEM_GLB", json.dumps(checar_glbs(glb_base, glb_ponta), ensure_ascii=False))


main()
