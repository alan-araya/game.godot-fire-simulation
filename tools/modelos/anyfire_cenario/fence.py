"""Cerca rústica de paus rachados: módulo de 2 m ao longo de X. As travessas acabam em x = ±1: módulos em fila emendam."""

import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cenario_base import *  # noqa: E402,F403

rng = random.Random(5)


def pau(M, pts, w, h, tom, n=9):
    """Travessa rachada: secção torta que afina nas pontas e verga."""
    s = rng.uniform(0, 90)
    sec = []
    for k in range(7):
        a = 2 * math.pi * k / 7 + rng.uniform(-0.2, 0.2)
        r = (1.0, 0.74, 0.92, 0.80, 1.0, 0.70, 0.86)[k]
        sec.append((r * math.cos(a), r * math.sin(a)))
    p0, pm, p1 = (Vector(p) for p in pts)
    esc = ESCALA["madeira_seca"]
    per = [0.0]
    for a, b in zip(sec, sec[1:] + sec[:1]):
        per.append(per[-1] + math.hypot((a[0] - b[0]) * w / 2, (a[1] - b[1]) * h / 2))
    vs = []
    a, b = referencial((p1 - p0).normalized())
    for j in range(n + 1):
        f = j / n
        c = p0 * (1 - f) ** 2 + pm * (2 * f * (1 - f)) + p1 * f * f
        k = 1 - 0.30 * (abs(2 * f - 1) ** 3)
        for i, (x, y) in enumerate(sec):
            q = Vector((x * 2 + s, y * 2, f * 5))
            e = 1 + 0.16 * noise.noise(q) + 0.10 * noise.noise(q * 3.1)
            vs.append(c + a * (x * w / 2 * k * e) + b * (y * h / 2 * k * e))
    L = (p1 - p0).length
    u0, v0 = rng.random(), rng.random()
    fs, uvs = [], []
    for j in range(n):
        for i in range(7):
            i2 = (i + 1) % 7
            fs.append((j * 7 + i, j * 7 + 7 + i, j * 7 + 7 + i2, j * 7 + i2))
            ua, ub, va, vb = u0 + per[i] / esc, u0 + per[i + 1] / esc, v0 + L * j / n / esc, v0 + L * (j + 1) / n / esc
            uvs.append(((ua, va), (ua, vb), (ub, vb), (ub, va)))
    M.add(vs, fs, uvs, tom)
    for ini in (True, False):
        an = vs[:7] if ini else vs[-7:]
        ix = tuple(range(7)) if ini else tuple(range(7))[::-1]
        M.add(an, [ix], [tuple((u0 + sec[i][0] * w / 2 / esc, v0 + sec[i][1] * h / 8 / esc) for i in ix)], tuple(c * 0.75 for c in tom))


def tom():
    k = rng.uniform(0.82, 1.08)
    return (k, k * 0.96, k * 0.90)


def main():
    limpar()
    M = Malha()
    for x, h in ((-0.80, 1.17), (0.80, 1.12)):
        pau(M, ((x, 0, -0.05), (x + rng.uniform(-0.03, 0.03), rng.uniform(-0.02, 0.02), h / 2), (x + rng.uniform(-0.02, 0.02), rng.uniform(-0.02, 0.02), h)),
            0.150, 0.135, tom(), 8)
    # travessas: alternam na frente e atrás dos mourões
    for z, y, dz in ((0.32, 0.085, 0.02), (0.64, -0.085, -0.025), (0.96, 0.080, 0.015)):
        pau(M, ((-1.0, y + rng.uniform(-0.012, 0.012), z), (0.0, y * 0.9 + rng.uniform(-0.02, 0.02), z - 0.03), (1.0, y + rng.uniform(-0.012, 0.012), z + dz)),
            0.100, 0.115, tom(), 12)
    # amarras de cipó
    for x in (-0.80, 0.80):
        for z, y in ((0.32, 0.03), (0.64, -0.03), (0.96, 0.03)):
            for k in range(2):
                pts = []
                for i in range(11):
                    a = 2 * math.pi * i / 10
                    pts.append(Vector((x + 0.090 * math.cos(a), y + 0.128 * math.sin(a), z + 0.05 * math.cos(a) * (1 if k else -1) + 0.012 * k - 0.01)))
                tubo(M, pts, [0.0085] * 11, 5, "madeira_seca", rng=rng, cor=(0.62, 0.50, 0.36), base=True)
    ob = M.objeto("Fence", [material("WeatheredWood", "madeira_seca")], 48)
    assar_ao([ob], dist=0.35, raios=28, minimo=0.38)
    exportar([ob], "fence")


main()
