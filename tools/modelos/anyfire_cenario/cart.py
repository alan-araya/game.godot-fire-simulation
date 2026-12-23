"""Carroça de mão de duas rodas, ~2,2 m com os varais (para +X), com um monte de palha dentro."""

import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cenario_base import *  # noqa: E402,F403

rng = random.Random(9)
CX, W = -0.42, 0.36          # centro da caixa em x, meia largura por dentro
X0, X1 = -1.04, 0.20         # caixa
ZF = 0.60                    # assoalho
RAIO, YR = 0.42, 0.505       # roda


def B(M, p0, p1, w, h, **k):
    k.setdefault("tom", rng.uniform(0.72, 1.02))
    k.setdefault("quina", 0.10)
    k.setdefault("cham", 0.006)
    k.setdefault("torto", 0.003)
    k.setdefault("passo", 0.30)
    viga(M, p0, p1, w, h, "tabua", rng=rng, **k)


def anel(M, c, r0, r1, larg, n, tex, tom=1.0, mat=0):
    """Aro com eixo em Y: raio interno r0, externo r1, secção retangular chanfrada."""
    ch = min(0.006, (r1 - r0) * 0.3)
    w = larg / 2
    sec = [(r0 + ch, -w), (r1 - ch, -w), (r1, -w + ch), (r1, w - ch), (r1 - ch, w), (r0 + ch, w), (r0, w - ch), (r0, -w + ch)]
    per = [0.0]
    for a, b in zip(sec, sec[1:] + sec[:1]):
        per.append(per[-1] + math.hypot(a[0] - b[0], a[1] - b[1]))
    e = ESCALA[tex]
    volta = 2 * math.pi * (r0 + r1) / 2
    grade(M, 8, n, lambda i, j: c + Vector((sec[i % 8][0] * math.cos(2 * math.pi * j / n), sec[i % 8][1], sec[i % 8][0] * math.sin(2 * math.pi * j / n))),
          lambda i, j: (per[i] / e, volta * j / n / e), cor=lambda i, j, p: (tom * (0.92 + 0.12 * math.sin(j * 2.4)),) * 3, fecha_u=True, mat=mat)


def roda(M, F, s):
    c = Vector((CX, s * YR, RAIO))
    anel(M, c, RAIO - 0.072, RAIO - 0.010, 0.050, 30, "tabua", 0.86)
    anel(F, c, RAIO - 0.011, RAIO, 0.054, 36, "ferro", 1.0)
    # cubo torneado
    pf = [(-0.085, 0.040), (-0.078, 0.052), (-0.045, 0.060), (0, 0.068), (0.045, 0.060), (0.078, 0.052), (0.085, 0.040)]
    tubo(M, [c + Vector((0, y, 0)) for y, _ in pf], [r for _, r in pf], 14, "tabua", rng=rng, base=True, cor=(0.75, 0.74, 0.72))
    for y in (-0.062, 0.062):
        anel(F, c + Vector((0, y, 0)), 0.050, 0.061, 0.016, 14, "ferro")
    y = s * 0.088
    tubo(F, [c + Vector((0, y - s * 0.01, 0)), c + Vector((0, y + s * 0.02, 0)), c + Vector((0, y + s * 0.03, 0))], [0.026, 0.026, 0.018], 10, "ferro", rng=rng)
    fase = rng.uniform(0, 1)
    for k in range(10):
        a = 2 * math.pi * (k + fase) / 10
        d = Vector((math.cos(a), 0, math.sin(a)))
        B(M, c + d * 0.050, c + d * (RAIO - 0.065), 0.034, 0.028, cima=(0, 1, 0), afina=0.82, cham=0.009, torto=0.0015, tom=rng.uniform(0.78, 0.98))


def main():
    limpar()
    M, F, P = Malha(), Malha(), Malha()
    for s in (-1, 1):
        roda(M, F, s)
        # varal: da traseira da caixa até o cabo, subindo de leve
        y = s * 0.27
        pts = [(X0 + 0.02, 0.535), (-0.4, 0.535), (0.25, 0.540), (0.75, 0.60), (1.10, 0.70)]
        for (a, za), (b, zb) in zip(pts, pts[1:]):
            B(M, (a, y, za), (b + 0.012, y, zb), 0.055, 0.062, tom=0.86, passo=0.35)
        # perna de apoio
        B(M, (0.30, y, 0.0), (0.24, y, 0.52), 0.050, 0.050, cima=(1, 0, 0), tom=0.80)
        B(M, (0.27, y, 0.22), (0.62, y, 0.555), 0.034, 0.034, tom=0.85)
    B(M, (0.275, -0.27, 0.20), (0.275, 0.27, 0.20), 0.036, 0.040, tom=0.85)
    # cabo
    tubo(M, [Vector((1.07, -0.36 + 0.72 * i / 6, 0.695)) for i in range(7)], [0.019, 0.021, 0.021, 0.021, 0.021, 0.021, 0.019], 10, "tabua", rng=rng,
         base=True, cor=(0.95, 0.90, 0.84))
    # eixo e calços
    B(M, (CX, -YR + 0.07, RAIO), (CX, YR - 0.07, RAIO), 0.070, 0.070, tom=0.72)
    for s in (-1, 1):
        B(M, (CX, s * 0.27, RAIO + 0.03), (CX, s * 0.27, 0.51), 0.10, 0.055, cima=(0, 1, 0), tom=0.80)
    for x in (X0 + 0.10, CX, X1 - 0.10):
        B(M, (x, -W - 0.02, ZF - 0.030), (x, W + 0.02, ZF - 0.030), 0.055, 0.045, tom=0.80)
    # assoalho e laterais
    n = 6
    for i in range(n):
        y = mix(-W, W, (i + 0.5) / n)
        B(M, (X0, y, ZF + 0.003), (X1, y, ZF + 0.003), 2 * W / n - 0.007, 0.020, passo=0.45)
    for s in (-1, 1):
        for k in range(2):
            z = ZF + 0.085 + 0.140 * k
            B(M, (X0 - 0.01, s * (W + 0.012), z), (X1 + 0.01, s * (W + 0.012), z), 0.022, 0.130, passo=0.35)
        for x in (X0 + 0.07, CX, X1 - 0.07):
            B(M, (x, s * (W + 0.040), ZF - 0.055), (x + rng.uniform(-0.008, 0.008), s * (W + 0.046), ZF + 0.325), 0.050, 0.034, cima=(0, 1, 0), tom=0.80)
    for x, s in ((X0, -1), (X1, 1)):
        for k in range(2):
            z = ZF + 0.080 + 0.135 * k
            B(M, (x, -W, z), (x, W, z), 0.022, 0.125, passo=0.3)
        for y in (-0.2, 0.2):
            B(M, (x + s * 0.028, y, ZF - 0.02), (x + s * 0.028, y, ZF + 0.28), 0.045, 0.030, cima=(1, 0, 0), tom=0.82)
    # ferragens: cantoneiras, tiras e parafusos
    tira = dict(cham=0.001, torto=0.0006, rng=rng, passo=0.2, tampa=1)
    for x, sx in ((X0, -1), (X1, 1)):
        for s in (-1, 1):
            for k in range(2):
                z = ZF + 0.085 + 0.140 * k
                viga(F, (x + sx * 0.012, s * (W + 0.0255), z), (x - sx * 0.14, s * (W + 0.0255), z), 0.004, 0.034, "ferro", **tira)
                viga(F, (x + sx * 0.0135, s * (W + 0.027), z), (x + sx * 0.0135, s * (W - 0.10), z), 0.004, 0.034, "ferro", **tira)
                for d in (0.05, 0.11):
                    c = Vector((x - sx * d, s * (W + 0.027), z))
                    tubo(F, [c, c + Vector((0, s * 0.005, 0))], [0.009, 0.006], 7, "ferro", rng=rng)
    for s in (-1, 1):
        for x in (X0 + 0.07, CX, X1 - 0.07):
            for z in (ZF + 0.085, ZF + 0.225):
                c = Vector((x, s * (W + 0.060), z))
                tubo(F, [c, c + Vector((0, s * 0.008, 0))], [0.010, 0.007], 7, "ferro", rng=rng)
        viga(F, (CX - 0.06, s * 0.27, RAIO - 0.038), (CX + 0.06, s * 0.27, RAIO - 0.038), 0.05, 0.005, "ferro", **tira)
        viga(F, (1.005, s * 0.27, 0.665), (1.095, s * 0.27, 0.690), 0.062, 0.070, "ferro", cham=0.004, torto=0.0008, rng=rng, tampa=1)
    # palha: monte dentro da caixa, passando um pouco das bordas
    xm, hx, hy = (X0 + X1) / 2, (X1 - X0) / 2 - 0.013, W - 0.003

    def monte(i, j, nu=20, nv=13):
        u, v = 2 * i / nu - 1, 2 * j / nv - 1
        b = max(0.0, (1 - abs(u) ** 2.6) * (1 - abs(v) ** 2.6))
        p = Vector((xm + hx * u, hy * v, ZF))
        z = ZF + 0.10 + 0.32 * b ** 0.65 * (1 + 0.18 * u) + 0.05 * ruido(p, 4.5, 2) + 0.02 * ruido(p, 12, 4)
        if b == 0.0:            # a borda desce até o assoalho: não sobra vão por baixo
            z = ZF + 0.012
        return Vector((p.x, p.y, z))
    grade(P, 20, 13, monte, lambda i, j: (monte(i, j).x / 0.8, monte(i, j).y / 0.8), cor=lambda i, j, p: (0.92 + 0.2 * ruido(p, 4, 7),) * 3)
    for k in range(120):
        u, v = rng.uniform(-0.96, 0.96), rng.uniform(-0.96, 0.96)
        p = monte((u + 1) * 10, (v + 1) * 6.5)
        fora = Vector((u * 0.5, v * 0.9, 0))
        n = (fora * 0.7 + Vector((0, 0, 1))).normalized()
        a = rng.uniform(0, 2 * math.pi)
        d = (Vector((math.cos(a), math.sin(a), 0)) * 0.9 + fora * 0.6 + Vector((0, 0, rng.uniform(0.0, 0.45)))).normalized()
        t = rng.uniform(0.18, 0.30)
        tufo(P, p - d * t * 0.35, d, t, rng, mat=1, normal=n, face=n + Vector((rng.gauss(0, 0.4), rng.gauss(0, 0.4), 0)), cai=0.35, curva=0.05)
    obs = [M.objeto("Wood", [material("CartWood", "tabua")], 38), F.objeto("Iron", [material("CartIron", "ferro", meia=True)], 35),
           P.objeto("Straw", [material("Hay", "feno", meia=True), material("LooseStraw", "palha_fios", corte=0.35)], 180)]
    assar_ao(obs, dist=0.30, raios=24, minimo=0.35)
    exportar(obs, "cart")


main()
