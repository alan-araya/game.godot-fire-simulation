"""Tufo de capim seco para espalhar com MultiMesh: 7 cartões, 56 triângulos, dois lados com a mesma normal (quase para cima)."""

import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cenario_base import *  # noqa: E402,F403

rng = random.Random(2)


def main():
    limpar()
    M = Malha()
    for k in range(7):
        a = 2 * math.pi * k / 7 + rng.uniform(-0.25, 0.25)
        d = Vector((math.cos(a), math.sin(a), 0))
        lado = Vector((-d.y, d.x, 0))
        c = d * rng.uniform(0.01, 0.075)
        larg, alt = rng.uniform(0.24, 0.32), rng.uniform(0.21, 0.33)
        incl = rng.uniform(0.10, 0.42)
        q = rng.randrange(2)
        esp = -1 if rng.random() < 0.5 else 1
        vs, uv, nor, cor = [], [], [], []
        for j in range(3):
            f = j / 2
            p = c + Vector((0, 0, alt * f * (1 - 0.12 * f))) + d * (alt * incl * (0.5 * f + 0.8 * f * f))
            for i in (-1, 1):
                vs.append(p + lado * (i * larg / 2))
                uv.append((q * 0.5 + 0.25 + i * 0.247 * esp, 0.004 + f * 0.99))
                nor.append(Vector((0, 0, 1)) + d * 0.35 + lado * (0.15 * i))
                t = mix(0.62, 1.06, f) * (0.92 + 0.02 * k)
                cor.append((t, t, t * 0.96))
        fs = [(0, 1, 3, 2), (2, 3, 5, 4)]
        g = (vs[1] - vs[0]).cross(vs[2] - vs[0]).normalized() * 0.0006
        for s in (1, -1):
            ff = fs if s > 0 else [f[::-1] for f in fs]
            M.add([v + g * s for v in vs], ff, [tuple(uv[i] for i in f) for f in ff], cor, 0, normais=nor)
    ob = M.objeto("GrassTuft", [material("Grass", "capim", corte=0.35)], 180)
    exportar([ob], "grass", "grass_tuft")


main()
