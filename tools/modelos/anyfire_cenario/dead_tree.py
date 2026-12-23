"""Árvore morta e sem folhas, ~4,5 m: madeira prateada, tronco torcido, galhos quebrados."""

import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from arvore import *  # noqa: E402,F403
from cenario_base import *  # noqa: E402,F403

rng = random.Random(8)


def main():
    limpar()
    alt = Altura("madeira_seca")
    z = 0.0
    p = Vector((0, 0, -0.04))
    tronco = []
    for i in range(16):
        tronco.append(p.copy())
        p = p + Vector((0.035 * math.sin(i * 0.55) + 0.016, 0.030 * math.cos(i * 0.42 + 1.0), 0.115))
    C = tronco[-1] + Vector((0.0, 0, 1.12))
    at = []
    lob = [((-1.30, 0.2, 0.05), 0.70), ((1.20, -0.35, 0.25), 0.75), ((0.25, 0.95, 0.35), 0.60), ((-0.35, -0.85, 0.55), 0.60),
           ((0.35, 0.15, 1.15), 0.55), ((-0.55, 0.35, 0.95), 0.55), ((1.25, 0.45, 0.95), 0.45), ((-1.35, -0.4, 0.75), 0.42)]
    while len(at) < 1100:
        c, r = lob[rng.randrange(len(lob))]
        d = Vector([rng.gauss(0, 1) for _ in range(3)]).normalized()
        at.append(C + Vector(c) + d * r * rng.random() ** 0.4)
    nos = crescer(tronco, at, passo=0.085, alcance=1.4, mata=0.125, torto=0.34, cima=0.04, rng=rng)
    engrossar(nos, 0.0060, 0.175, exp=2.2)
    nos = quebrar(nos, 0.22, rng)
    suavizar(nos, 1)
    print("nós", len(nos))

    def forma(z, th):
        pe = math.exp(-max(z + 0.04, 0) / 0.24)
        g = th + z * 0.9
        raiz = 0.5 + 0.5 * math.cos(6 * th + 0.9 * math.sin(2 * th + 1))
        return 1 + pe * (0.25 + 1.05 * raiz ** 2) + (0.10 * math.cos(4 * g) + 0.06 * math.cos(7 * g + 1)) * (1 - 0.6 * pe)

    def tom(p):
        k = 0.98 + 0.18 * ruido(p, 1.8, 3) + 0.08 * ruido(p, 6, 4)
        k *= mix(0.62, 1.0, sstep(0.0, 0.6, p.z))
        q = 0.10 * sstep(0.0, 0.5, ruido(p, 1.3, 9))
        return (k, k * (1 - 0.3 * q), k * (1 - q))
    T = Malha()
    lados = lambda r: 20 if r > 0.12 else 12 if r > 0.07 else 9 if r > 0.035 else 6 if r > 0.018 else 5 if r > 0.010 else 4
    malha_galhos(T, nos, "madeira_seca", alt, 0.014, lados, rng, forma=forma, tom=tom, minimo=0.004)
    obs = [T.objeto("Trunk", [material("DeadWood", "madeira_seca")], 70)]
    assar_ao(obs, dist=0.4, raios=24, minimo=0.40)
    exportar(obs, "dead_tree")


main()
