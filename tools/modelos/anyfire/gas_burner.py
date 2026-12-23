"""Fogareiro de anel: queimador de 7 cm de raio com uma coroa de furos, trempe de quatro braços, base
de aço esmaltado com registro e entrada de gás. Origem no centro da base, no chão."""

import math

from mathutils import Matrix, Vector

import materiais as mt
import oficina as of

R = 0.070
Z_FURO = 0.0665
N_FUROS = 28


def construir():
    m = of.Malha("GasBurner")
    fer, ac, tin, lat = "CastIron", "Steel", "Enamel", "Brass"

    def saia(p, l):
        # base: borda virada para baixo e cantos do prato levemente abaulados
        return p
    # base quadrada de chapa estampada
    base = of.caixa(0.225, 0.225, 0.020, 0.0055, seg=2, fn=lambda c: (c.x, c.y, c.z + (0.0010 * (1 - (max(abs(c.x), abs(c.y)) / 0.1125) ** 2) if c.z > 0 else 0)))
    m.add(base, tin, of.mover(0, 0, 0.020), fn=saia, den=0.9)
    for sx in (-1, 1):
        for sy in (-1, 1):
            m.add(of.torno([(0.0095, 0.0), (0.0110, 0.0015), (0.0100, 0.0120), (0.0070, 0.0125)], 12, tampas=(True, False)), "Rubber", of.mover(sx * 0.092, sy * 0.092, 0), costurado=True, den=0.5)
            m.add(of.parafuso(0.0046, 0.0026, 10), ac, of.mover(sx * 0.098, sy * 0.098, 0.0300), den=0.5)
    # bandeja de respingo e coluna
    m.add(of.torno([(0.018, 0.0345), (0.050, 0.0338), (0.078, 0.0330), (0.090, 0.0350), (0.0965, 0.0385), (0.0985, 0.0383), (0.0920, 0.0338), (0.080, 0.0312), (0.018, 0.0312)], 40, fechado=True), ac, costurado=True, den=0.9)
    m.add(of.torno([(0.0215, 0.028), (0.0205, 0.040), (0.0165, 0.046), (0.0165, 0.056), (0.0225, 0.062), (0.0225, 0.0665), (0.0150, 0.0700), (0.0045, 0.0705), (0.0040, 0.0675), (0, 0.0675)], 24, tampas=(True, False)), fer, costurado=True)
    # anel do queimador: seção em D, com furos de verdade na face de fora de cima
    sec = [(R - 0.0125, 0.0555), (R + 0.0085, 0.0550), (R + 0.0125, 0.0580), (R + 0.0128, 0.0630), (R + 0.0085, 0.0700), (R + 0.0030, 0.0735), (R - 0.0060, 0.0735), (R - 0.0115, 0.0700), (R - 0.0130, 0.0630)]
    anel = of.torno(sec, 56, fechado=True)
    furos = []
    d_out = Vector((0.0070, 0.0, 0.0043)).normalized()     # normal da face inclinada
    for i in range(N_FUROS):
        a = of.DUAS_PI * (i + 0.5) / N_FUROS
        g = Matrix.Rotation(a, 4, "Z")
        o = g @ (Vector((R + 0.01065, 0, Z_FURO)) - d_out * 0.0045)
        M = of.alinhar(o, g.to_3x3() @ d_out)
        cont = of.circulo(0.0021, 6)
        vs = [M @ Vector((x, y, h)) for h in (0.0, 0.012) for x, y in cont]
        fs = [tuple(range(5, -1, -1)), tuple(range(6, 12))] + [(q, (q + 1) % 6, (q + 1) % 6 + 6, q + 6) for q in range(6)]
        furos.append((vs, fs))
    m.add(of.furar(anel, furos), fer, tag=0.0, den=1.25)
    # três canais que ligam a coluna ao anel
    for i in range(3):
        a = of.DUAS_PI * i / 3 + 0.5
        d = Vector((math.cos(a), math.sin(a), 0))
        m.add(of.tubo([d * 0.014 + Vector((0, 0, 0.0600)), d * 0.040 + Vector((0, 0, 0.0605)), d * (R - 0.004) + Vector((0, 0, 0.0625))], of.retangulo(0.0135, 0.0095, 0.0028), cima=(0, 0, 1)), fer, costurado=True, den=0.8)
    # trempe: aro e quatro braços com dente
    zt = 0.0400
    pts = [Vector((0.1015 * math.cos(of.DUAS_PI * i / 40), 0.1015 * math.sin(of.DUAS_PI * i / 40), zt)) for i in range(40)]
    m.add(of.tubo(pts, of.circulo(0.0040, 7), fechado=True, cima=(0, 0, 1)), fer, costurado=True)
    for i in range(4):
        a = of.DUAS_PI * i / 4 + math.pi / 4
        d, t = Vector((math.cos(a), math.sin(a), 0)), Vector((-math.sin(a), math.cos(a), 0))
        ctrl = [(0.1060, 0.0315), (0.1050, 0.0480), (0.1035, 0.0740), (0.1000, 0.0905), (0.0900, 0.0960), (0.0620, 0.0965), (0.0345, 0.0965), (0.0290, 0.0945)]
        m.add(of.tubo(of.catmull([d * r + Vector((0, 0, z)) for r, z in ctrl], 2), of.retangulo(0.0062, 0.0098, 0.0014), cima=t, torcao=lambda f: math.pi / 2, escala=lambda f: 1.0 - 0.35 * of.sstep(0.8, 1.0, f)), fer, costurado=True)
        m.add(of.caixa(0.010, 0.0085, 0.0050, 0.0010), fer, of.mover(d * 0.1010 + Vector((0, 0, 0.1000))) @ of.rot("Z", math.degrees(a)), den=0.7)
    # tubo de gás, registro e manípulo na frente (-Y no Blender, +Z no Godot)
    m.add(of.tubo([(0, -0.020, 0.0480), (0, -0.060, 0.0480), (0, -0.104, 0.0480), (0, -0.122, 0.0480)], of.circulo(0.0062, 10)), lat, costurado=True, den=0.8)
    m.add(of.torno([(0.0062, -0.012), (0.0098, -0.012), (0.0104, -0.010), (0.0104, 0.010), (0.0098, 0.012), (0.0062, 0.012)], 6, tampas=(False, False)), lat, of.alinhar((0, -0.112, 0.0480), (0, -1, 0)), costurado=True)

    def lobulos(r, z, a, j):
        return r * (1.0 + 0.055 * math.cos(8 * a) * of.sstep(0.008, 0.012, r)), z
    m.add(of.torno([(0.0050, 0.0), (0.0120, 0.0005), (0.0165, 0.0025), (0.0175, 0.0060), (0.0165, 0.0150), (0.0140, 0.0175), (0, 0.0182)], 32, tampas=(True, False), fn=lobulos), "Knob", of.alinhar((0, -0.124, 0.0480), (0, -1, 0)), costurado=True)
    m.add(of.caixa(0.0024, 0.0110, 0.0016, 0.0004), "Enamel", of.alinhar((0, -0.1423, 0.0480), (0, -1, 0)) @ of.mover(0, 0.0065, 0), den=0.6)
    ent = [(0.010, 0.008, 0.0480), (0.048, 0.044, 0.0480), (0.084, 0.082, 0.0470), (0.101, 0.108, 0.0440), (0.108, 0.132, 0.0400), (0.112, 0.152, 0.0360)]
    m.add(of.tubo(of.catmull(ent, 3), of.circulo(0.0055, 9)), lat, costurado=True, den=0.8)
    m.add(of.torno([(0.0055, -0.009), (0.0092, -0.009), (0.0098, -0.007), (0.0098, 0.007), (0.0092, 0.009), (0.0055, 0.009)], 6, tampas=(False, False)), lat, of.alinhar(ent[4], Vector(ent[5]) - Vector(ent[3])), costurado=True, den=0.8)

    def fuligem(n):
        x, y, z = n.sep(n.pos())
        r = n.m("SQRT", n.soma(n.vezes(x, x), n.vezes(y, y)))
        ru = n.vezes(n.m("SUBTRACT", n.ruido(n.pos(), 45, 5), 0.5), 0.022)
        return n.vezes(n.faixa(n.soma(z, ru), 0.066, 0.090), n.faixa(r, 0.11, 0.085), 0.65)

    def quente(n):
        x, y, z = n.sep(n.pos())
        r = n.m("SQRT", n.soma(n.vezes(x, x), n.vezes(y, y)))
        return n.vezes(n.faixa(n.soma(r, n.vezes(n.m("SUBTRACT", n.ruido(n.pos(), 40, 4), 0.5), 0.02)), 0.095, 0.070), 0.30)

    def ferro_fundido(n):
        n.arredonda = 0.0008
        lp, pos = n.lp(), n.pos()
        g = n.ruido(lp, 420, 4, 0.65)
        cor = n.cor((0.020, 0.020, 0.021), (0.052, 0.050, 0.049), n.faixa(g, 0.3, 0.7))
        man = n.faixa(n.ruido(pos, 55, 5), 0.58, 0.74)
        cor = n.cor(cor, (0.10, 0.040, 0.016), n.vezes(man, 0.55))
        q = n.vezes(n.quina(0.0012), n.faixa(n.ruido(lp, 200, 3), 0.35, 0.6), 0.55)
        cor = n.cor(cor, (0.26, 0.25, 0.245), q)
        cor, rug, metal = mt._fuligem(n, cor, n.num(n.faixa(g, 0.3, 0.7, 0.50, 0.72), 0.4, q), n.num(0.55, 0.05, man), fuligem)
        return cor, rug, metal, n.soma(n.vezes(g, 0.00035), n.vezes(man, 0.0002))

    return {
        "pecas": [m],
        "mats": {fer: ferro_fundido, ac: mt.aco(tom=(0.36, 0.36, 0.36), rugo=(0.34, 0.52), sujeira=0.8, quente=quente, raio=0.001, arr=0.0006),
                 tin: mt.pintado((0.022, 0.060, 0.072), lascas=0.42, sujeira=0.45, raio=0.0022, brilho=0.20, ferrugem=0.5, arr=0.0010),
                 lat: mt.latao(0.6), "Rubber": mt.borracha(), "Knob": mt.borracha(tom=(0.028, 0.027, 0.027))},
        "ancoras": {"altura_dos_furos": Z_FURO, "raio_dos_furos": 0.0807, "raio_do_anel": R, "topo_da_trempe": 0.1025, "furos": N_FUROS},
        "ao": 0.025, "angulo": 38.0,
        "camera": {"azim": -60, "elev": 30, "dist": 3.3, "perto": {"alvo": (0, 0, 0.065), "dist": 0.36, "elev": 35}},
    }
