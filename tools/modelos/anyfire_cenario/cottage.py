"""Casa medieval de enxaimel com telhado de palha. Frente = -Y no Blender = +Z no Godot. Cumeeira ao longo de X."""

import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cenario_base import *  # noqa: E402,F403

rng = random.Random(4)

HX, HY = 2.335, 1.835      # eixo das paredes
P = 0.17                   # seção dos esteios
Z0, ZS, ZT0, ZT = 0.45, 0.62, 2.25, 2.42   # topo do soco, topo do baldrame, frechal (embaixo, em cima)
RID, INC = 4.15, 0.90      # caibro: z = RID - INC |y|
COS = 1 / math.sqrt(1 + INC * INC)
GR = 0.27                  # espessura da palha (perpendicular)

PORTA = (-1.065, -0.165)               # vão da porta em x (parede da frente)
JAN_F = (0.835, 1.535, 1.24, 1.98)     # janela da frente: x0, x1, z0, z1
JAN_L = (-0.36, 0.36, 1.24, 1.98)      # janela do oitão direito (+X): y0, y1, z0, z1

T_ESC = "carvalho"


def zcaibro(y):
    return RID - INC * abs(y)


# ---------------------------------------------------------------- pedra

def volta(cx, cy, hx, hy, n, r=0.10):
    """Pontos e normais num retângulo de cantos arredondados, espaçados por igual."""
    segs = []
    for (sx, sy, a0) in ((1, -1, -90), (1, 1, 0), (-1, 1, 90), (-1, -1, 180)):
        for k in range(7):
            a = math.radians(a0 + 15 * k)
            segs.append((Vector((cx + sx * (hx - r) + r * math.cos(a), cy + sy * (hy - r) + r * math.sin(a), 0)),
                         Vector((math.cos(a), math.sin(a), 0))))
    segs.append(segs[0])
    d = [0.0]
    for a, b in zip(segs, segs[1:]):
        d.append(d[-1] + (b[0] - a[0]).length)
    out = []
    j = 0
    for i in range(n):
        s = d[-1] * i / n
        while d[j + 1] < s:
            j += 1
        f = (s - d[j]) / max(d[j + 1] - d[j], 1e-9)
        out.append((segs[j][0].lerp(segs[j + 1][0], f), segs[j][1].lerp(segs[j + 1][1], f).normalized()))
    return out, d[-1]


def tom_pedra(p):
    k = 0.92 + 0.22 * ruido(p, 0.9, 3)
    baixo = 1 - 0.22 * sstep(0.35, 0.0, p.z)
    return (k * baixo, k * baixo * 0.99, k * baixo * 0.96)


def soco(alt):
    M = Malha()
    n = 260
    anel, per = volta(0, 0, 2.5, 2.0, n, 0.09)
    rep = round(per / ESCALA["pedra_seca"])
    # perfil: face de fora, quina arredondada, topo até debaixo do assoalho
    perfil = [(-0.05, 0.0), (0.03, 0.0), (0.10, 0.0), (0.17, 0.0), (0.24, 0.0), (0.31, 0.0), (0.38, -0.004), (0.43, -0.02),
              (Z0, -0.055), (Z0 + 0.002, -0.17), (Z0 - 0.02, -0.36)]
    vv = [0.0]
    for a, b in zip(perfil, perfil[1:]):
        vv.append(vv[-1] + math.hypot(a[0] - b[0], a[1] - b[1]))

    def pos(i, j):
        p, nr = anel[i % n]
        z, d = perfil[j]
        h = alt(rep * i / n, vv[j] / 1.6)
        k = 0.034 * h if j < 9 else 0.012 * h
        up = 0.0 if j < 7 else (0.012 * h if j < 10 else 0)
        q = p + nr * (d + (k if j < 9 else 0)) + Vector((0, 0, z + up))
        return q
    grade(M, n, len(perfil) - 1, pos, lambda i, j: (rep * i / n, vv[j] / 1.6), cor=lambda i, j, p: tom_pedra(p), fecha_u=True)
    # degraus da porta
    xm = (PORTA[0] + PORTA[1]) / 2
    for (w, d, h, yc) in ((1.45, 0.62, 0.155, -2.27), (1.15, 0.34, 0.31, -2.12)):
        lados, per = volta(xm, yc, w / 2, d / 2, 46, 0.05)
        r = max(1, round(per / 1.6))
        pf = [(-0.05, 0.0), (h * 0.45, 0.004), (h * 0.85, 0.0), (h, -0.028)]

        def lado_p(i, j, lados=lados, pf=pf, r=r):
            p, nr = lados[i % 46]
            z, k = pf[j]
            hh = alt(r * i / 46 + 0.37, z / 1.6 + 0.2)
            return p + nr * (k + 0.014 * hh) + Vector((0, 0, z + (0.006 * hh if j > 2 else 0)))

        def topo_p(i, j, h=h, xm=xm, yc=yc):
            b = lado_p(i, 3)
            f = (1, 0.72, 0.38, 0.0)[j]
            x, y = xm + (b.x - xm) * f, yc + (b.y - yc) * f
            return Vector((x, y, b.z)) if j == 0 else Vector((x, y, h + 0.004 + 0.012 * alt(x / 1.6, y / 1.6 + 0.35)))
        grade(M, 46, 3, lado_p, lambda i, j, r=r, pf=pf: (r * i / 46 + 0.37, pf[j][0] / 1.6 + 0.2), cor=lambda i, j, p: tom_pedra(p), fecha_u=True)
        grade(M, 46, 3, topo_p, lambda i, j: (topo_p(i, j).x / 1.6, topo_p(i, j).y / 1.6 + 0.35),
              cor=lambda i, j, p: tuple(1.06 * c for c in tom_pedra(p)), fecha_u=True)
    return M


def chamine(alt):
    M = Malha()
    n = 38
    perfil = []  # z, cx, hx, hy
    baixo, cima = (-2.185, 0.435, 0.56), (-2.17, 0.30, 0.35)
    z = -0.05
    while z < 5.0:
        t = sstep(1.95, 2.6, z)
        perfil.append((z, mix(baixo[0], cima[0], t), mix(baixo[1], cima[1], t), mix(baixo[2], cima[2], t), 1.0))
        z += 0.078
    for z, k in ((5.0, 0.045), (5.03, 0.055), (5.12, 0.055), (5.16, 0.035), (5.165, -0.06), (5.16, -0.105), (4.80, -0.11)):
        perfil.append((z, cima[0], cima[1] + k, cima[2] + k, 0.35 if z > 5.13 or k < 0 else 0.7))
    esc = 1.45

    def pos(i, j):
        z, cx, hx, hy, k = perfil[j]
        an, _ = aneis[j]
        p, nr = an[i % n]
        return p + nr * (0.036 * k * alt(2 * i / n + 0.13, z / esc)) + Vector((0, 0, z))
    aneis = [volta(cx, 0, hx, hy, n, min(0.06, hx * 0.3)) for (_, cx, hx, hy, _) in perfil]
    vv = [p[0] for p in perfil]
    for j in range(1, len(vv)):
        if perfil[j][0] <= perfil[j - 1][0] + 0.02:
            vv[j] = vv[j - 1] + math.hypot(perfil[j][0] - perfil[j - 1][0], perfil[j][2] - perfil[j - 1][2])
        else:
            vv[j] = vv[j - 1] + perfil[j][0] - perfil[j - 1][0]

    def tom(i, j, p):
        c = tom_pedra(p)
        k = 1 - 0.5 * sstep(4.3, 5.2, p.z) * (0.6 + 0.4 * ruido(p, 2.0, 8))   # fuligem no topo
        if j >= len(perfil) - 3:
            k = 0.12
        return tuple(x * k for x in c)
    grade(M, n, len(perfil) - 1, pos, lambda i, j: (2 * i / n + 0.13, vv[j] / esc), cor=tom, fecha_u=True)
    # fundo da boca
    an = [aneis[-1][0][i][0] + Vector((0, 0, 4.80)) for i in range(n)]
    M.add(an, [tuple(range(n))], [tuple((p.x, p.y) for p in an)], (0.05, 0.05, 0.05))
    return M


# ---------------------------------------------------------------- madeira

def T(M, p0, p1, w, h, **k):
    k.setdefault("tom", rng.uniform(0.85, 1.18))
    k.setdefault("quina", 0.12)
    viga(M, p0, p1, w, h, T_ESC, rng=rng, **k)


def estrutura():
    M = Malha()
    z = (Z0 + ZS) / 2 - 0.005
    e = HX + P / 2
    f = HY + P / 2
    # baldrame
    for s in (-1, 1):
        T(M, (-e - 0.03, s * HY, z), (e + 0.03, s * HY, z), P + 0.02, ZS - Z0 + 0.01, tom=0.85)
        T(M, (s * HX, -f + P, z), (s * HX, f - P, z), P + 0.01, ZS - Z0, tom=0.85)
    # esteios
    frente = [-HX, PORTA[0] - P / 2, PORTA[1] + P / 2, JAN_F[0] - P / 2, JAN_F[1] + P / 2, HX]
    fundo = [-HX, -0.80, 0.80, HX]
    for x in frente:
        T(M, (x, -HY, ZS), (x, -HY, ZT0), P * (1.12 if abs(x) == HX else 1), P * 1.05, cima=(0, 1, 0))
    for x in fundo:
        T(M, (x, HY, ZS), (x, HY, ZT0), P * (1.12 if abs(x) == HX else 1), P * 1.05, cima=(0, 1, 0))
    lat_d = [JAN_L[0] - P / 2, JAN_L[1] + P / 2]
    for y in lat_d:
        T(M, (HX, y, ZS), (HX, y, ZT0), P, P * 1.02, cima=(1, 0, 0))
    for y in (-0.66, 0.66):
        T(M, (-HX, y, ZS), (-HX, y, ZT0), P * 0.9, P * 1.02, cima=(1, 0, 0))
    # frechais e vigas de amarração
    zt = (ZT0 + ZT) / 2
    for s in (-1, 1):
        T(M, (-e - 0.36, s * HY, zt), (e + 0.36, s * HY, zt), P * 1.05, ZT - ZT0)
    for x in (-HX, -1.0, 1.0, HX):
        T(M, (x, -f - 0.06, zt + 0.02), (x, f + 0.06, zt + 0.02), P, P * 1.05, tom=0.95)
    # travessas (altura do meio) e escoras
    w = P * 0.82
    def trav_x(x0, x1, y, z):
        T(M, (x0 + P / 2, y, z), (x1 - P / 2, y, z), w, w)
    def trav_y(y0, y1, x, z):
        T(M, (x, y0 + P / 2, z), (x, y1 - P / 2, z), w, w)
    zm = 1.42
    trav_x(frente[0], frente[1], -HY, zm)
    trav_x(frente[2], frente[3], -HY, zm)
    trav_x(frente[4], frente[5], -HY, zm)
    for z in (JAN_F[2] - w / 2, JAN_F[3] + w / 2):
        trav_x(frente[3], frente[4], -HY, z)
    for a, b in zip(fundo, fundo[1:]):
        trav_x(a, b, HY, zm)
    trav_y(-HY, lat_d[0], HX, zm)
    trav_y(lat_d[1], HY, HX, zm)
    for z in (JAN_L[2] - w / 2, JAN_L[3] + w / 2):
        trav_y(lat_d[0], lat_d[1], HX, z)
    trav_y(-HY, -0.66, -HX, zm)
    trav_y(0.66, HY, -HX, zm)
    # escoras curvas nos cantos
    b = 0.13
    def esc(p0, p1, cima, arco=0.05):
        # a face de fora fica quase rente à dos esteios (o reboco ondula ~2 cm)
        T(M, p0, p1, P * 0.96, b, cima=cima, arco=arco, passo=0.22)
    zb, za = ZS + 0.05, zm - 0.10
    esc((-HX + 0.10, -HY, za), (frente[1] - 0.14, -HY, zb), (0, 0, 1))
    esc((HX - 0.08, -HY, za), (frente[4] + 0.12, -HY, zb), (0, 0, 1), 0.02)
    esc((frente[2] + 0.12, -HY, zb), (frente[3] - 0.10, -HY, za), (0, 0, 1), -0.04)
    esc((-HX + 0.10, HY, za), (-0.80 - 0.14, HY, zb), (0, 0, 1))
    esc((HX - 0.10, HY, za), (0.80 + 0.14, HY, zb), (0, 0, 1))
    esc((HX, -HY + 0.10, za), (HX, lat_d[0] - 0.12, zb), (0, 0, 1))
    esc((HX, HY - 0.10, za), (HX, lat_d[1] + 0.12, zb), (0, 0, 1))
    esc((-HX, -HY + 0.10, za), (-HX, -0.66 - 0.12, zb), (0, 0, 1))
    esc((-HX, HY - 0.10, za), (-HX, 0.66 + 0.12, zb), (0, 0, 1))
    # oitões: pendural, linha alta e escoras
    for s in (-1, 1):
        x = s * HX
        T(M, (x, -0.98, 3.13), (x, 0.98, 3.13), P * 1.04, P * 0.85)
        T(M, (x, 0, ZT + 0.03), (x, 0, 3.06), P * 0.85, P * 1.04, cima=(1, 0, 0))
        T(M, (x, 0, 3.20), (x, 0, 3.95), P * 0.75, P * 1.04, cima=(1, 0, 0))
        esc((x, -0.95, ZT + 0.03), (x, -0.55, 3.06), (0, 1, 0), 0.03)
        esc((x, 0.95, ZT + 0.03), (x, 0.55, 3.06), (0, -1, 0), 0.03)
    # telhado: caibros, linhas, terças e cumeeira
    xs = [-HX, -1.62, -1.0, -0.34, 0.34, 1.0, 1.68, HX]
    hc = 0.12
    for x in xs:
        larg = P * 1.08 if abs(x) == HX else 0.10
        for s in (-1, 1):
            o = hc / 2 / COS
            ye = 2.27 + rng.uniform(-0.03, 0.03)
            T(M, (x, s * ye, zcaibro(ye) - o), (x, s * 0.02, zcaibro(0.02) - o), larg, hc, passo=0.7, quina=0.05)
        if abs(x) < HX:
            T(M, (x + 0.07, -0.86, 3.28), (x + 0.07, 0.86, 3.28), 0.06, 0.11, passo=0.9)
    # ponta dos caibros da beirada lateral (sustenta a palha além do oitão)
    for s in (-1, 1):
        for y in (0.0, 1.0, -1.0):
            zz = zcaibro(y) - (0.17 if y == 0 else 0.20)
            if s == 1:
                T(M, (-HX - 0.36, y, zz), (HX + 0.36, y, zz), 0.13, 0.13, passo=0.8)
    for x in (-1.0, 1.0):
        T(M, (x, 0, ZT + 0.03), (x, 0, 3.9), 0.13, 0.13, cima=(1, 0, 0))
        for s in (-1, 1):
            esc((x, s * 0.06, 2.75), (x, s * 0.62, 3.38), (0, 0, 1), 0.02)
    # soleira, batente da porta e pinázios
    T(M, (PORTA[0], -HY - 0.02, ZS - 0.02), (PORTA[1], -HY - 0.02, ZS - 0.02), P + 0.05, 0.05, tom=1.1)
    xm = (JAN_F[0] + JAN_F[1]) / 2
    T(M, (xm, -HY, JAN_F[2]), (xm, -HY, JAN_F[3]), 0.05, 0.05)
    T(M, (JAN_F[0], -HY, 1.63), (JAN_F[1], -HY, 1.63), 0.045, 0.045)
    ym = (JAN_L[0] + JAN_L[1]) / 2
    T(M, (HX, ym, JAN_L[2]), (HX, ym, JAN_L[3]), 0.05, 0.05)
    T(M, (HX, JAN_L[0], 1.63), (HX, JAN_L[1], 1.63), 0.045, 0.045)
    # varas de aveleira que prendem a cumeeira de palha
    for s in (-1, 1):
        for d in (0.16, 0.46):
            pts = []
            for i in range(15):
                x = mix(-2.74, 2.74, i / 14)
                pts.append(topo_palha(x, s * d, 0.082) + Vector((0, 0, 0.004 * rng.uniform(-1, 1))))
            tubo(M, pts, [0.013] * 15, 5, T_ESC, cor=(1.5, 1.4, 1.2), rng=rng)
        n = 26
        for i in range(n):
            x0, x1 = mix(-2.70, 2.70, i / n), mix(-2.70, 2.70, (i + 1) / n)
            a, c = (0.16, 0.46) if i % 2 else (0.46, 0.16)
            tubo(M, [topo_palha(x0, s * a, 0.086), topo_palha((x0 + x1) / 2, s * (a + c) / 2, 0.092), topo_palha(x1, s * c, 0.086)],
                 [0.010] * 3, 4, T_ESC, cor=(1.5, 1.4, 1.2), rng=rng)
    return M


def assoalho():
    M = Malha()
    y = -1.70
    while y < 1.70:
        w = min(rng.uniform(0.19, 0.27), 1.72 - y)
        if w < 0.06:
            break
        viga(M, (-2.22, y + w / 2, Z0 + 0.012), (2.22, y + w / 2, Z0 + 0.012 + rng.uniform(-0.004, 0.004)), w - 0.008, 0.04, "tabua",
             passo=1.2, cham=0.004, torto=0.003, tom=rng.uniform(0.60, 0.92), rng=rng)
        y += w
    return M


# ---------------------------------------------------------------- paredes

def tom_reboco(p):
    k = 0.96 + 0.10 * ruido(p, 1.1, 5) + 0.05 * ruido(p, 4.0, 2)
    sujo = sstep(0.62 + 0.55, 0.60, p.z + 0.25 * ruido(p, 2.2, 9)) * 0.42
    cor = Vector((k, k * 0.985, k * 0.95))
    return tuple(cor * (1 - sujo) + Vector((0.50, 0.40, 0.28)) * sujo)


def painel(M, eixo, c, lado, a0, a1, z0, z1, esp=0.105, q=0.19):
    """Painel de reboco: `eixo` 'x' (parede em y = c) ou 'y' (parede em x = c). `z1` número ou função de a."""
    zt = z1 if callable(z1) else (lambda a: z1)
    nu = max(2, int(round((a1 - a0) / q)))
    hmax = max(zt(a0), zt(a1), zt((a0 + a1) / 2)) - z0
    nv = max(2, int(round(hmax / q)))
    for s in (1, -1):
        def pos(i, j):
            a = mix(a0, a1, i / nu)
            z = mix(z0, zt(a), j / nv)
            p = Vector((a, c, z)) if eixo == "x" else Vector((c, a, z))
            borda = min(1.0, 4 * min(i / nu, 1 - i / nu, j / nv, 1 - j / nv) + 0.15)
            d = esp / 2 + (0.020 * ruido(p, 2.3, 1) + 0.008 * ruido(p, 6.0, 4)) * borda + 0.010 * borda
            o = Vector((0, 1, 0)) if eixo == "x" else Vector((1, 0, 0))
            return p + o * (s * lado * d)
        flip = (s * lado > 0) == (eixo == "x")
        grade(M, nu, nv, pos, lambda i, j: ((mix(a0, a1, i / nu) * (1 if flip else -1)) / 2.0 + c * 0.37 + s * 0.21,
                                             mix(z0, zt(mix(a0, a1, i / nu)), j / nv) / 2.0),
              cor=lambda i, j, p: tom_reboco(p) if s > 0 else tuple(0.92 * x for x in tom_reboco(p)), inverter=flip)
    # bordas (fecham o painel: aparecem se a madeira em volta sumir)
    o = Vector((0, 1, 0)) if eixo == "x" else Vector((1, 0, 0))
    cont = [(a0, z0), (a1, z0), (a1, zt(a1)), (a0, zt(a0))]
    if zt(a1) - z0 < 0.02:
        cont = cont[:2] + cont[3:]
    elif zt(a0) - z0 < 0.02:
        cont = cont[:3]
    for (aa, za), (ab, zb) in zip(cont, cont[1:] + cont[:1]):
        if eixo == "x":
            A, B = Vector((aa, c, za)), Vector((ab, c, zb))
        else:
            A, B = Vector((c, aa, za)), Vector((c, ab, zb))
        h = o * (esp / 2)
        q4 = [A - h, B - h, B + h, A + h]
        if eixo == "x":
            q4 = q4[::-1]
        M.add(q4, [(0, 1, 2, 3)], [((0, 0), ((B - A).length / 2, 0), ((B - A).length / 2, esp / 2), (0, esp / 2))], (0.6, 0.52, 0.42))


def paredes():
    M = Malha()
    zm = 1.42
    w = P * 0.82 / 2
    r = 0.03     # entra na madeira
    def alto(a0, a1, eixo, c, lado):
        painel(M, eixo, c, lado, a0 + P / 2 - r, a1 - P / 2 + r, ZS - r, zm - w + r)
        painel(M, eixo, c, lado, a0 + P / 2 - r, a1 - P / 2 + r, zm + w - r, ZT0 + r)
    f = [-HX, PORTA[0] - P / 2, PORTA[1] + P / 2, JAN_F[0] - P / 2, JAN_F[1] + P / 2, HX]
    alto(f[0], f[1], "x", -HY, -1)
    alto(f[2], f[3], "x", -HY, -1)
    alto(f[4], f[5], "x", -HY, -1)
    for (a0, a1, z0, z1, eixo, c, lado) in ((JAN_F[0], JAN_F[1], JAN_F[2], JAN_F[3], "x", -HY, -1),
                                             (JAN_L[0], JAN_L[1], JAN_L[2], JAN_L[3], "y", HX, 1)):
        painel(M, eixo, c, lado, a0 - r, a1 + r, ZS - r, z0 - 2 * w + r)
        painel(M, eixo, c, lado, a0 - r, a1 + r, z1 + 2 * w - r, ZT0 + r)
    b = [-HX, -0.80, 0.80, HX]
    for a0, a1 in zip(b, b[1:]):
        alto(a0, a1, "x", HY, 1)
    alto(-HY, JAN_L[0] - P / 2, "y", HX, 1)
    alto(JAN_L[1] + P / 2, HY, "y", HX, 1)
    alto(-HY, -0.66, "y", -HX, -1)
    alto(0.66, HY, "y", -HX, -1)
    # oitões
    for s in (-1, 1):
        topo = lambda a: max(ZT, zcaibro(a) - 0.05)
        painel(M, "y", s * HX, s, -1.86, -0.02, ZT - 0.02, topo, q=0.21)
        painel(M, "y", s * HX, s, 0.02, 1.86, ZT - 0.02, topo, q=0.21)
    return M


# ---------------------------------------------------------------- telhado

XB = 2.80      # beirada lateral
YB = 2.42      # beiral
RC = 0.16      # raio da curva da cumeeira


def topo_palha(x, y, extra=0.0):
    """Superfície de fora da palha em (x, y), já com a ondulação."""
    a = abs(y)
    # cumeeira arredondada: hipérbole no lugar da quina
    yy = math.sqrt(a * a + RC * RC)
    z = RID + GR / COS + 0.075 - INC * yy
    q = Vector((x, y, z))
    n = Vector((0, math.copysign(INC * COS, y) * min(1, a / 0.2), COS))
    d = 0.050 * ruido(q, 0.75, 11) + 0.022 * ruido(q, 2.6, 12)
    sela = -0.035 * math.cos(x / XB * math.pi / 2) ** 2      # cumeeira levemente selada
    bx = XB - abs(x)
    arred = -0.11 * (1 - sstep(0.0, 0.22, bx)) ** 2
    return q + n.normalized() * (d + extra + arred) + Vector((0, 0, sela))


def telhado():
    M = Malha()
    E = 1.5
    def tom_p(p, k=1.0):
        t = k * (0.98 + 0.20 * ruido(p, 0.8, 21) + 0.10 * ruido(p, 3.1, 22))
        musgo = 0.22 * sstep(0.15, 0.6, ruido(p, 0.9, 25)) * sstep(3.9, 2.4, p.z)
        return (t * (1.05 - musgo), t * (1.0 - musgo * 0.3), t * (0.90 - musgo))
    nx = 46
    xs = [math.sin(math.pi * (i / nx - 0.5)) * 0.35 + (2 * i / nx - 1) * 0.65 for i in range(nx + 1)]
    ny = 15
    comp_v = lambda y: math.sqrt(y * y + RC * RC) / COS
    # perfil em meia seção: cumeeira → beiral (fora), curva do beiral, por dentro até a cumeeira
    fora = [YB * (k / ny) for k in range(ny + 1)]
    for s in (-1, 1):
        def beiral(x):
            return 0.045 * ruido((x, s * 5.0, 0), 1.4, 31) + 0.02 * ruido((x, s, 0), 5.0, 32)
        dent = ny + 1
        linhas = ny + 4 + dent
        dir_desce = Vector((0, s * COS, -INC * COS))
        nr = Vector((0, s * INC * COS, COS))

        def pos(i, j):
            x = xs[i] * (XB + 0.03 * ruido((0, j * 0.4, s), 1.3, 33))
            e = beiral(x)
            if j <= ny:
                y = fora[j]
                k = sstep(YB - 0.5, YB, y)
                return topo_palha(x, s * y) + dir_desce * (e * k)
            borda = topo_palha(x, s * YB) + dir_desce * e
            esp = GR - 0.02 - 0.11 * (1 - sstep(0.0, 0.22, XB - abs(x))) ** 2     # a beirada lateral é mais fina
            if j <= ny + 3:
                a = (j - ny) / 4 * math.pi / 2 * 1.25
                return borda + dir_desce * (0.075 * math.sin(a)) - nr * (esp * [0, 0.16, 0.45, 0.80][j - ny])
            y = min(fora[ny - (j - ny - 4)], YB - 0.03)       # por dentro, os mesmos y de fora: as testas casam
            z = zcaibro(y) + 0.012 + 0.012 * ruido((x, y, s), 3.0, 34)
            return Vector((x * 0.985, s * y, z)) + dir_desce * (e * (1 if j == ny + 4 else 0))
        vv = [0.0]
        for j in range(1, linhas):
            vv.append(vv[-1] + (pos(nx // 2, j) - pos(nx // 2, j - 1)).length)

        def tom(i, j, p):
            k = 1.0 if j <= ny else (0.72 if j <= ny + 3 else 0.5)
            return tom_p(p, k)
        # o v da textura cresce para cima: a palha desce o telhado
        grade(M, nx, linhas - 1, pos, lambda i, j: (xs[i] * XB / E * s, (RC - vv[j]) / E), cor=tom, inverter=(s < 0))
        # testa da beirada lateral: liga a superfície de fora com a de dentro
        for lx, i0 in ((-1, 0), (1, nx)):
            def pt(i, j, lx=lx, i0=i0):
                p = pos(i0, i).lerp(pos(i0, 2 * ny + 4 - i), j / 3)
                p.x += lx * 0.045 * math.sin(math.pi * j / 3) + (lx * 0.02 * ruido(p, 5, 35) if 0 < j < 3 else 0)
                return p
            grade(M, ny, 3, pt, lambda i, j: (j * GR / 3 / E + 0.3, -i * YB / ny / COS / E), cor=lambda i, j, p: tom_p(p, 0.80 - 0.10 * j),
                  inverter=(s * lx > 0))
            # ponta do beiral: fecha a curva do corte da palha
            c = [pos(i0, ny + k) for k in range(5)]
            meio = sum(c, Vector()) / 5 + Vector((lx * 0.02, 0, 0))
            for k in range(5):
                t = [c[k], c[(k + 1) % 5], meio]
                if (t[1] - t[0]).cross(t[2] - t[0]).x * lx < 0:
                    t.reverse()
                M.add(t, [(0, 1, 2)], [tuple((q.y / E, q.z / E) for q in t)], tom_p(meio, 0.65))
    # capa da cumeeira: segunda camada com a borda recortada em ondas
    nxc, nyc = 56, 10
    def capa(i, j):
        x = mix(-XB - 0.02, XB + 0.02, i / nxc)
        onda = 0.60 + 0.075 * math.cos(x * 2 * math.pi / 0.56) + 0.025 * ruido((x, 0, 0), 3, 41)
        f = 2 * j / nyc - 1
        y = onda * f
        ex = 0.075 if 0 < j < nyc else 0.0
        ex *= 1 if 0 < i < nxc else 0.6
        return topo_palha(x, y, ex) + Vector((0, 0, 0))
    grade(M, nxc, nyc, capa, lambda i, j: (mix(-XB, XB, i / nxc) / E * 1.0 + 0.4, -abs(2 * j / nyc - 1) * 0.62 / COS / E + 0.12),
          cor=lambda i, j, p: tom_p(p, 1.12 if 0 < j < nyc else 0.6), inverter=False)
    # testa da capa nas pontas
    for lx, i in ((-1, 0), (1, nxc)):
        c = [capa(i, j) for j in range(nyc + 1)]
        d = [topo_palha(lx * XB * 0.98, p.y, -0.02) for p in c]
        for j in range(nyc):
            q = (c[j], c[j + 1], d[j + 1], d[j])
            q = q if lx > 0 else q[::-1]
            M.add(q, [(3, 2, 1, 0)], [((0, 0), (0.1, 0), (0.1, 0.05), (0, 0.05))], tom_p(c[j], 0.8))
    # franja: feixes de palha soltos no beiral, nas laterais e na borda da capa
    def fio(p, d, w, c, tom):
        lado = d.cross(Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-1, 1)))).normalized() * w / 2
        u, v = rng.random(), rng.random()
        q = [p - lado, p + lado, p + d * c + lado * 0.35, p + d * c - lado * 0.35]
        uv = ((u, v), (u + w / E, v), (u + w / E * 0.7, v - c / E), (u + w / E * 0.3, v - c / E))
        M.add(q, [(0, 1, 2, 3)], [uv], tom)
    for s in (-1, 1):
        dd = Vector((0, s * COS, -INC * COS))
        nr = Vector((0, s * INC * COS, COS))
        for k in range(210):
            x = rng.uniform(-XB + 0.02, XB - 0.02)
            e = 0.045 * ruido((x, s * 5.0, 0), 1.4, 31) + 0.02 * ruido((x, s, 0), 5.0, 32)
            f = rng.random()
            p = topo_palha(x, s * YB) + dd * (e + 0.05 * math.sin(math.pi * f) - 0.02) - nr * (GR * 0.85 * f)
            d = (dd + Vector((rng.uniform(-0.2, 0.2), 0, rng.uniform(-0.35, 0.05)))).normalized()
            fio(p, d, rng.uniform(0.014, 0.032), rng.uniform(0.05, 0.13), tom_p(p, rng.uniform(0.65, 1.05)))
        for lx in (-1, 1):
            for k in range(85):
                y = rng.uniform(0.02, YB)
                f = rng.random()
                a = topo_palha(lx * XB, s * y)
                p = a - nr * (GR * 0.9 * f) + Vector((lx * 0.03 * math.sin(math.pi * f), 0, 0))
                d = (dd * 0.8 + Vector((lx * rng.uniform(0.25, 0.9), 0, rng.uniform(-0.2, 0.1)))).normalized()
                fio(p, d, rng.uniform(0.014, 0.03), rng.uniform(0.05, 0.12), tom_p(p, rng.uniform(0.65, 1.05)))
    return M


# ---------------------------------------------------------------- porta e janelas

def folha(M, origem, ang, larg, alt, ntab, frente, rng, tex="tabua", ledos=(0.15, 0.85), diagonal=False, anel=False, tom0=0.75):
    """Folha de tábuas verticais. `origem`: dobradiça embaixo; `ang`: direção da folha no plano (graus, 0 = +X);
    `frente`: +1/-1, lado de fora."""
    a = math.radians(ang)
    dx = Vector((math.cos(a), math.sin(a), 0))
    n = Vector((-math.sin(a), math.cos(a), 0)) * frente
    o = Vector(origem)
    w = larg / ntab
    e = 0.032
    for i in range(ntab):
        c = o + dx * (w * (i + 0.5))
        dz = rng.uniform(-0.008, 0.008)
        viga(M, c + Vector((0, 0, 0.005 - dz)), c + Vector((0, 0, alt - 0.005 + dz)), w - 0.006, e, tex, cima=n, passo=0.6, cham=0.005,
             torto=0.002, tom=tom0 * rng.uniform(0.85, 1.15), rng=rng)
    for f in ledos:
        z = Vector((0, 0, alt * f))
        viga(M, o + z + dx * 0.03 - n * 0.033, o + z + dx * (larg - 0.03) - n * 0.033, 0.09, 0.034, tex, cima=n, passo=0.5, cham=0.006,
             torto=0.002, tom=tom0 * 0.95, rng=rng)
        # dobradiça de ferro (tira escura do lado de fora) e cravos
        viga(M, o + z - dx * 0.02 + n * 0.020, o + z + dx * (larg * 0.72) + n * 0.020, 0.042, 0.010, tex, cima=n, passo=0.4, cham=0.003,
             torto=0.001, tom=(0.17, 0.17, 0.18), rng=rng, afina=0.55, tampa=1.0)
        for k in range(4):
            c = o + z + dx * (larg * (0.06 + 0.19 * k)) + n * 0.026
            tubo(M, [c, c + n * 0.007], [0.010, 0.006], 6, tex, cor=(0.20, 0.20, 0.21), rng=rng)
    if diagonal:
        viga(M, o + dx * 0.10 + Vector((0, 0, alt * ledos[0] + 0.06)) - n * 0.033, o + dx * (larg - 0.10) + Vector((0, 0, alt * ledos[1] - 0.06)) - n * 0.033,
             0.09, 0.03, tex, cima=n, passo=0.5, cham=0.006, torto=0.002, tom=tom0 * 0.9, rng=rng)
    if anel:
        c = o + dx * (larg - 0.09) + Vector((0, 0, alt * 0.52)) + n * 0.028
        pts = [c + dx * (0.045 * math.sin(2 * math.pi * k / 12)) + Vector((0, 0, 0.045 * math.cos(2 * math.pi * k / 12) - 0.045)) + n * 0.006 for k in range(13)]
        tubo(M, pts, [0.007] * 13, 6, tex, cor=(0.18, 0.18, 0.19), rng=rng, ponta=False)
        tubo(M, [c - n * 0.012, c + n * 0.016], [0.022, 0.014], 8, tex, cor=(0.18, 0.18, 0.19), rng=rng)


def porta():
    M = Malha()
    folha(M, (PORTA[0] + 0.012, -HY - 0.045, ZS + 0.012), -34, PORTA[1] - PORTA[0] - 0.02, ZT0 - ZS - 0.03, 5, -1, rng,
          ledos=(0.14, 0.84), diagonal=True, anel=True, tom0=0.80)
    return M


def venezianas():
    M = Malha()
    w = (JAN_F[1] - JAN_F[0]) / 2 - 0.005
    h = JAN_F[3] - JAN_F[2]
    y = -HY - P * 1.05 / 2 - 0.028
    folha(M, (JAN_F[0] - 0.01, y, JAN_F[2]), 180 + 17, w, h, 3, 1, rng, tom0=0.72, ledos=(0.18, 0.82))
    folha(M, (JAN_F[1] + 0.01, y, JAN_F[2]), -38, w, h, 3, -1, rng, tom0=0.72, ledos=(0.18, 0.82))
    w = (JAN_L[1] - JAN_L[0]) / 2 - 0.005
    x = HX + P * 1.02 / 2 + 0.028
    folha(M, (x, JAN_L[0] - 0.01, JAN_L[2]), -90 + 24, w, h, 3, 1, rng, tom0=0.72, ledos=(0.18, 0.82))
    folha(M, (x, JAN_L[1] + 0.01, JAN_L[2]), 90 - 14, w, h, 3, -1, rng, tom0=0.72, ledos=(0.18, 0.82))
    return M


def main():
    limpar()
    alt = Altura("pedra_seca")
    # a palha é de dupla face: a franja são fitas soltas e as testas do beiral têm frestas finas
    mats = {n: material(n, t, dupla=(n == "Thatch")) for n, t in (("Stone", "pedra_seca"), ("Plaster", "reboco"), ("DarkOak", "carvalho"), ("Thatch", "palha_teto"),
                                            ("Planks", "tabua"))}
    obs = [soco(alt).objeto("StoneBase", [mats["Stone"]], 60), paredes().objeto("Walls", [mats["Plaster"]], 50),
           estrutura().objeto("Timber", [mats["DarkOak"]], 40), telhado().objeto("Roof", [mats["Thatch"]], 70),
           porta().objeto("Door", [mats["Planks"]], 40), venezianas().objeto("Shutters", [mats["Planks"]], 40),
           chamine(alt).objeto("Chimney", [mats["Stone"]], 60), assoalho().objeto("Floor", [mats["Planks"]], 40)]
    assar_ao(obs, dist=0.75, raios=24, minimo=0.32)
    exportar(obs, "cottage")
    g = lambda x, y, z: (round(x, 3), round(z, 3), round(-y, 3))
    print("PORTA godot min", g(PORTA[0], -HY, ZS), "max", g(PORTA[1], -HY, ZT0))
    print("JANELA FRENTE", g(JAN_F[0], -HY, JAN_F[2]), g(JAN_F[1], -HY, JAN_F[3]))
    print("JANELA LATERAL", g(HX, JAN_L[1], JAN_L[2]), g(HX, JAN_L[0], JAN_L[3]))


main()
