"""Tocha de mão (0,62 m): cabo de madeira com empunhadura de couro, argolas e cesto de ferro forjado
e bojo de pano com piche. Origem no centro da empunhadura; o bojo termina em z = 0,46."""

import math
import random

from mathutils import Vector

import materiais as mt
import oficina as of

BASE, TOPO = -0.16, 0.46
BOJO_Z0, BOJO_R = 0.305, 0.046
PASSO = 0.0175


def onda(a):
    """Ondulação da faixa ao longo da volta (a mesma conta está no material, em `fase`)."""
    return 0.10 * math.sin(2 * a + 0.7) + 0.07 * math.sin(3 * a + 2.0)


def raio_bojo(z, a):
    h = z - BOJO_Z0
    alt = TOPO - BOJO_Z0
    r = 0.022 + (BOJO_R - 0.022) * of.sstep(0.0, 0.06, h)
    domo = 0.060
    if h > alt - domo:
        r *= math.sqrt(max(1 - ((h - (alt - domo)) / domo) ** 2, 0.0))
    p = Vector((math.cos(a) * 1.4, math.sin(a) * 1.4, h * 22))
    return r * (1 + 0.09 * of.ruido(p, 1.0, 5) + 0.05 * of.ruido(p, 2.6, 6)) - 0.003


def construir():
    m = of.Malha("HandTorch")
    rnd = random.Random(4)
    # cabo
    pts = [(0.0025 * of.ruido((0, 0, i), 0.35, 3), 0.0025 * of.ruido((9, 0, i), 0.35, 4), BASE + 0.012 + i * 0.045) for i in range(11)]
    m.add(of.tubo(pts, of.circulo(1.0, 12), escala=lambda f: 0.0148 + 0.0030 * f + 0.0006 * of.ruido((f * 9, 0, 0), 1.0, 8)), "Wood", costurado=True)
    # pomo de ferro
    m.add(of.torno([(0, BASE), (0.010, BASE + 0.0008), (0.0165, BASE + 0.005), (0.0195, BASE + 0.012), (0.0195, BASE + 0.020),
                    (0.0172, BASE + 0.025), (0.0172, BASE + 0.040), (0.0186, BASE + 0.042), (0.0186, BASE + 0.047), (0.0150, BASE + 0.0475)],
                   20, tampas=(False, False)), "Iron", costurado=True)

    # empunhadura de couro enrolada em espiral
    z0, z1 = -0.088, 0.088
    m.add(of.helice(z0, z1, 0.0185, 18, [(0.0, -0.0004), (0.05, 0.0021), (0.45, 0.0019), (0.93, 0.0006)],
                    lambda z, a: 0.0178 + 0.0008 * of.ruido((math.cos(a) * 2, math.sin(a) * 2, z * 60), 1.0, 7),
                    lambda a: 0.08 * math.sin(2 * a)), "Leather", den=1.15)
    # argolas nas pontas do couro e virola do cesto
    for z in (z0 - 0.002, z1 + 0.002):
        m.add(of.torno([(0.0165, z - 0.005), (0.0208, z - 0.0045), (0.0222, z), (0.0208, z + 0.0045), (0.0165, z + 0.005)], 22, tampas=(False, False)),
              "Iron", costurado=True)
    m.add(of.torno([(0.0172, 0.243), (0.0212, 0.2435), (0.0222, 0.247), (0.0212, 0.251), (0.0196, 0.2525), (0.0196, 0.292), (0.0214, 0.294),
                    (0.0224, 0.298), (0.0214, 0.302), (0.0172, 0.303)], 22, tampas=(False, False)), "Iron", costurado=True)
    # cesto: seis hastes que abrem e viram para fora, duas cintas e rebites
    for i in range(6):
        a = of.DUAS_PI * i / 6 + rnd.uniform(-0.04, 0.04)
        d = Vector((math.cos(a), math.sin(a), 0))
        k = rnd.uniform(-0.002, 0.002)
        ctrl = [(0.0210, 0.262), (0.0225, 0.290), (0.0390, 0.312), (0.0545, 0.340), (0.0590, 0.372), (0.0600, 0.400),
                (0.0660 + k, 0.424 + k), (0.0770 + k, 0.434 + k), (0.0835 + k, 0.426 + k)]
        pts = of.catmull([d * r + Vector((0, 0, z)) for r, z in ctrl], 2)
        m.add(of.tubo(pts, of.retangulo(0.0115, 0.0034, 0.0008), escala=lambda f: 1.0 - 0.72 * of.sstep(0.74, 1.0, f), cima=d), "Iron", costurado=True)
        for r, z in ((0.0228, 0.272), (0.0600, 0.345), (0.0634, 0.398)):
            m.add(of.parafuso(0.0036, 0.0026, 8), "Iron", of.alinhar(d * r + Vector((0, 0, z)), d), den=0.7)
    for r, z in ((0.0572, 0.345), (0.0612, 0.398)):
        def torta(rr, zz, a, j, z=z):
            return rr + 0.0007 * of.ruido((math.cos(a) * 2, math.sin(a) * 2, z * 9), 1.0, 2), zz + 0.0012 * of.ruido((math.cos(a), math.sin(a), 3 + z), 1.0, 5)
        m.add(of.torno([(r, z - 0.006), (r + 0.0026, z - 0.0055), (r + 0.0026, z + 0.0055), (r, z + 0.006)], 30, fechado=True, fn=torta), "Iron", costurado=True)
    # bojo de pano enrolado e o nó carbonizado que fecha o topo
    m.add(of.helice(BOJO_Z0, TOPO - 0.006, PASSO, 32, [(0.0, -0.0006), (0.07, 0.0040), (0.30, 0.0044), (0.62, 0.0030), (0.94, 0.0006)], raio_bojo, onda),
          "TarCloth", den=1.4)
    vs, fs, c = of.pedra(0.028, 5, sub=2, planos=3, rug=0.25, escala=(1, 0.95, 0.42))
    dz = TOPO - max(v.z for v in vs)
    m.add((vs, fs, c), "TarCloth", of.mover(0, 0, dz), den=1.2)
    # pontas de pano soltas
    for a, z, comp in ((0.6, 0.352, 0.040), (3.9, 0.372, 0.032)):
        d, t = Vector((math.cos(a), math.sin(a), 0)), Vector((-math.sin(a), math.cos(a), 0))
        pts = of.catmull([d * 0.045 + Vector((0, 0, z)), d * 0.0515 + t * 0.012 + Vector((0, 0, z - 0.002)), d * 0.0530 + t * 0.020 + Vector((0, 0, z - comp * 0.5)),
                          d * 0.0555 + t * 0.021 + Vector((0, 0, z - comp))], 3)
        m.add(of.tubo(pts, of.retangulo(0.013, 0.0016), cima=d, torcao=lambda f: 0.5 * f), "TarCloth", costurado=True)

    def queima(n):
        z = n.sep(n.pos())[2]
        return n.faixa(n.soma(z, n.vezes(n.ruido(n.pos(), 30, 4), 0.07)), 0.415, 0.475)

    def fase(n):
        x, y, z = n.sep(n.pos())
        a = n.m("ARCTAN2", y, x)
        on = n.soma(n.vezes(n.m("SINE", n.soma(n.vezes(a, 2.0), 0.7)), 0.10), n.vezes(n.m("SINE", n.soma(n.vezes(a, 3.0), 2.0)), 0.07))
        f = n.soma(n.vezes(n.soma(z, -BOJO_Z0), 1.0 / PASSO), n.vezes(a, -1.0 / of.DUAS_PI), n.vezes(on, -1.0), 8.0)
        return n.m("FRACT", f), n.vezes(a, BOJO_R), z

    def fuligem(n):
        z = n.sep(n.pos())[2]
        f = n.faixa(n.soma(z, n.vezes(n.ruido(n.pos(), 24, 4), 0.09)), 0.28, 0.44)
        return n.vezes(f, n.faixa(n.ruido(n.pos(), 90, 3), 0.25, 0.65, 0.6, 1.0))

    def fuligem_cabo(n):
        z = n.sep(n.pos())[2]
        return n.vezes(n.faixa(n.soma(z, n.vezes(n.ruido(n.pos(), 18, 4), 0.10)), 0.20, 0.33), 0.75)

    return {
        "pecas": [m],
        "mats": {"Wood": mt.madeira(6.0, val=0.95, fuligem=fuligem_cabo), "Leather": mt.couro(),
                 "Iron": mt.ferro(8.0, ferrugem=0.5, claro=2.2, fuligem=fuligem), "TarCloth": mt.pano_piche(queima, fase=fase)},
        "ancoras": {"topo_do_bojo": of.godot((0, 0, TOPO)), "centro_do_bojo": of.godot((0, 0, 0.385)), "raio_do_bojo": BOJO_R + 0.004,
                    "base_do_cabo": of.godot((0, 0, BASE))},
        "ao": 0.06,
        "camera": {"azim": -60, "elev": 14, "dist": 4.0, "perto": {"alvo": (0, 0, 0.36), "dist": 0.62, "elev": 18}},
    }
