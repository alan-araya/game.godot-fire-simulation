"""Carvalho de ~5,5 m: tronco e galhos (Trunk) e tufos de folhas em cartões com recorte por alfa (Leaves)."""

import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from arvore import *  # noqa: E402,F403
from cenario_base import *  # noqa: E402,F403

rng = random.Random(21)
C = Vector((0.05, 0.0, 3.55))


def atratores(n):
    # copa em lóbulos: um miolo e bolas menores em volta, como um carvalho aberto
    bolas = [(C, 1.15)]
    for k in range(7):
        a = 2 * math.pi * (k + rng.uniform(-0.25, 0.25)) / 7
        bolas.append((C + Vector((1.08 * math.cos(a), 1.08 * math.sin(a), rng.uniform(-0.55, 0.10))), rng.uniform(0.62, 0.80)))
    for k in range(4):
        a = 2 * math.pi * (k + 0.4) / 4
        bolas.append((C + Vector((0.65 * math.cos(a), 0.65 * math.sin(a), rng.uniform(0.60, 0.85))), rng.uniform(0.60, 0.74)))
    bolas.append((C + Vector((0, 0, 1.12)), 0.62))
    out = []
    while len(out) < n:
        c, r = bolas[rng.randrange(len(bolas))]
        d = Vector([rng.gauss(0, 1) for _ in range(3)]).normalized()
        out.append(c + d * r * rng.random() ** 0.45)
    return out


def folhas(M, nos, alvo):
    cand = [n for n in nos if n.r < 0.017 and n.p.z > 2.0]
    rng.shuffle(cand)
    # espalha: descarta quem está perto demais de outro já escolhido
    esc = []
    for n in cand:
        if all((n.p - e.p).length_squared > 0.105 ** 2 for e in esc):
            esc.append(n)
        if len(esc) >= alvo:
            break
    for n in esc:
        fora = (n.p - C)
        prof = min(1.0, Vector((fora.x / 1.9, fora.y / 1.9, fora.z / 1.75)).length)
        fora_n = fora.normalized()
        galho = (n.p - n.pai.p).normalized()
        # o ramo corre mais rente à copa do que para fora: de fora se vê a face do cartão, não o fio
        ac = Vector([rng.gauss(0, 1) for _ in range(3)])
        tang = (ac - fora_n * ac.dot(fora_n)).normalized()
        d = (fora_n * 0.38 + galho * 0.30 + tang * 0.75 + Vector((0, 0, 0.28))).normalized()
        tam = rng.uniform(0.44, 0.62) * mix(1.0, 0.85, prof)
        base = n.p - d * tam * 0.18
        l0, u0 = referencial(d)
        # lado × d = normal do cartão: o primeiro olha para fora da copa, o segundo cruza
        alvo_l = d.cross(fora_n)
        a = math.atan2(alvo_l.dot(u0), alvo_l.dot(l0)) + rng.gauss(0, 0.35)
        for k in range(2):
            ang = a + k * math.radians(rng.uniform(65, 100))
            lado = l0 * math.cos(ang) + u0 * math.sin(ang)
            nn = lado.cross(d).normalized()
            q = rng.randrange(4)
            ox, oy = (q % 2) * 0.5, (q // 2) * 0.5
            vs, uv, nor = [], [], []
            curva = rng.uniform(0.05, 0.22)
            for j in range(3):
                f = j / 2
                c = base + d * (tam * f) + nn * (curva * tam * f * f) + Vector((0, 0, -0.10 * tam * f * f))
                for i in (-1, 1):
                    p = c + lado * (i * tam * 0.5) - nn * (0.06 * tam)
                    vs.append(p)
                    uv.append((ox + 0.25 + i * 0.247, 1 - (oy + 0.498) + f * 0.494))
                    e = p - C
                    nor.append(Vector((e.x / 1.9, e.y / 1.9, e.z / 1.6 + 0.15)).normalized() * 0.85 + d * 0.15)
            fs = [(0, 1, 3, 2), (2, 3, 5, 4)]
            t = mix(0.55, 1.08, sstep(0.35, 1.0, prof)) * mix(0.80, 1.06, sstep(-1.3, 1.3, fora.z)) * rng.uniform(0.88, 1.12)
            am = rng.uniform(-0.05, 0.12)
            cor = (t * (1 + am), t, t * (1 - am * 1.5))
            # as duas faces são malha de verdade, com a mesma normal (para fora da copa): num material de dupla face o
            # Godot viraria a normal do verso e metade dos cartões ficaria escura
            g = (vs[1] - vs[0]).cross(vs[2] - vs[0]).normalized() * 0.001
            for sinal in (1, -1):
                ff = fs if sinal > 0 else [f[::-1] for f in fs]
                M.add([v + g * sinal for v in vs], ff, [tuple(uv[i] for i in f) for f in ff], cor, 0, normais=nor)


def main():
    limpar()
    alt = Altura("casca")
    tronco = [Vector((0.10 * math.sin(z * 1.4) * 0.6, 0.05 * math.sin(z * 2.1 + 1), z)) for z in [i * 0.115 for i in range(16)]]
    tronco = [p + Vector((0, 0, -0.04)) for p in tronco]
    nos = crescer(tronco, atratores(1500), passo=0.115, alcance=1.15, mata=0.20, torto=0.20, cima=0.05, rng=rng)
    engrossar(nos, 0.0052, 0.17)
    suavizar(nos)
    print("nós", len(nos))
    fase = rng.uniform(0, 6)

    def forma(z, th):
        pe = math.exp(-max(z + 0.04, 0) / 0.20)
        raiz = 0.5 + 0.5 * math.cos(5 * th + fase + 0.7 * math.sin(2 * th))
        return 1 + pe * (0.35 + 0.95 * raiz ** 2) + 0.05 * math.sin(3 * th + z * 1.3) * (1 - pe)

    def tom(p):
        k = 0.92 + 0.14 * ruido(p, 2.0, 3)
        k *= mix(0.72, 1.0, sstep(0.0, 0.5, p.z))
        d = min(1.0, (p - C).length / 1.8)
        copa = sstep(1.8, 2.6, p.z)
        k *= mix(1.0, mix(0.55, 0.95, d), copa)
        verde = 0.10 * sstep(0.1, 0.5, ruido(p, 1.7, 7)) * sstep(1.6, 0.2, p.z)
        return (k * (1 - verde), k, k * (0.95 - verde))
    T = Malha()
    lados = lambda r: 16 if r > 0.10 else 10 if r > 0.06 else 7 if r > 0.03 else 5 if r > 0.014 else 4 if r > 0.009 else 3
    malha_galhos(T, nos, "casca", alt, 0.013, lados, rng, forma=forma, tom=tom, minimo=0.0055)
    L = Malha()
    folhas(L, nos, 1500)
    print("cartões", len(L.f) // 4)
    obs = [T.objeto("Trunk", [material("Bark", "casca")], 75), L.objeto("Leaves", [material("Leaves", "folhas", corte=0.42, normal=0.6)], 180)]
    assar_ao(obs, dist=0.35, raios=16, minimo=0.45, fora=("Leaves",))
    exportar(obs, "oak_tree")


main()
