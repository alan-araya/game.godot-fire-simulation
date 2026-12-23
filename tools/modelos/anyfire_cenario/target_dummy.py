"""Boneco de treino: cruz de madeira, tronco de juta recheado de palha e alvo no peito (frente = -Y no Blender = +Z no Godot)."""

import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cenario_base import *  # noqa: E402,F403

rng = random.Random(14)


def B(M, p0, p1, w, h, **k):
    k.setdefault("tom", rng.uniform(0.70, 0.92))
    viga(M, p0, p1, w, h, "tabua", rng=rng, cham=0.010, torto=0.003, passo=0.25, quina=0.12, **k)


def saco(M, aneis, n, cor, eixo="z", amassa=0.055, volta=5, sem=0.0):
    """Saco de juta: anéis (posição, centro 2D, rx, ry, prega) ao longo de um eixo, com calombos e pregas junto às amarras."""
    comp = [0.0]
    for a, b in zip(aneis, aneis[1:]):
        comp.append(comp[-1] + math.hypot(b[0] - a[0], b[2] - a[2]))

    def pos(i, j):
        z, c, rx, ry, prega = aneis[j]
        th = 2 * math.pi * i / n
        ct, st = math.cos(th), math.sin(th)
        k = (abs(ct) ** 2.6 + abs(st) ** 2.6) ** (-1 / 2.6)
        k *= 1 + prega * math.cos(th * 9 + 2 * math.sin(th * 2))
        x, y = c[0] + rx * k * ct, c[1] + ry * k * st
        p = Vector((x, y, z)) if eixo == "z" else Vector((z, x, y))
        r = Vector((ct, st, 0)) if eixo == "z" else Vector((0, ct, st))
        return p + r * (amassa * min(rx, ry) * 2 * (ruido(p, 5.5, 3 + sem) + 0.5 * ruido(p, 12, 5 + sem)))
    crescente = aneis[-1][0] > aneis[0][0]
    grade(M, n, len(aneis) - 1, pos, lambda i, j: (volta * i / n, comp[j] / 0.25), cor=lambda i, j, p: cor(p), fecha_u=True, inverter=not crescente)


def corda(M, c, rx, ry, r, eixo="z", voltas=2):
    for v in range(voltas):
        pts = []
        for i in range(19):
            a = 2 * math.pi * i / 18
            d = (rx * math.cos(a), ry * math.sin(a))
            o = (v - (voltas - 1) / 2) * r * 1.8 + 0.003 * math.sin(a * 2 + v)
            pts.append(Vector(c) + (Vector((d[0], d[1], o)) if eixo == "z" else Vector((o, d[0], d[1]))))
        tubo(M, pts, [r] * 19, 6, "juta", rng=rng, cor=(0.62, 0.52, 0.40), base=True, escala=0.06)


def main():
    limpar()
    P, S = Malha(), Malha()
    # cruz de base, mastro, braços
    B(P, (-0.42, 0, 0.040), (0.42, 0, 0.040), 0.095, 0.080)
    B(P, (0, -0.40, 0.042), (0, 0.40, 0.042), 0.095, 0.084)
    B(P, (0, 0, 0.05), (0, 0, 1.70), 0.085, 0.085, cima=(0, 1, 0))
    for a in range(4):
        d = Vector((math.cos(a * math.pi / 2), math.sin(a * math.pi / 2), 0))
        B(P, d * 0.33 + Vector((0, 0, 0.09)), d * 0.03 + Vector((0, 0, 0.42)), 0.052, 0.045, tom=0.78)
    B(P, (-0.66, 0, 1.30), (0.66, 0, 1.30), 0.070, 0.070)

    def cor(p):
        k = 0.95 + 0.16 * ruido(p, 3.0, 4)
        s = 0.35 * sstep(0.15, 0.6, ruido(p, 2.2, 12)) + 0.22 * sstep(0.95, 0.70, p.z)
        return (k * (1 - s), k * (1 - s * 1.05), k * (1 - s * 1.1))
    tr = [(0.70, 0.02, 0.02, 0.0), (0.665, 0.10, 0.075, 0.05), (0.64, 0.150, 0.110, 0.10), (0.66, 0.165, 0.122, 0.09), (0.70, 0.140, 0.105, 0.07), (0.735, 0.150, 0.115, 0.05), (0.79, 0.195, 0.150, 0.02),
          (0.86, 0.218, 0.168, 0.0), (0.94, 0.216, 0.168, 0.0), (1.02, 0.212, 0.164, 0.0), (1.10, 0.222, 0.166, 0.0), (1.18, 0.240, 0.168, 0.0),
          (1.26, 0.246, 0.162, 0.0), (1.33, 0.232, 0.148, 0.01), (1.38, 0.190, 0.126, 0.03), (1.42, 0.130, 0.100, 0.06), (1.45, 0.082, 0.078, 0.08),
          (1.468, 0.074, 0.072, 0.09)]
    saco(S, [(z, (0, 0), rx, ry, pr) for z, rx, ry, pr in tr], 30, cor)
    cb = [(1.462, 0.076, 0.074, 0.09), (1.482, 0.086, 0.084, 0.06), (1.515, 0.114, 0.112, 0.02), (1.555, 0.130, 0.128, 0.0), (1.60, 0.134, 0.132, 0.0),
          (1.645, 0.128, 0.127, 0.0), (1.69, 0.110, 0.108, 0.0), (1.725, 0.080, 0.078, 0.02), (1.745, 0.042, 0.042, 0.03), (1.752, 0.004, 0.004, 0)]
    saco(S, [(z, (0, -0.005), rx, ry, pr) for z, rx, ry, pr in cb], 22, cor, volta=3, sem=4)
    corda(S, (0, 0, 0.712), 0.148, 0.112, 0.009)
    corda(S, (0, 0, 1.460), 0.083, 0.081, 0.008, voltas=3)
    # mangas
    for s in (-1, 1):
        mg = [(0.16, 0.085, 0.09, 0.0), (0.22, 0.088, 0.088, 0.0), (0.29, 0.082, 0.080, 0.0), (0.36, 0.076, 0.074, 0.0), (0.42, 0.070, 0.068, 0.02),
              (0.462, 0.055, 0.054, 0.08), (0.480, 0.052, 0.052, 0.09), (0.510, 0.068, 0.066, 0.10), (0.530, 0.074, 0.072, 0.11), (0.505, 0.040, 0.040, 0.05), (0.500, 0.004, 0.004, 0.0)]
        saco(S, [(s * x, (0, 1.29), ry, rz, pr) for x, ry, rz, pr in mg], 16, cor, eixo="x", volta=2, sem=7 + s)
        corda(S, (s * 0.472, 0, 1.29), 0.060, 0.058, 0.007, eixo="x")
        for k in range(16):
            a = rng.uniform(0, 2 * math.pi)
            d = Vector((s * 1.0, 0.42 * math.cos(a), 0.42 * math.sin(a) - 0.12)).normalized()
            tufo(S, Vector((s * 0.485, 0.040 * math.cos(a), 1.29 + 0.040 * math.sin(a))), d, rng.uniform(0.15, 0.24), rng, mat=1,
                 normal=Vector((s * 0.2, math.cos(a), math.sin(a) + 0.3)), face=Vector((0, math.cos(a), math.sin(a))), larg=0.12, cai=0.25)
    # barra do tronco, gola e rasgos
    for k in range(30):
        a = 2 * math.pi * k / 30 + rng.uniform(-0.1, 0.1)
        d = Vector((0.45 * math.cos(a), 0.45 * math.sin(a), -1)).normalized()
        tufo(S, Vector((0.105 * math.cos(a), 0.075 * math.sin(a), 0.70)), d, rng.uniform(0.17, 0.27), rng, mat=1,
             normal=Vector((math.cos(a), math.sin(a), 0.2)), face=Vector((math.cos(a), math.sin(a), 0)), larg=0.16, cai=0.0)
    for k in range(12):
        a = 2 * math.pi * k / 12
        d = Vector((math.cos(a), math.sin(a), rng.uniform(-0.5, 0.3))).normalized()
        tufo(S, Vector((0.055 * math.cos(a), 0.055 * math.sin(a), 1.452)), d, rng.uniform(0.09, 0.14), rng, mat=1,
             normal=Vector((math.cos(a), math.sin(a), 0.4)), face=Vector((0, 0, 1)), larg=0.10, cai=0.3)
    for (x, y, z, n) in ((0.17, -0.12, 0.90, (0.6, -0.8, 0)), (-0.19, -0.07, 1.02, (-0.9, -0.4, 0)), (0.05, 0.165, 1.12, (0.2, 1, 0)),
                         (-0.12, -0.13, 0.84, (-0.5, -0.8, 0)), (0.10, -0.075, 1.66, (0.7, -0.7, 0.2))):
        nn = Vector(n).normalized()
        for k in range(3):
            d = (nn + Vector((rng.gauss(0, 0.5), rng.gauss(0, 0.5), rng.gauss(-0.3, 0.4)))).normalized()
            tufo(S, Vector((x, y, z)) - nn * 0.03, d, rng.uniform(0.09, 0.15), rng, mat=1, normal=nn + Vector((0, 0, 0.3)), larg=0.07, cai=0.3)
    # alvo: disco de tábuas inclinado no peito
    n = 30
    R0, c, e = 0.165, Vector((0, -0.205, 1.12)), 0.026
    incl = Matrix.Rotation(math.radians(-4), 3, "X")
    borda = [1 + 0.012 * noise.noise(Vector((math.cos(2 * math.pi * i / n) * 3, math.sin(2 * math.pi * i / n) * 3, 0))) for i in range(n)]

    def disco(r, y):
        return [c + incl @ Vector((R0 * r * borda[i] * math.cos(2 * math.pi * i / n), y, R0 * r * borda[i] * math.sin(2 * math.pi * i / n))) for i in range(n)]

    def uvd(r):
        return [(0.5 + 0.495 * r * math.cos(2 * math.pi * i / n), 0.5 + 0.495 * r * math.sin(2 * math.pi * i / n)) for i in range(n)]
    fr, ch, tr2 = disco(0.97, -e / 2), disco(1.0, -e / 2 + 0.005), disco(1.0, e / 2)
    P.add(fr, [tuple(range(n))], [tuple(uvd(0.97))], (1, 1, 1), 1)
    for a, b, ra, rb, t in ((fr, ch, 0.97, 1.0, 0.9), (ch, tr2, 0.995, 0.93, 0.7)):
        ua, ub = uvd(ra), uvd(rb)
        P.add(a + b, [(i, n + i, n + (i + 1) % n, (i + 1) % n) for i in range(n)], [(ua[i], ub[i], ub[(i + 1) % n], ua[(i + 1) % n]) for i in range(n)], (t, t, t), 1)
    P.add(tr2, [tuple(range(n))[::-1]], [tuple(uvd(0.97))[::-1]], (0.45, 0.40, 0.35), 1)
    # duas cordas seguram o alvo
    for z, rx, ry in ((1.19, 0.247, 0.180), (1.045, 0.221, 0.176)):
        pts = []
        for i in range(17):
            a = 2 * math.pi * i / 16
            frente = max(0.0, -math.sin(a)) ** 3
            pts.append(Vector((rx * math.cos(a) * (1 - 0.35 * frente), ry * math.sin(a) - 0.010 * frente, z)))
        tubo(S, pts, [0.0075] * 17, 6, "juta", rng=rng, cor=(0.60, 0.50, 0.38), base=True, escala=0.06)
    obs = [P.objeto("Post", [material("PostWood", "tabua", meia=True), material("Target", "alvo")], 40),
           S.objeto("Straw", [material("Burlap", "juta", meia=True), material("LooseStraw", "palha_fios", corte=0.35)], 180)]
    assar_ao(obs, dist=0.30, raios=24, minimo=0.38)
    exportar(obs, "target_dummy")


main()
