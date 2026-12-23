"""Caixotes de madeira: 0,8 m (crates.glb) e 0,5 m (crate_small.glb). Tábuas com frestas, molduras, travessas e pregos."""

import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cenario_base import *  # noqa: E402,F403


def caixote(S, rng, nt=5):
    M = Malha()
    k = S / 0.8
    e = 0.022 * (0.5 + 0.5 * k)      # espessura das tábuas
    w = 0.085 * (0.35 + 0.65 * k)    # largura da moldura
    f = 0.006
    a = S / 2

    def tab(p0, p1, larg, esp, cima, tom=1.0, **kw):
        kw.setdefault("cham", 0.004)
        viga(M, p0, p1, larg, esp, "tabua", cima=cima, passo=0.30, torto=0.0022, tom=tom * rng.uniform(0.80, 1.18), rng=rng, quina=0.10, **kw)

    def prego(c, n):
        c = Vector(c)
        t = rng.uniform(0.16, 0.24)
        tubo(M, [c - n * 0.001, c + n * 0.0032], [0.0070, 0.0048], 6, "tabua", cor=(t, t * 0.92, t * 0.86), rng=rng)

    # laterais: 4 faces, tábuas deitadas por dentro e moldura por fora
    alt = S - 2 * e
    for lado in range(4):
        R = Matrix.Rotation(lado * math.pi / 2, 3, "Z")
        n, u = R @ Vector((0, -1, 0)), R @ Vector((1, 0, 0))
        larg = a if lado % 2 == 0 else a - e          # as faces ±Y cobrem os cantos
        h = alt / nt
        for i in range(nt):
            z = e + h * (i + 0.5)
            c = n * (a - e * 1.5) + Vector((0, 0, z))
            fo = rng.uniform(-0.0025, 0.0025)
            tab(c - u * (larg - e * 0.5), c + u * (larg - e * 0.5) + Vector((0, 0, fo)), h - f - rng.uniform(0, 0.004) * k, e, n)
        cm = n * (a - e * 0.5)
        for s in (-1, 1):
            tab(cm + u * (s * (larg - w / 2)), cm + u * (s * (larg - w / 2)) + Vector((0, 0, S)), w, e, n, 1.05)
            for i in range(nt):
                for dx in (-0.22, 0.22):
                    if rng.random() < 0.93:
                        prego(cm + n * (e / 2) + u * (s * (larg - w / 2) + dx * w) + Vector((0, 0, e + h * (i + 0.5) + dx * h * 0.5)), n)
        x = larg - w
        for z in (w / 2 + 0.001, S - w / 2 - 0.001):
            tab(cm - u * x + Vector((0, 0, z)), cm + u * x + Vector((0, 0, z)), w, e, n, 1.02)
        # travessa em diagonal, cortada rente à moldura
        s = 1 if lado % 2 == 0 else -1
        d0, d1 = Vector((0, 0, w * 1.30)), Vector((0, 0, S - w * 1.30))
        tab(cm - u * (s * (x - w * 0.42)) + d0 - n * 0.0015, cm + u * (s * (x - w * 0.42)) + d1 - n * 0.0015, w * 0.98, e, n, 0.98)
    # fundo e tampa
    for z, tz in ((e * 1.5, e * 0.5), (S - e * 1.5, S - e * 0.5)):
        w2 = (S - 2 * e) / nt
        for i in range(nt):
            y = -a + e + w2 * (i + 0.5)
            tab(Vector((-a + e * 1.2, y, z)), Vector((a - e * 1.2, y, z)), w2 - f, e, (0, 0, 1))
        for s in (-1, 1):
            tab(Vector((s * a * 0.55, -a + e * 1.1, tz)), Vector((s * a * 0.55, a - e * 1.1, tz)), w, e, (0, 0, 1), 1.04)
            if z > S / 2:
                for i in range(nt):
                    for dx in (-0.22, 0.22):
                        prego(Vector((s * a * 0.55 + dx * w, -a + e + w2 * (i + 0.5) + dx * w2 * 0.4, S)), Vector((0, 0, 1)))
    # cantoneiras por dentro (aparecem pelas frestas)
    for sx in (-1, 1):
        for sy in (-1, 1):
            q = 0.035 * k
            c = Vector((sx * (a - 2 * e - q / 2), sy * (a - 2 * e - q / 2), 0))
            tab(c + Vector((0, 0, 2 * e)), c + Vector((0, 0, S - 2 * e)), q, q, (0, 1, 0), 0.7)
    return M


def main():
    for nome, S, sem, meia in (("crates", 0.8, 3, False), ("crate_small", 0.5, 12, True)):
        limpar()
        M = caixote(S, random.Random(sem), 5 if S > 0.6 else 4)
        ob = M.objeto("Crate", [material("CrateWood", "tabua", meia=meia)], 35)
        assar_ao([ob], dist=0.30, raios=28, minimo=0.30)
        exportar([ob], "crates", nome)


main()
