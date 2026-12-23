"""Ruína: coluna canelada quebrada (~2,2 m, objeto Pillar, mais PillarDebris) e cinco pedras soltas (Rock0 a Rock4)."""

import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cenario_base import *  # noqa: E402,F403

rng = random.Random(31)
ESC = ESCALA["calcario"]


def lasca(p, s):
    """Quanto falta de pedra ali: grandes lascas nas quinas e pouco no resto."""
    a = fbm(p, 2.6, s, 3)
    return 0.050 * sstep(0.18, 0.42, a) + 0.004 * ruido(p, 9, s)


def tom(p, mais=1.0):
    k = mais * (0.92 + 0.18 * ruido(p, 1.5, 4))
    sujo = 0.30 * sstep(0.45, 0.0, p.z) + 0.20 * sstep(0.15, 0.5, ruido(p, 2.4, 8))
    return (k * (1 - sujo), k * (1 - sujo * 0.94), k * (1 - sujo * 1.10))


def fuste(M, T, h_topo, z0, z1, R0, R1, n=84, passo=0.07, juntas=(), fundo=False, sem=1.0):
    """Cilindro canelado de z0 até a superfície quebrada h_topo(x, y). T: transformação aplicada no fim."""
    nv = int((z1 - z0) / passo)
    Ti = T.inverted()

    def raio(th, z):
        r = mix(R0, R1, (z - z0) / max(z1 - z0, 1e-6))
        r *= 1 - 0.105 * abs(math.sin(th * 7)) ** 0.7            # 14 caneluras com arestas vivas
        for zj in juntas:
            r -= 0.020 * math.exp(-((z - zj) / 0.013) ** 2)
        p = Vector((r * math.cos(th), r * math.sin(th), z))
        # falta mais pedra perto da quebra e das juntas
        perto = sstep(0.35, 0.0, h_topo(p.x, p.y) - z) + sum(0.5 * math.exp(-((z - zj) / 0.05) ** 2) for zj in juntas)
        return r - lasca(p, sem) * (0.22 + 1.1 * perto)

    def pos(i, j):
        th = 2 * math.pi * i / n
        d = Vector((math.cos(th), math.sin(th), 0))
        topo = h_topo(d.x * R1 * 0.95, d.y * R1 * 0.95)
        z = mix(z0, topo, j / nv)
        if j < nv:
            for zj in juntas:                                     # puxa um anel para dentro de cada junta
                if abs(z - zj) < passo * 0.5:
                    z = zj
        return T @ (d * (raio(th, z) - (0.012 if j == nv else 0)) + Vector((0, 0, z)))
    grade(M, n, nv, pos, lambda i, j: (2 * i / n, mix(z0, h_topo(R1 * math.cos(2 * math.pi * i / n), R1 * math.sin(2 * math.pi * i / n)), j / nv) / ESC),
          cor=lambda i, j, p: tom(p), fecha_u=True)
    # superfície da quebra (e o fundo, quando a peça está deitada)
    m = 6
    for topo in ([True, False] if fundo else [True]):
        def cap(i, j):
            f = 1 - j / m
            b = Ti @ pos(i % n, nv if topo else 0)
            x, y = b.x * f, b.y * f
            if j == 0:
                return T @ b
            if not topo:
                return T @ Vector((x, y, z0 + 0.006 * ruido((x, y, 0), 12, 3)))
            return T @ Vector((x, y, h_topo(x, y) + 0.022 * ruido((x, y, 0), 14, 5) + 0.012 * ruido((x, y, 0), 34, 6)))
        grade(M, n, m, cap, lambda i, j: ((Ti @ cap(i, j)).x / ESC + 0.3, (Ti @ cap(i, j)).y / ESC + 0.1),
              cor=lambda i, j, p: tom(p, 1.10), fecha_u=True, inverter=not topo)


def bloco(M, hx, hy, z0, z1, ch, sem, seg=9):
    """Base quadrada com cantos gastos: perímetro subdividido e topo em malha."""
    n = seg * 4
    per = []
    c = [(-1, -1), (1, -1), (1, 1), (-1, 1), (-1, -1)]
    for k in range(n):
        s = k / seg
        a, b, f = c[int(s)], c[int(s) + 1], s - int(s)
        per.append(Vector((mix(a[0], b[0], f) * hx, mix(a[1], b[1], f) * hy, 0)))
    pf = [(z0, 0), (mix(z0, z1, 0.35), 0), (mix(z0, z1, 0.7), 0), (z1 - ch, 0), (z1 - ch * 0.3, ch * 0.45), (z1, ch * 1.1)]

    def pos(i, j):
        p = per[i % n]
        z, d = pf[j]
        q = p.normalized()
        canto = min(abs(p.x) / hx, abs(p.y) / hy)
        r = p * (1 - d / hx) + Vector((0, 0, z))
        return r - q * (lasca(r, sem) * (0.4 + 1.2 * canto ** 4)) - q * (0.030 * canto ** 8)
    vv = [p[0] + p[1] for p in pf]
    grade(M, n, len(pf) - 1, pos, lambda i, j: (round(8 * hx / ESC) * i / n, vv[j] / ESC), cor=lambda i, j, p: tom(p), fecha_u=True)
    m = 4

    def cap(i, j):
        b = pos(i, len(pf) - 1)
        f = 1 - j / m
        return Vector((b.x * f, b.y * f, b.z if j == 0 else z1 + 0.006 * ruido((b.x * f, b.y * f, 1), 9, 2)))
    grade(M, n, m, cap, lambda i, j: (cap(i, j).x / ESC, cap(i, j).y / ESC), cor=lambda i, j, p: tom(p, 1.05), fecha_u=True)


def pilar():
    limpar()
    M, D = Malha(), Malha()
    bloco(M, 0.36, 0.36, -0.03, 0.17, 0.018, 1.0)
    bloco(M, 0.315, 0.315, 0.165, 0.265, 0.014, 2.0)
    # toro e filetes da base ática
    n = 48
    pf = [(0.255, 0.285), (0.275, 0.300), (0.300, 0.306), (0.325, 0.300), (0.345, 0.284), (0.352, 0.268), (0.372, 0.262), (0.384, 0.268), (0.398, 0.274),
          (0.414, 0.270), (0.424, 0.258), (0.432, 0.246), (0.436, 0.20)]
    vv = [0.0]
    for a, b in zip(pf, pf[1:]):
        vv.append(vv[-1] + math.hypot(b[0] - a[0], b[1] - a[1]))

    def toro(i, j):
        th = 2 * math.pi * i / n
        z, r = pf[j]
        p = Vector((r * math.cos(th), r * math.sin(th), z))
        return p - Vector((math.cos(th), math.sin(th), 0)) * (lasca(p, 3.0) * 0.9)
    grade(M, n, len(pf) - 1, toro, lambda i, j: (2 * i / n, vv[j] / ESC), cor=lambda i, j, p: tom(p), fecha_u=True)

    def quebra(x, y):
        return 2.02 + 0.55 * x + 0.25 * y + 0.13 * ruido((x, y, 0), 7.0, 7) - 0.24 * sstep(0.03, 0.16, -x - 0.5 * y)
    fuste(M, Matrix.Identity(4), quebra, 0.42, 2.20, 0.232, 0.208, juntas=(1.02, 1.62))
    # pedaço do fuste caído e lascas
    T = (Matrix.Translation(Vector((0.70, -0.60, 0.185))) @ Matrix.Rotation(math.radians(28), 4, "Z") @ Matrix.Rotation(math.radians(90), 4, "Y")
         @ Matrix.Rotation(0.4, 4, "Z"))

    def quebra2(x, y):
        return 0.20 + 0.5 * x - 0.3 * y + 0.07 * ruido((x, y, 0), 6, 11)
    fuste(D, T, quebra2, -0.27, 0.22, 0.208, 0.204, n=56, passo=0.075, fundo=True, sem=5.0)
    for (x, y, r) in ((-0.52, -0.30, 0.095), (-0.62, 0.10, 0.060), (0.15, -0.60, 0.075), (0.42, 0.42, 0.110), (-0.38, -0.52, 0.045), (0.95, -0.20, 0.055),
                      (0.28, -0.52, 0.035), (-0.20, 0.56, 0.060)):
        R = Matrix.Rotation(rng.uniform(0, 6.3), 3, "Z") @ Matrix.Rotation(rng.uniform(-0.5, 0.5), 3, "X")
        caixa_esfera(D, (x, y, r * 0.52), (r * rng.uniform(1.0, 1.4), r, r * rng.uniform(0.60, 0.8)), "calcario", rng, 0.14, 2, tom=tom(Vector((x, y, 0.2))), rot=R, potencia=5)
    m = material("Limestone", "calcario")
    obs = [M.objeto("Pillar", [m], 50), D.objeto("PillarDebris", [m], 50)]
    assar_ao(obs, dist=0.45, raios=24, minimo=0.40)
    exportar(obs, "ruin_pillar")


def pedra(k, tam, achat):
    """Bloco rachado: esfera cortada por planos, com ruído e base achatada. Centro da base na origem do objeto."""
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=5 if tam[0] > 0.5 else 4, radius=1.0)
    s = rng.uniform(0, 100)
    planos = []
    for i in range(15):
        d = Vector((rng.gauss(0, 1), rng.gauss(0, 1), rng.gauss(0, 0.8))).normalized()
        planos.append((d, rng.uniform(0.66, 0.92)))
    for v in bm.verts:
        p = v.co.normalized()
        r = 1.0 + 0.16 * noise.noise(p * 1.2 + Vector((s, 0, 0)))
        f = r
        for d, c in planos:
            k2 = p.dot(d)
            if k2 > 0.05:
                f = min(f, c / k2)
        q = p * mix(f, r, 0.10)
        q *= 1 + 0.050 * fbm(q, 2.4, s, 4) + 0.014 * noise.noise(q * 9 + Vector((0, s, 0)))
        v.co = Vector((q.x * tam[0], q.y * tam[1], q.z * tam[2]))
    z0 = min(v.co.z for v in bm.verts)
    base = z0 + achat * tam[2]
    for v in bm.verts:
        if v.co.z < base:
            v.co.z = base - 0.02 * tam[2] * (base - v.co.z) / (achat * tam[2])
        v.co.z -= base
    me = bpy.data.meshes.new("tmp")
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new("tmp", me)
    bpy.context.scene.collection.objects.link(ob)
    alvo = 700 + 1500 * min(1, tam[0] / 0.65)
    md = ob.modifiers.new("d", "DECIMATE")
    md.ratio = min(1.0, alvo / len(me.polygons))
    e = ob.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh()
    M = Malha()
    ou = rng.random()
    vs = [v.co.copy() for v in e.vertices]
    cs = []
    for v in e.vertices:
        p = v.co + Vector((k * 3.0, 0, 0))
        t = 0.98 + 0.22 * ruido(p, 1.8, 6)
        mus = 0.30 * sstep(0.45, 0.95, v.normal.z) * sstep(-0.1, 0.4, ruido(p, 2.6, 9))
        terra = 0.35 * sstep(0.16, 0.0, v.co.z)
        cs.append((t * (1 - 0.8 * mus - terra * 0.8), t * (1 - 0.15 * mus - terra), t * (1 - 1.1 * mus - terra * 1.15)))
    fs, uvs = [], []
    esc = ESCALA["rocha"]
    for f in e.polygons:
        n = f.normal
        ax = max(range(3), key=lambda i: abs(n[i]))
        q = []
        for i in f.vertices:
            c = vs[i]
            a, b = (c.y * (1 if n.x > 0 else -1), c.z) if ax == 0 else (c.x * (-1 if n.y > 0 else 1), c.z) if ax == 1 else (c.x, c.y)
            q.append((ou * (ax + 1) + a / esc, ou * 1.7 + ax * 0.31 + b / esc))
        fs.append(tuple(f.vertices))
        uvs.append(tuple(q))
    M.add(vs, fs, uvs, cs)
    bpy.data.objects.remove(ob)
    return M


def pedras():
    limpar()
    m = material("Granite", "rocha")
    # semieixos (m): de 0,4 a 1,3 m de largura
    dados = [((0.68, 0.52, 0.50), (0.0, 0.0), 0.22), ((0.46, 0.40, 0.31), (1.45, -0.35), 0.24), ((0.36, 0.33, 0.40), (-1.30, -0.30), 0.18),
             ((0.29, 0.24, 0.18), (0.55, -1.25), 0.22), ((0.215, 0.19, 0.15), (-0.75, -1.15), 0.20)]
    obs = []
    for k, (t, (x, y), ac) in enumerate(dados):
        ob = pedra(k, t, ac).objeto(f"Rock{k}", [m], 34)
        assar_ao([ob], dist=0.35, raios=24, minimo=0.42)
        ob.location = (x, y, -0.03 * t[2] / 0.3)
        obs.append(ob)
    exportar(obs, "rocks")


pilar()
pedras()
