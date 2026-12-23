"""Tambor de fogo: tambor de aço enferrujado sem tampa (0,88 × 0,29 m), amassado, com furos na metade
de baixo, fuligem na borda e madeira queimada saindo por cima. Origem no centro da base."""

import math
import random

from mathutils import Vector

import materiais as mt
import oficina as of
import tambor as tb
from campfire import acha

CHAO = 0.52           # altura da cama de cinza dentro do tambor
AMASSOS = [(5.0, 0.45, 0.34, 0.085, 0.024), (3.7, 0.74, 0.40, 0.090, 0.020), (1.1, 0.66, 0.36, 0.080, 0.022), (2.3, 0.28, 0.42, 0.075, 0.018), (0.1, 0.20, 0.30, 0.060, 0.014)]


def construir():
    rnd = random.Random(31)
    H, R = tb.H, tb.R
    E = 0.0045
    m = of.Malha("Drum")
    zs = tb.zs_parede(0.062)
    fora = [(R - 0.0085, 0.003), (R - 0.004, 0.0), (R + 0.0015, 0.0012), (R + 0.0035, 0.006), (R + 0.0020, 0.014), (R - 0.0045, 0.0185)]
    fora += [(tb.raio_parede(z), z) for z in zs]
    fora += [(R - 0.0040, H - 0.016), (R + 0.0020, H - 0.012), (R + 0.0040, H - 0.0055), (R + 0.0010, H), (R - 0.0060, H - 0.0010), (R - 0.0092, H - 0.0060), (R - 0.0095, H - 0.016)]
    dentro = [(tb.raio_parede(z) - E, z) for z in reversed(zs)]      # mesmas alturas: paralela à de fora, mesmo no amassado
    casca = of.torno([(0, 0.012)] + fora + dentro + [(0, 0.022)], 40, tampas=(False, False))
    furos = []
    for z, qtd, fase in ((0.092, 10, 0.0), (0.212, 10, 0.5), (0.405, 7, 0.2)):
        for i in range(qtd):
            a = of.DUAS_PI * (i + fase + rnd.uniform(-0.08, 0.08)) / qtd
            d = Vector((math.cos(a), math.sin(a), 0))
            r = rnd.uniform(0.0155, 0.0205)
            cont = [(r * rnd.uniform(0.86, 1.08) * math.cos(of.DUAS_PI * k / 9), r * rnd.uniform(0.86, 1.08) * math.sin(of.DUAS_PI * k / 9)) for k in range(9)]
            mt_ = of.alinhar(d * (R - 0.05) + Vector((0, 0, z + rnd.uniform(-0.008, 0.008))), d)
            vs = [mt_ @ Vector((x, y, h)) for h in (0.0, 0.09) for x, y in cont]
            fs = [tuple(range(8, -1, -1)), tuple(range(9, 18))] + [(k, (k + 1) % 9, (k + 1) % 9 + 9, k + 9) for k in range(9)]
            furos.append((vs, fs))
    vs, fs, _ = of.furar(casca, furos)

    def torcer(p, l):
        # a borda empenou com o calor
        p = tb.amassar(p, 1.0, AMASSOS)
        a = math.atan2(p.y, p.x)
        t = of.sstep(0.62, H, p.z)
        k = 1.0 + t * (0.030 * math.sin(2 * a + 0.6) + 0.012 * math.sin(5 * a))
        return p.x * k, p.y * k, p.z + t * 0.007 * math.sin(3 * a + 1.0)
    # smart project com a parede em gomos largos; as tampas têm mais de 4 lados mas `tag` não é usada
    m.add((vs, fs, set()), "RustySteel", fn=torcer)

    w = of.Malha("Wood")
    ri = R - 0.018

    def cama(r, z, a, j):
        p = (math.cos(a) * r, math.sin(a) * r, 1)
        return r, z + 0.016 * of.ruido(p, 12, 2) + 0.008 * of.ruido(p, 30, 5)
    w.add(of.torno([(0, CHAO + 0.02), (0.09, CHAO + 0.015), (0.18, CHAO), (ri, CHAO - 0.02), (ri, CHAO - 0.05)], 28, tampas=(False, False), fn=cama), "Ash", costurado=True, den=0.6)
    for i in range(11):
        a, r = rnd.uniform(0, 6.28), 0.22 * math.sqrt(rnd.random())
        w.add(of.pedra(rnd.uniform(0.018, 0.034), 700 + i, sub=2, planos=7, folga=(0.5, 0.85), rug=0.2, escala=(1.3, 0.9, 0.8)), "Charcoal",
              of.mover(r * math.cos(a), r * math.sin(a), CHAO + 0.022) @ of.rot("Z", rnd.uniform(0, 360)) @ of.rot("X", rnd.uniform(-40, 40)))
    # lenha rachada e tábuas encostadas na parede, algumas passando da borda
    for i in range(9):
        a = of.DUAS_PI * (i + rnd.uniform(-0.2, 0.2)) / 9
        d, t = Vector((math.cos(a), math.sin(a), 0)), Vector((-math.sin(a), math.cos(a), 0))
        alto = (0.985, 0.845, 0.93, 0.80, 1.02, 0.86, 0.91, 0.83, 0.955)[i]
        pe = -d * rnd.uniform(0.02, 0.13) + t * rnd.uniform(-0.09, 0.09) + Vector((0, 0, CHAO - 0.01))
        rt = min(0.205, 0.205 * (alto - CHAO) / 0.30)
        topo = d * rt * rnd.uniform(0.80, 1.0) + t * rnd.uniform(-0.03, 0.03) + Vector((0, 0, alto))
        comp = (topo - pe).length
        if i % 3 == 1:
            lx, ly = rnd.uniform(0.070, 0.095), rnd.uniform(0.018, 0.024)
            forma = of.caixa(lx, ly, comp, 0.003, cortes=5)
            vs2 = [Vector((v.x * (1 - 0.25 * max(v.z / comp + 0.1, 0)) + 0.006 * of.ruido(v, 14, i), v.y * (1 + 0.5 * of.ruido(v, 16, i + 4)), v.z + (0.03 * of.ruido((v.x * 45, i, 0)) if v.z > comp * 0.4 else 0))) for v in forma[0]]
            w.add((vs2, forma[1], forma[2]), "Firewood", of.alinhar((pe + topo) / 2, topo - pe, rnd.uniform(0, 6.28)), tag=0.0)
        else:
            forma, tags = acha(comp, rnd.uniform(0.042, 0.054), math.radians(rnd.uniform(100, 170)), 90 + i, cone=0.18)
            w.add(forma, "Firewood", of.alinhar(pe, topo - pe, rnd.uniform(0, 6.28)), costurado=True, tag=tags)

    def queima(n):
        z = n.sep(n.pos())[2]
        lim = n.num(0.90, 1.12, n.rnd())
        f = n.soma(z, n.vezes(n.m("SUBTRACT", n.ruido(n.pos(), 11, 5), 0.5), 0.20), n.vezes(lim, -1.0))
        return n.faixa(f, 0.045, -0.045)

    def fuligem(n):
        x, y, z = n.sep(n.pos())
        ang = n.m("ARCTAN2", y, x)
        lingua = n.vezes(n.m("SUBTRACT", n.ruido(n.junta(n.vezes(ang, 2.2), n.vezes(z, 1.2), 0.0), 2.4, 5, 0.6), 0.5), 0.50)
        cima = n.faixa(n.soma(z, lingua), 0.66, 0.88)
        r = n.m("SQRT", n.soma(n.vezes(x, x), n.vezes(y, y)))
        nx, ny, _ = n.sep(n.normal())
        dentro = n.faixa(n.soma(n.vezes(nx, x), n.vezes(ny, y)), 0.0, -0.10)     # face virada para o eixo
        return n.vezes(n.maior(cima, n.vezes(dentro, n.faixa(r, 0.30, 0.28, 0.6, 1.0))), n.faixa(n.ruido(n.pos(), 70, 3), 0.2, 0.6, 0.7, 1.0), 0.95)

    def onde_tinta(n):
        z = n.sep(n.pos())[2]
        return n.vezes(n.faixa(n.soma(z, n.vezes(n.m("SUBTRACT", n.ruido(n.pos(), 5, 5), 0.5), 0.4)), 0.62, 0.40), 0.95)

    return {
        "pecas": [m, w],
        "mats": {"RustySteel": mt.aco_enferrujado(fuligem=fuligem, tinta=((0.030, 0.095, 0.120), onde_tinta)), "Ash": mt.cinza(), "Charcoal": mt.carvao(0.5),
                 "Firewood": mt.lenha(queima)},
        "ancoras": {"cama_de_cinza": of.godot((0, 0, CHAO + 0.02)), "borda": of.godot((0, 0, H)), "raio_interno": round(R - 0.0095, 4)},
        "ao": 0.10, "angulo": 38.0,
        "camera": {"azim": -60, "elev": 24, "dist": 3.6, "perto": {"alvo": (0, 0, 0.84), "dist": 1.25, "elev": 36}},
    }
