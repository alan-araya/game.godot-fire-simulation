"""Fogueira de acampamento: roda de 11 pedras (0,55 m de raio), lenha rachada em cone, meio
carbonizada, três achas deitadas e cama de cinza com carvões. Origem no centro, no chão."""

import math
import random

from mathutils import Vector

import materiais as mt
import oficina as of


def acha(comp, r, abertura, semente, cone=0.12):
    """Acha rachada de um tronco: arco de casca (tag 2), duas faces de racha (tag 0) e topos (tag 1).
    Devolve a forma ao longo de +z, com z = 0 no pé, e as tags por face."""
    rnd = random.Random(semente)
    n_arco = 7
    sec = [(r * math.cos(-abertura / 2 + abertura * i / n_arco), r * math.sin(-abertura / 2 + abertura * i / n_arco)) for i in range(n_arco + 1)]
    fim, ini = sec[-1], sec[0]
    miolo = (r * rnd.uniform(0.0, 0.18), r * rnd.uniform(-0.12, 0.12))
    sec += [((fim[0] + miolo[0]) / 2, (fim[1] + miolo[1]) / 2), miolo, ((ini[0] + miolo[0]) / 2, (ini[1] + miolo[1]) / 2)]
    cx = sum(p[0] for p in sec) / len(sec)
    cy = sum(p[1] for p in sec) / len(sec)
    sec = [(x - cx, y - cy) for x, y in sec]
    m = 8
    pts = [(0.014 * of.ruido((0, 0, i), 0.35, semente), 0.014 * of.ruido((5, 0, i), 0.35, semente + 1), comp * i / m) for i in range(m + 1)]
    vs, fs, cost, lps = of.tubo(pts, sec, escala=lambda f: 1.0 - cone * f, cima=(0, 1, 0))
    n = len(sec)
    novos = []
    for i, (v, l) in enumerate(zip(vs, lps)):
        k = 1.0 + 0.16 * of.ruido((l.x / r, l.y / r, l.z * 9), 1.3, semente + 2)
        eixo = Vector(pts[i // n])
        p = eixo + (v - eixo) * k
        if i // n in (0, m):      # topo serrado torto / lascado
            p.z += 0.10 * r * of.ruido((l.x * 30, l.y * 30, 0), 1.0, semente + 5) + l.x * rnd.uniform(-0.05, 0.2)
        novos.append(p)
    tags = []
    for f in range(len(fs)):
        if len(fs[f]) > 4:
            tags.append(1.0)
        else:
            tags.append(2.0 if (f % n) < n_arco else 0.0)
    return (novos, fs, cost, lps), tags


def construir():
    rnd = random.Random(12)
    pedras = of.Malha("Stones")
    n = 11
    for i in range(n):
        a = of.DUAS_PI * (i + rnd.uniform(-0.12, 0.12)) / n
        r = rnd.uniform(0.112, 0.142)
        esc = (rnd.uniform(0.85, 1.0), rnd.uniform(1.0, 1.22), rnd.uniform(0.66, 0.92))
        forma = of.pedra(r, 30 + i, sub=4, planos=11, folga=(0.60, 0.88), rug=0.09, escala=esc, alvo=430)
        z = r * esc[2] * 0.36
        R = 0.525 + rnd.uniform(-0.02, 0.025)
        mtx = of.mover(R * math.cos(a), R * math.sin(a), z) @ of.rot("Z", math.degrees(a)) @ of.rot("Y", rnd.uniform(-14, 14)) @ of.rot("X", rnd.uniform(-12, 12))
        pedras.add(forma, "Stone", mtx, fn=lambda p, l: (p.x, p.y, p.z if p.z > 0.004 else 0.004 * math.exp((p.z - 0.004) / 0.03) - 0.004))

    lenha = of.Malha("Logs")
    k = 7
    for i in range(k):
        a = of.DUAS_PI * (i + rnd.uniform(-0.13, 0.13)) / k + 0.3
        d, t = Vector((math.cos(a), math.sin(a), 0)), Vector((-math.sin(a), math.cos(a), 0))
        pe = d * rnd.uniform(0.29, 0.33) - t * 0.035 + Vector((0, 0, 0.042))
        topo = -d * rnd.uniform(0.035, 0.075) + t * rnd.uniform(0.028, 0.045) + Vector((0, 0, rnd.uniform(0.41, 0.50)))
        forma, tags = acha((topo - pe).length, rnd.uniform(0.066, 0.084), math.radians(rnd.uniform(95, 165)), 50 + i, cone=0.30)
        lenha.add(forma, "Firewood", of.alinhar(pe, topo - pe, rnd.uniform(0, 6.28)), costurado=True, tag=tags)
    for i, (a, R, g) in enumerate(((0.95, 0.235, 0.45), (2.55, 0.225, -0.55), (4.1, 0.235, 0.35), (5.55, 0.24, -0.4))):
        d = Vector((math.cos(a), math.sin(a), 0))
        dirc = Vector((math.cos(a + g), math.sin(a + g), 0.05))
        comp = rnd.uniform(0.30, 0.36)
        pe = d * R + dirc * comp * 0.5 + Vector((0, 0, 0.045))
        forma, tags = acha(comp, rnd.uniform(0.055, 0.066), math.radians(rnd.uniform(110, 175)), 80 + i, cone=0.22)
        lenha.add(forma, "Firewood", of.alinhar(pe, -dirc, rnd.uniform(0, 6.28)), costurado=True, tag=tags)

    cinza = of.Malha("Ash")

    def monte(r, z, a, j):
        p = (math.cos(a) * r, math.sin(a) * r, 0)
        h = 0.040 * (1 - of.sstep(0.05, 0.44, r)) + 0.014 * of.ruido(p, 9, 3) + 0.010 * of.ruido(p, 23, 4)
        borda = of.sstep(0.53, 0.42, r) if r < 0.42 else 1 - of.sstep(0.42, 0.53, r)
        return r * (1 + 0.05 * of.ruido((math.cos(a), math.sin(a), 2), 2.0, 5)), max(0.012 + h, 0.004) * borda + 0.0015
    cinza.add(of.torno([(0, 0.055)] + [(0.53 * (i / 11) ** 0.9, 0) for i in range(1, 12)], 36, tampas=(False, False), fn=monte), "Ash", costurado=True, den=0.8)
    for i in range(30):
        a, R = rnd.uniform(0, 6.28), 0.40 * math.sqrt(rnd.uniform(0.02, 1))
        r = rnd.uniform(0.012, 0.030)
        cinza.add(of.pedra(r, 200 + i, sub=2, planos=6, folga=(0.55, 0.85), rug=0.2, escala=(1.35, 0.9, 0.8)), "Charcoal",
                  of.mover(R * math.cos(a), R * math.sin(a), 0.020 + 0.036 * (1 - of.sstep(0.05, 0.42, R)) + r * 0.25) @ of.rot("Z", rnd.uniform(0, 360)) @ of.rot("X", rnd.uniform(-40, 40)))

    def raio(n):
        x, y, z = n.sep(n.pos())
        return n.m("SQRT", n.soma(n.vezes(x, x), n.vezes(y, y))), z

    def queima(n):
        r, z = raio(n)
        r = n.soma(r, n.vezes(n.m("SUBTRACT", n.ruido(n.pos(), 9, 5), 0.5), 0.22), n.vezes(z, -0.06))
        return n.faixa(r, 0.30, 0.20)

    def fuligem(n):
        r, z = raio(n)
        x, y, _ = n.sep(n.normal())
        px, py, _ = n.sep(n.pos())
        dentro = n.soma(n.vezes(x, px, -2.0), n.vezes(y, py, -2.0))   # > 0 virada para o fogo
        f = n.faixa(n.soma(dentro, n.vezes(n.m("SUBTRACT", n.ruido(n.pos(), 11, 5), 0.5), 1.5), n.vezes(z, -1.2)), -0.40, 0.42)
        return n.vezes(f, n.faixa(r, 0.62, 0.50), 0.95)

    return {
        "pecas": [pedras, lenha, cinza],
        "mats": {"Stone": mt.pedra(fuligem=fuligem, escala=3.2), "Firewood": mt.lenha(queima), "Ash": mt.cinza(), "Charcoal": mt.carvao(0.6)},
        "ancoras": {"centro_da_cama_de_cinza": of.godot((0, 0, 0.05)), "topo_da_lenha": of.godot((0, 0, 0.47)), "raio_da_brasa": 0.30},
        "ao": 0.12, "angulo": 50.0,
        "camera": {"azim": -65, "elev": 28, "dist": 3.4, "perto": {"alvo": (0.0, 0.0, 0.17), "dist": 1.5, "elev": 38, "azim": 20}},
    }
