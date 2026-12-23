"""Pedestal de pedra lavrada (1,0 m) com bacia rasa e sulcos de runas para fogo mágico colorido. As
runas são desenhos abstratos próprios (traços, arcos e pontos) cavados na pedra; `Runes` é o fundo
dos sulcos, num material separado, para poder brilhar. Origem no centro da base."""

import math
import random

from mathutils import Matrix, Vector

import materiais as mt
import oficina as of

LADOS = 8
FUNDO = 0.0062        # profundidade do sulco
TRACO = 0.0105        # largura do traço

# cada glifo: lista de polilinhas em [-0.5, 0.5] x [-0.5, 0.5] (x para o lado, y para cima)


def _arco(cx, cy, r, a0, a1, n=8):
    return [(cx + r * math.cos(math.radians(a0 + (a1 - a0) * i / n)), cy + r * math.sin(math.radians(a0 + (a1 - a0) * i / n))) for i in range(n + 1)]


GLIFOS = [
    [_arco(0, 0.12, 0.26, -60, 240, 12), [(0, 0.12), (0, -0.48)], [(-0.18, -0.34), (0.18, -0.34)]],
    [[(-0.28, 0.45), (0, 0.10), (0.28, 0.45)], [(0, 0.10), (0, -0.20)], _arco(0, -0.34, 0.14, 0, 360, 10)],
    [_arco(0, -0.05, 0.30, 200, 340, 8), [(0, 0.48), (0, -0.05)], [(-0.24, 0.26), (0, 0.42), (0.24, 0.26)], [(-0.10, -0.48), (0.10, -0.48)]],
    [[(-0.26, -0.45), (-0.26, 0.20), (0.0, 0.46), (0.26, 0.20), (0.26, -0.45)], _arco(0, -0.05, 0.11, 0, 360, 9)],
    [[(0, 0.48), (0.26, 0.16), (0, -0.16), (-0.26, 0.16), (0, 0.48)], [(0, -0.16), (0, -0.48)], [(-0.20, -0.48), (0, -0.30), (0.20, -0.48)]],
    [_arco(-0.02, 0.22, 0.22, 90, 360, 9), [(0.20, 0.22), (0.20, -0.10), (-0.20, -0.46)], [(-0.20, -0.12), (0.02, -0.26)]],
    [[(-0.27, 0.40), (0.27, 0.40)], [(0, 0.40), (0, -0.02)], _arco(0, -0.24, 0.22, 90, -200, 9)],
    [[(-0.25, -0.46), (0.0, -0.10), (0.25, -0.46)], [(-0.25, 0.46), (0.0, 0.10), (0.25, 0.46)], [(-0.30, 0.0), (-0.10, 0.0)], [(0.10, 0.0), (0.30, 0.0)]],
]


def fita(pts, larg):
    """Contorno de um traço (polilinha) com junta em esquadria; devolve (esquerda, direita)."""
    pts = [Vector(p) for p in pts]
    fechado = (pts[0] - pts[-1]).length < 1e-4
    if fechado:
        pts = pts[:-1]
    n = len(pts)
    esq, dire = [], []
    for i in range(n):
        a = pts[i - 1] if (i or fechado) else None
        b = pts[(i + 1) % n] if (i < n - 1 or fechado) else None
        d1 = (pts[i] - a).normalized() if a is not None else None
        d2 = (b - pts[i]).normalized() if b is not None else None
        d1, d2 = d1 or d2, d2 or d1
        t = (d1 + d2).normalized()
        nn = Vector((-t.y, t.x))
        k = larg / 2 / max(nn.dot(Vector((-d1.y, d1.x))), 0.5)
        p = pts[i]
        if not fechado and i == 0:
            p = p - d1 * larg * 0.35
        if not fechado and i == n - 1:
            p = p + d2 * larg * 0.35
        esq.append(p + nn * k)
        dire.append(p - nn * k)
    return esq, dire, fechado


def prisma_fita(pts, larg, z0, z1):
    """Traço como sólido fechado, de z0 a z1 no eixo local z."""
    e, d, fechado = fita(pts, larg)
    n = len(e)
    vs = [Vector((p.x, p.y, z)) for z in (z0, z1) for lado in (e, d) for p in lado]

    def i(z, l, k):
        return z * 2 * n + l * n + k % n
    fs = []
    for k in range(n if fechado else n - 1):
        fs += [(i(1, 0, k), i(1, 0, k + 1), i(1, 1, k + 1), i(1, 1, k)), (i(0, 0, k + 1), i(0, 0, k), i(0, 1, k), i(0, 1, k + 1)),
               (i(0, 0, k), i(0, 0, k + 1), i(1, 0, k + 1), i(1, 0, k)), (i(0, 1, k + 1), i(0, 1, k), i(1, 1, k), i(1, 1, k + 1))]
    if not fechado:
        fs += [(i(0, 0, 0), i(1, 0, 0), i(1, 1, 0), i(0, 1, 0)), (i(0, 0, n - 1), i(0, 1, n - 1), i(1, 1, n - 1), i(1, 0, n - 1))]
    return vs, fs


def octo(perfil):
    """Torno de 8 lados com as faces viradas para os eixos; raio = distância até a face."""
    k = 1.0 / math.cos(math.pi / LADOS)
    vs, fs, c = of.torno([(r * k, z) for r, z in perfil], LADOS, tampas=(True, True))
    giro = Matrix.Rotation(math.pi / LADOS, 4, "Z")
    return [giro @ v for v in vs], fs, c


def chanfrar(forma, d, cortes=0, seg=1):
    import bmesh
    bm = bmesh.new()
    b = [bm.verts.new(v) for v in forma[0]]
    for f in forma[1]:
        bm.faces.new([b[i] for i in f])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    es = [e for e in bm.edges if e.calc_face_angle(0) > math.radians(20)]
    bmesh.ops.bevel(bm, geom=es, offset=d, segments=seg, profile=0.6, affect="EDGES", clamp_overlap=True)
    return of.de_bm(bm)


def gasto(p, l):
    """Pedra gasta: ondulação leve e lascas nas quinas da base e da aba."""
    r = math.hypot(p.x, p.y)
    if r < 0.02:
        return p
    d = 0.0035 * of.ruido(p, 6.0, 3) + 0.0020 * of.ruido(p, 17.0, 5)
    lasca = max(of.ruido(p, 4.3, 9) - 0.34, 0.0) * 0.085 * (of.sstep(0.80, 0.90, p.z) + 1 - of.sstep(0.10, 0.22, p.z)) * of.sstep(0.17, 0.25, r)
    k = (r + d - lasca) / r
    return Vector((p.x * k, p.y * k, p.z + 0.4 * d * of.sstep(0.0, 0.03, p.z)))


def construir():
    s = of.Malha("Stone")
    ru = of.Malha("Runes")
    # base em três degraus, fuste com painéis, capitel e bacia
    s.add(chanfrar(octo([(0.250, 0.0), (0.250, 0.075)]), 0.010), "CarvedStone", fn=gasto)
    s.add(chanfrar(octo([(0.212, 0.070), (0.212, 0.128)]), 0.008), "CarvedStone", fn=gasto)
    s.add(chanfrar(octo([(0.176, 0.120), (0.172, 0.150), (0.148, 0.176), (0.142, 0.190)]), 0.003), "CarvedStone", fn=gasto)
    # fuste: levemente afunilado, sulcos das runas por diferença booleana
    z0, z1, r0, r1 = 0.185, 0.735, 0.138, 0.124
    fuste = octo([(r0, z0), (r1, z1)])
    incl = math.atan2(r0 - r1, z1 - z0)
    ferr = []
    alt = 0.128
    for f in range(LADOS):
        a = of.DUAS_PI * f / LADOS
        for nivel, zc in enumerate((0.330, 0.590)):
            g = GLIFOS[(f * 3 + nivel * 5) % len(GLIFOS)]
            rc = r0 + (r1 - r0) * (zc - z0) / (z1 - z0)
            # base local do painel: x para o lado, y para cima (na face inclinada), z para fora
            fora = Vector((math.cos(a) * math.cos(incl), math.sin(a) * math.cos(incl), math.sin(incl)))
            lado = Vector((-math.sin(a), math.cos(a), 0))
            cima = fora.cross(lado)
            M = Matrix((lado, cima, fora)).transposed().to_4x4()
            M.translation = Vector((math.cos(a) * rc, math.sin(a) * rc, zc))
            for t, pl in enumerate(g):
                pts = [(x * alt * 0.80, y * alt) for x, y in pl]
                vs, fs = prisma_fita(pts, TRACO, -FUNDO - 0.00004 * t, 0.02)
                ferr.append(([M @ v for v in vs], fs))
                # fundo do sulco: traço raso, logo acima do fundo da pedra
                vs, fs = prisma_fita(pts, TRACO * 0.96, -FUNDO - 0.0015, -FUNDO + 0.0016 + 0.00022 * t)
                ru.add((vs, fs, set()), "Runes", M, den=0.9, tag=0.0)
    # filete que separa os dois níveis e molduras em cima e embaixo do fuste
    for zc in (0.222, 0.460, 0.700):
        k = 1.0 / math.cos(math.pi / LADOS)
        rc = r0 + (r1 - r0) * (zc - z0) / (z1 - z0)
        anel = of.torno([((rc - FUNDO * 0.8) * k, zc - 0.0035), ((rc + 0.03) * k, zc - 0.0035), ((rc + 0.03) * k, zc + 0.0035), ((rc - FUNDO * 0.8) * k, zc + 0.0035)], LADOS, fechado=True)
        giro = Matrix.Rotation(math.pi / LADOS, 4, "Z")
        ferr.append(([giro @ v for v in anel[0]], anel[1]))
    v, f, c = of.furar(fuste, ferr)
    s.add((v, f, c), "CarvedStone", tag=0.0)
    s.add(chanfrar(octo([(0.128, 0.728), (0.140, 0.742), (0.146, 0.765), (0.176, 0.800), (0.182, 0.815)]), 0.003), "CarvedStone", fn=gasto)
    # bacia redonda e rasa
    n = 40
    bacia = [(0, 0.800), (0.150, 0.802), (0.205, 0.822), (0.255, 0.862), (0.282, 0.905), (0.288, 0.930), (0.300, 0.940), (0.302, 0.985), (0.296, 0.997), (0.284, 1.0),
             (0.262, 0.9985), (0.252, 0.988), (0.236, 0.955), (0.190, 0.925), (0.110, 0.908), (0, 0.904)]
    # runas em volta da aba da bacia: ziguezague e "chaves" alternados, também cavados
    ferr = []
    reto = [(-0.012 + 0.064 * i / 4, 0.0) for i in range(5)]
    for i in range(12):
        a = of.DUAS_PI * i / 12

        def na_aba(p, a=a):
            ang, r = a + p.x / 0.302, 0.3010 + p.z
            return Vector((r * math.cos(ang), r * math.sin(ang), 0.9625 + p.y))
        if i % 2 == 0:
            tr = [[(-0.052, -0.010), (-0.030, 0.010), (-0.008, -0.010), (0.014, 0.010), (0.036, -0.010), (0.052, 0.004)]]
        else:
            tr = [_arco(-0.034, 0, 0.0095, 0, 360, 8), reto, [(0.014, 0.012), (0.014, -0.012)], [(0.034, 0.012), (0.034, -0.012)]]
        for t, pl in enumerate(tr):
            vs, fs = prisma_fita(pl, 0.0062, -0.0052 - 0.00004 * t, 0.012)
            ferr.append(([na_aba(v) for v in vs], fs))
            vs, fs = prisma_fita(pl, 0.0060, -0.0065, -0.0034 + 0.00022 * t)
            ru.add(([na_aba(v) for v in vs], fs, set()), "Runes", fn=gasto, den=0.9, tag=0.0)
    v, f, c = of.furar(of.torno(bacia, n, tampas=(False, False)), ferr)
    s.add((v, f, c), "CarvedStone", tag=0.0, fn=gasto)

    def fuligem(n):
        x, y, z = n.sep(n.pos())
        r = n.m("SQRT", n.soma(n.vezes(x, x), n.vezes(y, y)))
        ru_ = n.vezes(n.m("SUBTRACT", n.ruido(n.pos(), 12, 5), 0.5), 0.10)
        return n.vezes(n.faixa(n.soma(r, ru_), 0.27, 0.12), n.faixa(z, 0.900, 0.906), 0.88)

    def pedra(n):
        cor, rug, metal, alt_ = mt.pedra(tons=((0.17, 0.165, 0.165), (0.20, 0.195, 0.19)), escala=2.6, fuligem=fuligem, quinas=0.45, raio=0.010, arr=0.004, contraste=0.55)(n)
        # musgo e escorrido de umidade na base; o fundo dos sulcos fica mais escuro (fresta)
        x, y, z = n.sep(n.pos())
        mu = n.vezes(n.faixa(n.soma(z, n.vezes(n.ruido(n.pos(), 14, 5), 0.20)), 0.27, 0.08), n.faixa(n.ruido(n.pos(), 40, 4), 0.40, 0.62))
        cor = n.cor(cor, (0.035, 0.045, 0.018), n.vezes(mu, 0.75))
        return cor, rug, metal, alt_

    def runa(n):
        g = n.ruido(n.pos(), 90, 4)
        n.arredonda = 0.0008
        return n.cor((0.13, 0.24, 0.29), (0.25, 0.39, 0.45), n.faixa(g, 0.3, 0.7)), n.faixa(g, 0.3, 0.7, 0.22, 0.45), 0.0, n.vezes(g, 0.0006)

    return {
        "pecas": [s, ru],
        "mats": {"CarvedStone": pedra, "Runes": runa},
        "ancoras": {"fundo_da_bacia": of.godot((0, 0, 0.904)), "borda": of.godot((0, 0, 1.0)), "raio_da_bacia": 0.25},
        "ao": 0.10, "angulo": 35.0,
        "camera": {"azim": -65, "elev": 18, "dist": 3.6, "perto": {"alvo": (0, 0, 0.72), "dist": 1.35, "elev": 22}},
    }


random.seed(1)
