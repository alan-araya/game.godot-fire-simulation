"""Três velas (0,20 / 0,13 / 0,07 m) com escorridos de cera, pavio e pires de metal, separadas por
0,12 m. Cada objeto tem a origem no centro da base do próprio pires."""

import math
import random

from mathutils import Vector

import materiais as mt
import oficina as of

VELAS = [("CandleTall", 0.20, 0.0265, -0.12, 3), ("CandleMid", 0.13, 0.0285, 0.0, 8), ("CandleShort", 0.07, 0.0300, 0.12, 21)]
ESP = 0.0065          # altura do fundo do pires onde a cera assenta


def vela(nome, alt, raio, x, semente):
    rnd = random.Random(semente)
    m = of.Malha(nome)
    O = Vector((x, 0, 0))
    topo = alt - 0.0095                    # a borda da cera; o pavio sobe 1 cm acima da poça
    poca = topo - 0.0055
    esc = []
    for i in range(9):
        esc.append((of.DUAS_PI * (i + rnd.uniform(-0.38, 0.38)) / 9, rnd.uniform(0.10, 0.15),
                    topo - (topo - ESP) * rnd.choice((0.18, 0.30, 0.42, 0.60, 0.80, 1.0)) * rnd.uniform(0.85, 1.0), rnd.uniform(0.0026, 0.0046)))

    def cera(r, z, a, j):
        if r < 0.6 * raio:
            return r, z
        d = 0.0
        for ang, larg, zf, amp in esc:
            da = (a - ang + math.pi) % of.DUAS_PI - math.pi
            lz = larg * (1.0 + 0.35 * math.sin(z * 90 + ang * 3))
            perto = math.exp(-(da / lz) ** 2)
            v = of.sstep(zf - 0.0035, zf + 0.0015, z)
            gota = math.exp(-((z - zf - 0.004) / 0.0075) ** 2)
            d += amp * perto * (0.75 * v + 0.55 * gota)
        p = (math.cos(a) * 1.3, math.sin(a) * 1.3, z * 22)
        borda = of.sstep(topo - 0.02, topo, z)
        ondula = 0.0040 * borda * of.ruido((math.cos(a) * 1.1, math.sin(a) * 1.1, semente), 1.0, 2)
        return r + d + 0.0007 * of.ruido(p, 1.0, semente), z + ondula

    n = 52
    nz = max(9, int((topo - ESP) / 0.0076))
    perfil = [(0.0, ESP), (raio * 0.9, ESP)]
    perfil += [(raio * (1.02 - 0.03 * i / nz), ESP + 0.001 + (topo - 0.0025 - ESP - 0.001) * i / nz) for i in range(nz + 1)]
    perfil += [(raio * 0.955, topo - 0.0004), (raio * 0.90, topo + 0.0002), (raio * 0.83, topo - 0.0016), (raio * 0.70, poca + 0.0012), (raio * 0.45, poca), (raio * 0.15, poca + 0.0004), (0.0, poca + 0.0014)]
    m.add(of.torno(perfil, n, tampas=(False, False), fn=cera), "Wax", of.mover(O), costurado=True, den=1.0)
    # cera derramada no pires
    gotas = [(e[0], 0.0085 if e[2] < ESP + 0.02 else 0.0) for e in esc]

    def derrame(r, z, a, j):
        k = 1.0 + 0.10 * math.sin(3 * a + semente) + 0.06 * math.sin(5 * a)
        for ang, ex in gotas:
            da = (a - ang + math.pi) % of.DUAS_PI - math.pi
            k += ex / raio * math.exp(-(da / 0.35) ** 2)
        return r * (k if r > raio * 0.8 else 1.0), z
    m.add(of.torno([(0.0, ESP + 0.0030), (raio * 0.95, ESP + 0.0046), (raio * 1.14, ESP + 0.0030), (raio * 1.24, ESP + 0.0014), (raio * 1.27, ESP - 0.0004)], 32,
                   tampas=(False, False), fn=derrame), "Wax", of.mover(O), costurado=True)
    # pavio: torto, com a ponta mais grossa e curvada
    ponta = Vector((rnd.choice((-1, 1)) * 0.0022, 0.0012, alt))
    pts = [Vector((0, 0, poca - 0.002)), Vector((0.0002, 0, poca + 0.004)), Vector((ponta.x * 0.35, ponta.y * 0.4, poca + 0.0095)), ponta]
    m.add(of.tubo(of.catmull(pts, 2), of.circulo(0.00095, 6), escala=lambda f: 1.0 + 0.35 * of.sstep(0.6, 0.95, f)), "Wick", of.mover(O), costurado=True, den=0.8)
    # pires com aba virada, pé e (na alta e na média) argola de dedo
    R = raio + 0.024
    prato = [(0, 0.0030), (raio * 0.55, 0.0030), (raio * 0.62, 0.0), (raio * 1.02, 0.0), (raio * 1.08, 0.0032), (R - 0.006, 0.0046), (R, 0.0100), (R + 0.0022, 0.0122), (R + 0.0016, 0.0136),
             (R - 0.0006, 0.0128), (R - 0.0075, 0.0072), (raio * 1.05, ESP - 0.0003), (raio * 0.5, ESP - 0.0003)]

    def batida(r, z, a, j):
        return r + 0.0006 * math.sin(4 * a + semente) * of.sstep(raio, R, r), z + 0.0009 * of.ruido((math.cos(a) * 1.5, math.sin(a) * 1.5, semente), 1.0, 1) * of.sstep(raio * 1.1, R, r)
    m.add(of.torno(prato, 34, tampas=(False, False), fn=batida), "Brass", of.mover(O), costurado=True, den=0.9)
    # aro de encaixe em volta do pé da vela
    if nome != "CandleShort":
        a = math.radians(-35 if nome == "CandleTall" else -110)
        d, t = Vector((math.cos(a), math.sin(a), 0)), Vector((-math.sin(a), math.cos(a), 0))
        cen = d * (R + 0.0125) + Vector((0, 0, 0.0150))
        pts = [cen + d * (0.0125 * math.cos(u)) + Vector((0, 0, 0.0125 * math.sin(u))) for u in [math.radians(200 + 320 * i / 16) for i in range(17)]]
        m.add(of.tubo(pts, of.retangulo(0.0075, 0.0022, 0.0006), cima=t, torcao=lambda f: math.pi / 2), "Brass", of.mover(O), costurado=True)
    return m, O, O + ponta


def construir():
    pecas, origens, anc = [], {}, {}
    for nome, alt, raio, x, semente in VELAS:
        m, o, p = vela(nome, alt, raio, x, semente)
        pecas.append(m)
        origens[nome] = o
        anc["pavio_" + nome] = of.godot(p)
        anc["pavio_local_" + nome] = of.godot(p - o)
    return {
        "pecas": pecas, "origens": origens, "ancoras": anc, "ao": 0.03, "angulo": 55.0,
        "mats": {"Wax": mt.cera(), "Wick": mt.pavio(), "Brass": mt.latao()},
        "camera": {"azim": -75, "elev": 20, "dist": 3.4, "perto": {"alvo": (-0.06, 0, 0.13), "dist": 0.42, "elev": 28}},
    }
