"""Lança-chamas industrial de mão (desenho genérico próprio, 1,0 m): tubo longo com bocal aberto,
camisa perfurada, tubo do piloto, duas empunhaduras, registro e toco de mangueira.
Aponta para +Y no Blender (-Z no Godot); a origem é o centro da empunhadura de trás."""

import math
import random

from mathutils import Matrix, Vector

import materiais as mt
import oficina as of

Z = 0.078             # altura do eixo do tubo acima da origem
PONTA = 0.840         # boca do bocal


def eixo_y(y, x=0.0, z=Z):
    """Leva o z local para +Y, com a origem em (x, y, z)."""
    return of.alinhar((x, y, z), (0, 1, 0))


def ret_redondo(w, h, r, n=3):
    pts = []
    for cx, cy, a0 in ((w / 2 - r, h / 2 - r, 0), (-w / 2 + r, h / 2 - r, 90), (-w / 2 + r, -h / 2 + r, 180), (w / 2 - r, -h / 2 + r, 270)):
        for i in range(n):
            a = math.radians(a0 + 90 * i / (n - 1))
            pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return pts


def construir():
    rnd = random.Random(3)
    m = of.Malha("Flamethrower")
    ac, tinta, bor, lat, que = "Steel", "PaintedSteel", "Rubber", "Brass", "HotSteel"
    # tubo principal
    m.add(of.torno([(0.0135, 0.0), (0.0135, 0.20), (0.0135, 0.42), (0.0135, 0.62)], 16), ac, eixo_y(0.06), costurado=True)
    for y in (0.085, 0.395, 0.690):
        m.add(of.torno([(0.0130, -0.009), (0.0185, -0.009), (0.0195, -0.007), (0.0195, 0.007), (0.0185, 0.009), (0.0130, 0.009)], 6 if y < 0.1 else 18, tampas=(False, False)), ac, eixo_y(y), costurado=True)
    # corpo da válvula: bloco pintado com tampa parafusada
    corpo = of.tubo([(0, -0.105, Z - 0.002), (0, -0.098, Z - 0.002), (0, 0.040, Z), (0, 0.062, Z + 0.001), (0, 0.072, Z + 0.001)], ret_redondo(0.046, 0.062, 0.010, 4), cima=(0, 0, 1),
                    escala=lambda f: (0.90, 1.0, 1.0, 0.92, 0.62)[round(f * 4)])
    m.add(corpo, tinta, costurado=True, den=1.2)
    m.add(of.caixa(0.0035, 0.088, 0.040, 0.0015), ac, of.mover(0.0238, -0.030, Z))
    for y, z in ((-0.066, -0.013), (-0.066, 0.013), (0.006, -0.013), (0.006, 0.013)):
        m.add(of.parafuso(0.0040, 0.0030), ac, of.alinhar((0.0252, y, Z + z), (1, 0, 0), rnd.uniform(0, 1)), den=0.6)
    # manípulo do registro (roda de cinco lóbulos) em cima
    m.add(of.torno([(0.0075, 0.0), (0.0075, 0.012), (0.0055, 0.013), (0.0055, 0.024)], 10), lat, of.mover(0, -0.060, Z + 0.028), costurado=True, den=0.7)

    def lobulos(r, z, a, j):
        return r * (1.0 + 0.10 * math.cos(6 * a)), z
    m.add(of.torno([(0.006, 0.0), (0.0190, 0.001), (0.0215, 0.004), (0.0215, 0.0085), (0.0190, 0.0115), (0.0090, 0.0125), (0.0080, 0.0105), (0, 0.0105)], 24, tampas=(True, False), fn=lobulos), "RedKnob",
          of.mover(0, -0.060, Z + 0.048), costurado=True)
    # manômetro do lado esquerdo
    m.add(of.torno([(0.0045, 0), (0.0045, 0.010), (0.0150, 0.011), (0.0165, 0.013), (0.0165, 0.022), (0.0150, 0.0235), (0.0140, 0.0215), (0, 0.0215)], 18, tampas=(True, False)), lat,
          of.alinhar((-0.022, -0.002, Z + 0.012), (-1, 0.1, 0.25)), costurado=True, den=0.9)
    # empunhadura de trás (origem no meio dela)
    ge = [(0, 0.000, 0.052), (0, -0.003, 0.030), (0, -0.010, 0.000), (0, -0.019, -0.032), (0, -0.026, -0.056), (0, -0.0275, -0.0615)]
    m.add(of.tubo(of.catmull(ge, 2), ret_redondo(0.029, 0.043, 0.0125, 4), cima=(0, 1, 0), escala=lambda f: 1.0 + 0.07 * math.sin(f * 9.0) + (0.10 * of.sstep(0.8, 0.93, f)) - 0.25 * of.sstep(0.95, 1.0, f)),
          bor, costurado=True, den=1.2)
    # gatilho e guarda-mato
    gat = [(0, 0.030, 0.050), (0, 0.034, 0.030), (0, 0.030, 0.012), (0, 0.036, -0.006)]
    m.add(of.tubo(of.catmull(gat, 3), of.retangulo(0.011, 0.0050, 0.0012), cima=(0, 1, 0)), ac, costurado=True, den=0.9)
    gua = [(0, 0.068, 0.054), (0, 0.072, 0.020), (0, 0.062, -0.012), (0, 0.030, -0.024), (0, -0.004, -0.019)]
    m.add(of.tubo(of.catmull(gua, 3), of.retangulo(0.013, 0.0035, 0.0009), cima=(1, 0, 0), torcao=lambda f: math.pi / 2), ac, costurado=True, den=0.9)
    # engate e mangueira
    m.add(of.torno([(0.0110, 0.0), (0.0165, 0.001), (0.0165, 0.013), (0.0120, 0.0145), (0.0120, 0.018), (0.0150, 0.019), (0.0150, 0.037), (0.0125, 0.0385)], 6, tampas=(True, True)), lat,
          of.alinhar((0, -0.100, Z - 0.002), (0, -1, 0)), costurado=True)
    man = [(0, -0.132, Z - 0.002), (0, -0.158, Z - 0.006), (0.003, -0.186, Z - 0.030), (0.008, -0.198, Z - 0.075), (0.010, -0.196, Z - 0.125)]
    m.add(of.tubo(of.catmull(man, 4), of.circulo(0.0108, 10)), bor, costurado=True)
    fim = Vector(man[-1])
    m.add(of.torno([(0.0118, -0.018), (0.0128, -0.017), (0.0128, 0.004), (0.0105, 0.006), (0.0105, 0.014), (0.0080, 0.014), (0.0075, 0.002), (0, 0.002)], 14, tampas=(False, False)), lat,
          of.alinhar(fim, Vector(man[-1]) - Vector(man[-2])), costurado=True, den=0.8)
    # empunhadura da frente: braçadeira e punho inclinado
    yf = 0.300
    m.add(of.torno([(0.0130, -0.017), (0.0200, -0.017), (0.0215, -0.015), (0.0215, 0.015), (0.0200, 0.017), (0.0130, 0.017)], 18, tampas=(False, False)), tinta, eixo_y(yf), costurado=True)
    m.add(of.caixa(0.020, 0.032, 0.020, 0.003), tinta, of.mover(0, yf, Z - 0.026))
    pf = [(0, yf, Z - 0.034), (0, yf + 0.003, Z - 0.060), (0, yf + 0.008, Z - 0.100), (0, yf + 0.012, Z - 0.134), (0, yf + 0.0125, Z - 0.140)]
    m.add(of.tubo(of.catmull(pf, 3), ret_redondo(0.030, 0.034, 0.0135, 4), cima=(0, 1, 0), escala=lambda f: 0.92 + 0.10 * math.sin(f * math.pi) + 0.12 * of.sstep(0.85, 0.94, f) - 0.25 * of.sstep(0.95, 1.0, f)), bor, costurado=True, den=1.1)
    for s in (-1, 1):
        m.add(of.parafuso(0.0050, 0.0040), ac, of.alinhar((s * 0.0095, yf, Z - 0.026), (s, 0, 0)), den=0.6)
    # camisa perfurada
    y0, y1, rc = 0.430, 0.665, 0.0275
    L = y1 - y0
    camisa = of.torno([(rc - 0.0014, 0.0), (rc + 0.0010, 0.0), (rc + 0.0010, L), (rc - 0.0014, L)], 24, fechado=True)
    furos = []
    for k in range(6):
        for i in range(8):
            a = of.DUAS_PI * (i + 0.5 * (k % 2)) / 8
            d = Vector((math.cos(a), math.sin(a), 0))
            M = of.alinhar(d * 0.018 + Vector((0, 0, 0.030 + k * (L - 0.060) / 5)), d)
            t = d.cross(Vector((0, 0, 1)))
            cont = []
            for q in range(8):
                b = of.DUAS_PI * (q + 0.5) / 8
                cont.append(t * (0.0046 * math.cos(b)) + Vector((0, 0, (0.0046 * math.sin(b)) + math.copysign(0.0065, math.sin(b)))))
            o = M.translation
            vs = [o + c + d * h for h in (0.0, 0.016) for c in cont]
            fs = [tuple(range(7, -1, -1)), tuple(range(8, 16))] + [(q, (q + 1) % 8, (q + 1) % 8 + 8, q + 8) for q in range(8)]
            furos.append((vs, fs))
    m.add(of.furar(camisa, furos), que, eixo_y(y0), tag=0.0, den=1.1)
    for y in (y0 + 0.004, y1 - 0.004):     # discos que centram a camisa no tubo
        m.add(of.torno([(0.0132, -0.003), (rc - 0.0008, -0.003), (rc + 0.0024, -0.0045), (rc + 0.0028, 0.0), (rc + 0.0024, 0.0045), (rc - 0.0008, 0.003), (0.0132, 0.003)], 24, tampas=(False, False)), que, eixo_y(y), costurado=True, den=0.8)
    # bocal: garganta com entradas de ar, sino aberto com parede
    b0 = 0.692
    C = PONTA - b0
    fora = [(0.0150, 0.0), (0.0215, 0.003), (0.0225, 0.020), (0.0215, 0.032), (0.0235, 0.050), (0.0290, 0.080), (0.0365, 0.110), (0.0435, 0.135), (0.0480, C - 0.003), (0.0485, C)]
    dentro = [(0.0462, C), (0.0415, 0.135), (0.0342, 0.110), (0.0265, 0.080), (0.0205, 0.052), (0.0185, 0.034), (0.0, 0.034)]
    sino = of.torno([(0, 0.0)] + fora + dentro, 28, tampas=(False, False))
    m.add(sino, que, eixo_y(b0), costurado=True, den=1.3)
    for i in range(6):
        a = of.DUAS_PI * i / 6
        d = Vector((math.cos(a), 0, math.sin(a)))
        m.add(of.torno([(0.0052, 0), (0.0052, 0.0012), (0.0036, 0.0012), (0.0034, -0.001), (0, -0.001)], 10, tampas=(False, False)), que, of.alinhar(Vector((0, b0 + 0.014, Z)) + d * 0.0222, d), den=0.7)
    m.add(of.torno([(0.0485, C - 0.010), (0.0505, C - 0.009), (0.0512, C - 0.0045), (0.0505, C), (0.0478, C)], 28, tampas=(False, False)), que, eixo_y(b0), costurado=True)
    # injetor central
    m.add(of.torno([(0.0075, 0.030), (0.0075, 0.052), (0.0055, 0.056), (0.0030, 0.0565), (0.0028, 0.050), (0, 0.050)], 12, tampas=(False, False)), lat, eixo_y(b0), costurado=True, den=0.6)
    # tubo do piloto: sai do corpo por baixo, corre ao lado e termina num copinho apontado para a boca
    xp, zp = 0.030, Z - 0.030
    pil = [(0.012, 0.060, Z - 0.016), (0.022, 0.085, Z - 0.024), (xp, 0.120, zp), (xp, 0.300, zp), (xp, 0.500, zp - 0.002), (xp + 0.004, 0.650, zp - 0.006), (xp + 0.012, 0.740, zp - 0.012), (xp + 0.013, 0.795, zp - 0.012)]
    m.add(of.tubo(of.catmull(pil, 3), of.circulo(0.0042, 8)), lat, costurado=True, den=0.9)
    dp = (Vector(pil[-1]) - Vector(pil[-2])).normalized() + Vector((-0.30, 0, 0.20))
    m.add(of.torno([(0, -0.004), (0.0060, -0.004), (0.0078, 0.002), (0.0088, 0.020), (0.0096, 0.026), (0.0078, 0.026), (0.0066, 0.006), (0, 0.006)], 14, tampas=(False, False)), que, of.alinhar(pil[-1], dp), costurado=True)
    # fio da ignição em espiral frouxa no tubo do piloto
    fio = [(0.018, 0.066, Z - 0.004)]
    for i in range(46):
        u = i / 45
        a = 2 * math.pi * 5 * u
        fio.append((xp + 0.0068 * math.cos(a) + 0.013 * max(u - 0.7, 0) / 0.3, 0.115 + 0.665 * u, zp + 0.0068 * math.sin(a) - 0.012 * max(u - 0.65, 0) / 0.35))
    m.add(of.tubo(fio, of.circulo(0.0015, 5)), bor, costurado=True, den=0.6)
    # braçadeiras do piloto
    for y in (0.175, 0.395, 0.690):
        r = 0.0196 if y != 0.690 else 0.0196
        m.add(of.caixa(0.034, 0.011, 0.0036, 0.0010), ac, Matrix.Translation(Vector((0.021, y, Z - 0.020))) @ of.rot("Y", 45))
        m.add(of.torno([(0.0040, -0.0055), (0.0066, -0.0055), (0.0066, 0.0055), (0.0040, 0.0055)], 10, fechado=True), ac, eixo_y(y, xp, zp - (0.0 if y < 0.6 else 0.008)), costurado=True, den=0.7)
        if y == 0.175:
            m.add(of.torno([(0.0130, -0.0055), (r - 0.003, -0.0055), (r - 0.003, 0.0055), (0.0130, 0.0055)], 16, tampas=(False, False)), ac, eixo_y(y), costurado=True, den=0.7)

    def quente(n):
        y = n.sep(n.pos())[1]
        return n.faixa(n.soma(y, n.vezes(n.m("SUBTRACT", n.ruido(n.pos(), 20, 4), 0.5), 0.10)), 0.50, 0.80)

    def fuligem(n):
        x, y, z = n.sep(n.pos())
        r = n.m("SQRT", n.soma(n.vezes(x, x), n.vezes(n.soma(z, -Z), n.soma(z, -Z))))
        ru = n.vezes(n.m("SUBTRACT", n.ruido(n.pos(), 40, 5), 0.5), 0.05)
        boca = n.faixa(n.soma(y, ru), 0.795, 0.842)
        nx, _, nz = n.sep(n.normal())
        den_ = n.faixa(n.soma(n.vezes(nx, x), n.vezes(nz, n.soma(z, -Z))), 0.0, -0.012)
        return n.vezes(n.maior(boca, n.vezes(den_, n.faixa(y, 0.68, 0.72))), 0.9, n.faixa(r, 0.07, 0.06, 0.4, 1.0))

    return {
        "pecas": [m],
        "mats": {ac: mt.aco(tom=(0.36, 0.36, 0.37), rugo=(0.30, 0.50), sujeira=0.6, raio=0.0015, arr=0.0006),
                 que: mt.aco(tom=(0.46, 0.45, 0.44), rugo=(0.30, 0.52), sujeira=0.45, quente=quente, fuligem=fuligem, raio=0.0012, arr=0.0006),
                 tinta: mt.pintado((0.52, 0.165, 0.015), lascas=0.55, sujeira=0.6, raio=0.002, ferrugem=0.25, arr=0.0010),
                 "RedKnob": mt.pintado((0.30, 0.012, 0.010), lascas=0.45, sujeira=0.5, raio=0.002, ferrugem=0.2, arr=0.0008),
                 bor: mt.borracha(ranhura=0.00035, passo=0.0055), lat: mt.latao(0.75)},
        "ancoras": {"boca_do_bocal": of.godot((0, PONTA, Z)), "raio_da_boca": 0.046, "raio_externo": 0.051, "ponta_do_piloto": of.godot(Vector(pil[-1]) + dp.normalized() * 0.026),
                    "empunhadura_da_frente": of.godot((0, yf + 0.006, Z - 0.09))},
        "ao": 0.03, "angulo": 38.0,
        "camera": {"azim": -20, "elev": 20, "dist": 3.3, "perto": {"alvo": (0.0, 0.70, Z), "dist": 0.62, "elev": 22, "azim": 40}},
    }
