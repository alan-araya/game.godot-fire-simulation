"""Braseiro medieval de ferro (0,95 m): tacho rebitado com pontas na borda, três pernas em S com pé
de voluta, argola de travamento, duas alças e o tacho cheio de carvão. Origem no chão."""

import math
import random

from mathutils import Vector

import materiais as mt
import oficina as of

BORDA = 0.90


def construir():
    rnd = random.Random(7)
    f = of.Malha("Iron")
    # tacho com espessura (perfil de fora de baixo para cima, volta por dentro)
    fora = [(0.050, 0.716), (0.130, 0.724), (0.200, 0.748), (0.252, 0.790), (0.284, 0.840), (0.297, 0.885), (0.300, BORDA)]
    dentro = [(0.293, BORDA), (0.288, 0.872), (0.270, 0.835), (0.200, 0.790), (0, 0.775)]

    def torta(r, z, a, j):
        k = 0.0035 * of.ruido((math.cos(a) * 1.6, math.sin(a) * 1.6, z * 9), 1.0, 3)
        return r + k * min(r / 0.2, 1), z + 0.003 * of.ruido((math.cos(a) * 1.2, math.sin(a) * 1.2, 4), 1.0, 6)
    f.add(of.torno([(0, 0.714)] + fora + dentro, 44, tampas=(False, False), fn=torta), "Iron", costurado=True)
    f.add(of.torno([(0.297, 0.846), (0.3065, 0.847), (0.3090, 0.884), (0.3000, 0.885)], 40, fechado=True, fn=torta), "Iron", costurado=True)
    # borda enrolada
    pts = [Vector((0.300 * math.cos(of.DUAS_PI * i / 44), 0.300 * math.sin(of.DUAS_PI * i / 44), BORDA)) for i in range(44)]
    f.add(of.tubo(pts, of.circulo(0.0085, 7), fechado=True, cima=(0, 0, 1)), "Iron", costurado=True)
    for i in range(16):
        a = of.DUAS_PI * (i + 0.5) / 16
        d = Vector((math.cos(a), math.sin(a), 0))
        f.add(of.parafuso(0.0085, 0.0065, 8), "Iron", of.alinhar(d * 0.3070 + Vector((0, 0, 0.866)), d), den=0.8)
    # pontas forjadas em volta da borda
    for i in range(9):
        a = of.DUAS_PI * i / 9
        d = Vector((math.cos(a), math.sin(a), 0))
        k = rnd.uniform(-0.004, 0.004)
        pts = [d * 0.3105 + Vector((0, 0, 0.850)), d * 0.3125 + Vector((0, 0, 0.885)), d * 0.3160 + Vector((0, 0, 0.912)), d * (0.3230 + k) + Vector((0, 0, 0.933)), d * (0.3330 + k) + Vector((0, 0, 0.950))]
        f.add(of.tubo(pts, of.retangulo(0.030, 0.0065, 0.0015), cima=d, escala=lambda t: 1.0 - 0.85 * of.sstep(0.35, 1.0, t)), "Iron", costurado=True)
    # pernas em S: descem do tacho, fecham na argola e abrem até o pé em voluta
    for i in range(3):
        a = of.DUAS_PI * i / 3 + math.radians(30)
        d = Vector((math.cos(a), math.sin(a), 0))
        ctrl = [(0.302, 0.838), (0.294, 0.775), (0.248, 0.690), (0.185, 0.590), (0.152, 0.480), (0.165, 0.360), (0.215, 0.230), (0.285, 0.100), (0.325, 0.030)]
        volta = [(0.360, 0.0125), (0.392, 0.026), (0.398, 0.055), (0.376, 0.071), (0.358, 0.056)]
        pts = of.catmull([d * r + Vector((0, 0, z)) for r, z in ctrl + volta], 2)
        t = Vector((-math.sin(a), math.cos(a), 0))
        f.add(of.tubo(pts, of.retangulo(0.024, 0.021, 0.0035), cima=t, escala=lambda u: 1.0 - 0.45 * of.sstep(0.72, 1.0, u)), "Iron", costurado=True)
        for r, z in ((0.3100, 0.818), (0.3030, 0.782)):
            f.add(of.parafuso(0.0085, 0.007, 8), "Iron", of.alinhar(d * r + Vector((0, 0, z)), d + Vector((0, 0, -0.15))), den=0.8)
        # abraçadeira na argola do meio
        f.add(of.caixa(0.036, 0.034, 0.030, 0.004), "Iron", of.mover(d * 0.150 + Vector((0, 0, 0.470))) @ of.rot("Z", math.degrees(a)))
        # voluta de enfeite entre a argola e o tacho
        cen = d * 0.128 + Vector((0, 0, 0.595))
        pts = []
        for s in range(19):
            u = s / 18
            ang = -1.9 + 5.2 * u
            rr = 0.052 * (1 - 0.70 * u)
            pts.append(cen + d * (rr * math.cos(ang)) + Vector((0, 0, rr * math.sin(ang))))
        f.add(of.tubo(pts, of.retangulo(0.014, 0.0075, 0.0015), cima=t, escala=lambda u: 1.0 - 0.35 * u), "Iron", costurado=True)
    for r, z, s in ((0.136, 0.470, 0.0070), (0.262, 0.150, 0.0060)):
        pts = [Vector((r * math.cos(of.DUAS_PI * i / 36), r * math.sin(of.DUAS_PI * i / 36), z)) for i in range(36)]
        f.add(of.tubo(pts, of.circulo(s, 6), fechado=True, cima=(0, 0, 1)), "Iron", costurado=True)
    # alças de argola
    for a in (math.radians(0), math.radians(180)):
        d, t = Vector((math.cos(a), math.sin(a), 0)), Vector((-math.sin(a), math.cos(a), 0))
        f.add(of.tubo(of.arco(d * 0.322 + Vector((0, 0, 0.866)), 0.0115, 0, of.DUAS_PI * 0.999, 9, d, (0, 0, 1)), of.circulo(0.0045, 6), cima=t), "Iron", costurado=True)
        cen = d * 0.336 + Vector((0, 0, 0.822))
        eixo = (d * 0.12 + Vector((0, 0, 1))).normalized()
        pts = [cen + t * (0.040 * math.cos(of.DUAS_PI * i / 20)) + eixo * (0.040 * math.sin(of.DUAS_PI * i / 20)) for i in range(20)]
        f.add(of.tubo(pts, of.circulo(0.0055, 6), fechado=True, cima=d), "Iron", costurado=True)

    c = of.Malha("Coals")

    def cama(r, z, a, j):
        return r, z + 0.008 * of.ruido((math.cos(a) * r, math.sin(a) * r, 0), 25, 2)
    c.add(of.torno([(0, 0.876), (0.08, 0.875), (0.16, 0.868), (0.23, 0.856), (0.281, 0.846), (0.281, 0.820)], 28, tampas=(False, False), fn=cama), "Ash", costurado=True, den=0.6)
    postos = []
    tent = 0
    while len(postos) < 64 and tent < 20000:
        tent += 1
        r = 0.262 * math.sqrt(rnd.random())
        a = rnd.uniform(0, of.DUAS_PI)
        s = rnd.uniform(0.029, 0.048) * (1.0 if r < 0.2 else 0.85)
        p = Vector((r * math.cos(a), r * math.sin(a), 0))
        if all((p - q).length > (s + sq) * 0.50 for q, sq in postos):
            postos.append((p, s))
    for i, (p, s) in enumerate(postos):
        z = 0.866 + 0.040 * (1 - of.sstep(0.0, 0.27, p.length)) + rnd.uniform(-0.007, 0.012)
        c.add(of.pedra(s, 300 + i, sub=3, planos=8, folga=(0.50, 0.85), rug=0.16, escala=(1.15, 0.95, 0.85), alvo=66), "Coal",
              of.mover(p.x, p.y, z) @ of.rot("Z", rnd.uniform(0, 360)) @ of.rot("X", rnd.uniform(-60, 60)))

    def fuligem(n):
        x, y, z = n.sep(n.pos())
        ru = n.vezes(n.m("SUBTRACT", n.ruido(n.pos(), 12, 5), 0.5), 0.14)
        return n.vezes(n.faixa(n.soma(z, ru), 0.80, 0.93), 0.85)

    return {
        "pecas": [f, c],
        "mats": {"Iron": mt.ferro(4.0, ferrugem=0.75, claro=2.3, fuligem=fuligem, raio=0.0035), "Coal": mt.carvao(0.28, 5.0), "Ash": mt.cinza()},
        "ancoras": {"topo_do_carvao": of.godot((0, 0, 0.93)), "raio_do_carvao": 0.27, "borda": of.godot((0, 0, BORDA))},
        "ao": 0.10,
        "camera": {"azim": -60, "elev": 20, "dist": 3.6, "perto": {"alvo": (0, 0, 0.84), "dist": 1.35, "elev": 38}},
    }
