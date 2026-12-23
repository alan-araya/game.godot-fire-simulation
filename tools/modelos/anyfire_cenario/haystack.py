"""Meda de feno cônica de ~1,8 m com mastro no meio e palha solta em cartões."""

import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cenario_base import *  # noqa: E402,F403

rng = random.Random(6)
H, R = 1.80, 1.02


def perfil(t):
    """Raio em função da altura (0 a 1): base cheia, ombro arredondado, bico."""
    return R * (1 - t ** 1.9) ** 0.72 * (1 - 0.10 * sstep(0.16, 0.0, t)) + 0.045 * (1 - t)


def sup(th, t):
    r = perfil(t)
    d = Vector((math.cos(th), math.sin(th), 0))
    p = d * r + Vector((0, 0, H * t))
    k = 0.085 * fbm(p, 1.5, 3, 3) + 0.028 * ruido(p, 6.5, 8)
    return p + d * (k * sstep(0, 0.25, r))


def normal(th, t):
    e = 0.02
    a = sup(th + e, t) - sup(th - e, t)
    b = sup(th, min(1, t + e)) - sup(th, max(0, t - e))
    n = a.cross(b)
    d = Vector((math.cos(th), math.sin(th), 0.2))
    return (n if n.dot(d) > 0 else -n).normalized()


def main():
    limpar()
    M = Malha()

    def tom(i, j, p):
        k = 1.08 + 0.22 * ruido(p, 1.6, 5)
        b = sstep(0.35, 0.0, p.z) * 0.25
        return (k * (1 - b), k * (0.98 - b), k * (0.94 - b))
    nu = 44
    ts = [0, 0.03, 0.08, 0.14, 0.20, 0.27, 0.34, 0.41, 0.48, 0.55, 0.62, 0.69, 0.76, 0.82, 0.88, 0.93, 0.965, 0.99]
    comp = [0.0]
    for a, b in zip(ts, ts[1:]):
        comp.append(comp[-1] + math.hypot(H * (b - a), perfil(b) - perfil(a)))
    corte = 10
    for (j0, j1, rep) in ((0, corte, 8), (corte, len(ts) - 1, 4)):
        grade(M, nu, j1 - j0, lambda i, j: sup(2 * math.pi * i / nu, ts[j + j0]), lambda i, j: (rep * i / nu, comp[j + j0] / 0.8),
              cor=tom, fecha_u=True)
    topo = [sup(2 * math.pi * i / nu, ts[-1]) for i in range(nu)]
    M.add(topo, [tuple(range(nu))], [tuple((p.x / 0.8, p.y / 0.8) for p in topo)], (0.9, 0.88, 0.84))
    # palha solta: desce pela meda, com a ponta para fora
    for k in range(330):
        th, t = rng.uniform(0, 2 * math.pi), 0.02 + 0.95 * rng.random() ** 1.25
        n = normal(th, t)
        desce = (Vector((0, 0, -1)) - n * (-n.z)).normalized()
        lat = n.cross(desce)
        d = (desce * 0.85 + n * rng.uniform(0.10, 0.55) + lat * rng.gauss(0, 0.45)).normalized()
        tam = rng.uniform(0.24, 0.42)
        p = sup(th, t) - d * (tam * 0.30) - n * 0.01
        if p.z + d.z * tam < 0.02:
            p.z = max(p.z, 0.03)
            d.z = max(d.z, (0.05 - p.z) / tam)
        tufo(M, p, d, tam, rng, mat=1, tom=rng.uniform(0.85, 1.12), normal=n, face=n + lat * rng.gauss(0, 0.3), curva=rng.uniform(-0.25, 0.05), cai=0.05, piso=0.012)
    # bico e palha caída em volta
    for k in range(26):
        th = rng.uniform(0, 2 * math.pi)
        d = Vector((math.cos(th) * 0.45, math.sin(th) * 0.45, 1)).normalized()
        tufo(M, Vector((0.03 * math.cos(th), 0.03 * math.sin(th), H * 0.90)), d, rng.uniform(0.22, 0.34), rng, mat=1, normal=Vector((d.x, d.y, 0.5)), curva=0.3)
    for k in range(42):
        th = rng.uniform(0, 2 * math.pi)
        r = R * rng.uniform(0.95, 1.22)
        a = th + rng.gauss(0, 1.2)
        d = Vector((math.cos(a), math.sin(a), rng.uniform(0.04, 0.14)))
        tufo(M, Vector((r * math.cos(th), r * math.sin(th), 0.012 + 0.0004 * k)), d, rng.uniform(0.20, 0.34), rng, mat=1, normal=(0, 0, 1),
             face=Vector((0, 0, 1)) + Vector((rng.gauss(0, 0.15), rng.gauss(0, 0.15), 0)), curva=0.05, cai=0.0, tom=0.95, piso=0.006 + 0.0004 * k)
    P = Malha()
    n = 9
    pts = [Vector((0.012 * math.sin(i), 0.010 * math.cos(i * 1.4), mix(0, 2.12, i / n))) for i in range(n + 1)]
    tubo(P, pts, [0.040 - 0.012 * i / n for i in range(n + 1)], 10, "tabua", rng=rng, amassa=0.10, base=True, cor=(0.80, 0.78, 0.76))
    obs = [M.objeto("Hay", [material("Hay", "feno"), material("LooseStraw", "palha_fios", corte=0.35)], 180),
           P.objeto("Pole", [material("PoleWood", "tabua", meia=True)], 50)]
    assar_ao(obs, dist=0.45, raios=20, minimo=0.55)
    exportar(obs, "haystack")


main()
