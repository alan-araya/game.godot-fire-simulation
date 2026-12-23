"""Motor de foguete em bancada de teste horizontal (desenho genérico): sino de 0,35 m de raio na
saída apontado para +X, câmara, coletores, turbobomba, tubulação e cavalete de aço aparafusado.
Eixo a 1,1 m do chão; a origem é o centro da base do cavalete, no chão."""

import math

from mathutils import Matrix, Vector

import materiais as mt
import oficina as of

Z = 1.10
X_SAIDA, X_GARG = 0.62, -0.06
R_SAIDA, R_GARG = 0.350, 0.088


def raio_sino(x):
    t = (x - X_GARG) / (X_SAIDA - X_GARG)
    return R_GARG + (R_SAIDA - R_GARG) * (1 - (1 - t) ** 1.9) * (0.94 + 0.06 * t)


def eixo_x(x, y=0.0, z=Z):
    """Leva o z local para +X."""
    return Matrix(((0, 0, 1, x), (1, 0, 0, y), (0, 1, 0, z), (0, 0, 0, 1)))


def viga_i(h, b, tw=0.010, tf=0.013):
    b, h, w = b / 2, h / 2, tw / 2
    return [(-b, -h), (b, -h), (b, -h + tf), (w, -h + tf), (w, h - tf), (b, h - tf), (b, h), (-b, h), (-b, h - tf), (-w, h - tf), (-w, -h + tf), (-b, -h + tf)]


def construir():
    e = of.Malha("Engine")
    s = of.Malha("TestStand")
    sino, aco, cobre, tin, sup = "BellSteel", "EngineSteel", "Copper", "StandPaint", "StandSteel"
    # sino com espessura: por fora da saída até a garganta, câmara e domo, e de volta por dentro
    xs = [X_GARG + (X_SAIDA - X_GARG) * (i / 11) ** 1.15 for i in range(12)]
    fora = [(raio_sino(x) + 0.0065, x) for x in xs]
    dentro = [(raio_sino(x), x) for x in reversed(xs[::2] + [xs[-1]])]
    conv = [(0.094, -0.085), (0.112, -0.120), (0.132, -0.155), (0.140, -0.185), (0.140, -0.300)]
    m_sino = [(r + 0.012, x) for r, x in reversed(conv)] + fora + [(R_SAIDA + 0.004, X_SAIDA + 0.003)] + dentro + [(r, x) for r, x in conv] + [(0.0, -0.300)]
    e.add(of.torno(m_sino, 44, tampas=(True, False)), sino, eixo_x(0), costurado=True, den=1.35)
    # cintas de reforço
    for x in (0.10, 0.235, 0.375, 0.505):
        r = raio_sino(x) + 0.004
        e.add(of.torno([(r, x - 0.008), (r + 0.014, x - 0.006), (r + 0.014, x + 0.006), (r + 0.004, x + 0.008)], 32, tampas=(False, False)), aco, eixo_x(0), costurado=True, den=0.6)
    r = R_SAIDA + 0.0045
    e.add(of.torno([(r - 0.004, X_SAIDA - 0.024), (r + 0.012, X_SAIDA - 0.022), (r + 0.015, X_SAIDA - 0.010), (r + 0.012, X_SAIDA + 0.002), (r - 0.002, X_SAIDA + 0.005)], 44, tampas=(False, False)), aco, eixo_x(0), costurado=True, den=0.8)

    # coletores em anel (tubos)
    def anel(x, R, r, mat, n=30, lados=8, den=0.8):
        pts = [Vector((x, R * math.cos(of.DUAS_PI * i / n), Z + R * math.sin(of.DUAS_PI * i / n))) for i in range(n)]
        e.add(of.tubo(pts, of.circulo(r, lados), fechado=True, cima=(1, 0, 0)), mat, costurado=True, den=den)
    anel(0.305, raio_sino(0.305) + 0.028, 0.026, aco)
    anel(-0.060, 0.128, 0.022, cobre, n=24)
    # câmara: cintas, flange de parafusos e domo do injetor
    for x in (-0.205, -0.245):
        e.add(of.torno([(0.150, x - 0.007), (0.163, x - 0.006), (0.163, x + 0.006), (0.150, x + 0.007)], 36, tampas=(False, False)), aco, eixo_x(0), costurado=True, den=0.7)
    e.add(of.torno([(0.150, -0.322), (0.192, -0.322), (0.195, -0.318), (0.195, -0.284), (0.192, -0.280), (0.150, -0.280)], 32, tampas=(False, False)), aco, eixo_x(0), costurado=True)
    e.add(of.torno([(0, -0.452), (0.060, -0.449), (0.062, -0.440), (0.100, -0.432), (0.138, -0.408), (0.160, -0.370), (0.168, -0.322)], 28, tampas=(False, False)), aco, eixo_x(0), costurado=True)
    for i in range(12):
        a = of.DUAS_PI * i / 12
        d = Vector((0, math.cos(a), math.sin(a)))
        e.add(of.parafuso(0.0105, 0.010), aco, of.alinhar(Vector((-0.280, 0, Z)) + d * 0.179, (1, 0, 0), a), den=0.5)
    # turbobomba do lado -Y (lado da câmera): dois caracóis num eixo, com pés
    yb, zb = -0.315, Z + 0.085
    e.add(of.torno([(0, -0.415), (0.034, -0.413), (0.040, -0.405), (0.040, -0.365), (0.074, -0.352), (0.092, -0.330), (0.092, -0.292), (0.074, -0.270), (0.046, -0.258), (0.046, -0.190), (0.066, -0.180), (0.078, -0.160),
                    (0.078, -0.128), (0.066, -0.108), (0.036, -0.098), (0.036, -0.070), (0.030, -0.062), (0, -0.062)], 22, tampas=(False, False)), aco, eixo_x(0, yb, zb), costurado=True)
    for x in (-0.225, -0.240):
        e.add(of.torno([(0.046, x - 0.005), (0.062, x - 0.005), (0.062, x + 0.005), (0.046, x + 0.005)], 24, tampas=(False, False)), aco, eixo_x(0, yb, zb), costurado=True, den=0.6)
    for i in range(8):
        a = of.DUAS_PI * i / 8
        e.add(of.parafuso(0.006, 0.006), aco, of.alinhar((-0.220, yb + 0.054 * math.cos(a), zb + 0.054 * math.sin(a)), (1, 0, 0)), den=0.5)

    # tubulação: linhas de combustível e oxidante, dreno e sensores
    def cano(pts, r, mat, n=3, lados=8, den=0.8):
        c = of.catmull(pts, n)
        e.add(of.tubo(c, of.circulo(r, lados)), mat, costurado=True, den=den)
        return c

    def uniao(p, d, r, den=0.6):
        e.add(of.torno([(r, -0.014), (r * 1.42, -0.014), (r * 1.5, -0.010), (r * 1.5, 0.010), (r * 1.42, 0.014), (r, 0.014)], 6, tampas=(False, False)), cobre, of.alinhar(p, d), costurado=True, den=den)
    # bomba → coletor do sino
    cano([(-0.145, yb, zb - 0.070), (-0.130, yb - 0.010, zb - 0.150), (-0.040, yb - 0.030, zb - 0.215), (0.120, yb - 0.030, zb - 0.225), (0.245, yb + 0.005, zb - 0.200), (0.300, -0.262, Z - 0.110)], 0.0215, aco)
    uniao((0.030, yb - 0.0305, zb - 0.222), (1, 0, -0.06), 0.0215)
    # bomba → domo
    cano([(-0.310, yb, zb + 0.080), (-0.330, yb + 0.010, zb + 0.150), (-0.420, yb + 0.090, zb + 0.160), (-0.470, -0.130, Z + 0.130), (-0.455, -0.050, Z + 0.040), (-0.435, 0.0, Z)], 0.0245, aco)
    uniao((-0.375, yb + 0.046, zb + 0.163), (-1, 0.9, 0.05), 0.0245)
    # linha fina de cobre do coletor da garganta ao domo, por cima
    cano([(-0.060, 0.045, Z + 0.140), (-0.075, 0.050, Z + 0.215), (-0.180, 0.060, Z + 0.235), (-0.330, 0.060, Z + 0.225), (-0.385, 0.050, Z + 0.180), (-0.395, 0.040, Z + 0.125)], 0.0105, cobre, lados=8)
    uniao((-0.180, 0.060, Z + 0.235), (-1, 0.03, 0.0), 0.0105)
    # alimentação que entra pela bancada
    cano([(-0.415, yb, zb), (-0.500, yb, zb), (-0.560, yb, zb - 0.05), (-0.575, yb, zb - 0.20), (-0.575, yb, 0.42), (-0.575, yb + 0.03, 0.24)], 0.030, sup, n=3)
    uniao((-0.575, yb, 0.72), (0, 0, 1), 0.030)
    e.add(of.torno([(0.030, 0.0), (0.062, 0.001), (0.064, 0.004), (0.064, 0.016), (0.062, 0.019), (0.030, 0.020)], 20, tampas=(True, True)), sup, of.alinhar((-0.575, yb + 0.030, 0.232), (0, 0.10, -1)), costurado=True, den=0.6)
    # dois fios de sensor
    for k, (y, z) in enumerate(((0.10, 0.165), (0.135, 0.13))):
        cano([(-0.225, y * 0.95, Z + z * 0.75), (-0.215, y * 1.3, Z + z * 1.25), (-0.330, y * 1.7, Z + z * 1.25), (-0.500, y * 1.75, Z + z), (-0.585, y * 1.75, Z + z * 0.9)], 0.0042, sup, n=3, lados=4, den=0.5)

    # ---- cavalete ----
    chanfro = 0.004
    # placa de empuxo com nervuras
    s.add(of.caixa(0.032, 0.560, 0.560, chanfro), tin, of.mover(-0.640, 0, Z))
    s.add(of.torno([(0.0, -0.625), (0.120, -0.625), (0.120, -0.598), (0.075, -0.590), (0.066, -0.560), (0.066, -0.448), (0, -0.448)], 26, tampas=(False, False)), sup, eixo_x(0), costurado=True)
    for i in range(8):
        a = of.DUAS_PI * (i + 0.5) / 8
        s.add(of.parafuso(0.013, 0.012), sup, of.alinhar((-0.598, 0.098 * math.cos(a), Z + 0.098 * math.sin(a)), (1, 0, 0), a), den=0.5)
    for y in (-0.235, 0.235):
        for z in (-0.235, 0.235):
            s.add(of.parafuso(0.016, 0.014), sup, of.alinhar((-0.624, y, Z + z), (1, 0, 0), 0.3), den=0.5)
    # duas longarinas no chão, travessas e colunas em viga I
    for y in (-0.300, 0.300):
        s.add(of.tubo([(-0.760, y, 0.082), (-0.2, y, 0.082), (0.400, y, 0.082)], viga_i(0.120, 0.095), cima=(0, 0, 1)), tin, costurado=True)
        for x in (-0.700, 0.340):
            s.add(of.caixa(0.170, 0.190, 0.022, chanfro), sup, of.mover(x, y, 0.011))
            for dx, dy in ((-0.062, -0.074), (0.062, -0.074), (-0.062, 0.074), (0.062, 0.074)):
                s.add(of.parafuso(0.012, 0.012), sup, of.mover(x + dx, y + dy, 0.021), den=0.5)
        # coluna de trás e escora em diagonal
        s.add(of.tubo([(-0.700, y, 0.142), (-0.700, y, 0.80), (-0.700, y, 1.370)], viga_i(0.100, 0.080), cima=(1, 0, 0)), tin, costurado=True)
        s.add(of.tubo([(0.090, y, 0.150), (-0.28, y, 0.50), (-0.655, y, 0.860)], of.retangulo(0.055, 0.055, 0.006), cima=(0, 1, 0)), tin, costurado=True)
        s.add(of.caixa(0.150, 0.012, 0.120, 0.003), sup, of.mover(-0.625, y * 1.0 + math.copysign(0.032, y), 0.850) @ of.rot("Y", 0))
        s.add(of.caixa(0.160, 0.012, 0.090, 0.003), sup, of.mover(0.075, y + math.copysign(0.032, y), 0.180))
        for x, z in ((-0.660, 0.880), (-0.590, 0.820), (0.030, 0.195), (0.120, 0.165)):
            s.add(of.parafuso(0.011, 0.010), sup, of.alinhar((x, y + math.copysign(0.038, y), z), (0, math.copysign(1, y), 0)), den=0.5)
    for x, z in ((-0.700, 0.082), (0.300, 0.082), (-0.700, 1.330), (-0.700, 0.800)):
        s.add(of.tubo([(x, -0.262, z), (x, 0.262, z)], viga_i(0.095, 0.070), cima=(0, 0, 1)), tin, costurado=True, den=0.8)
    # berço da frente: dois montantes e um arco que abraça a câmara logo atrás do sino
    xb = -0.150
    for y in (-0.205, 0.205):
        s.add(of.tubo([(xb, y * 1.30, 0.405), (xb, y * 1.02, Z - 0.02)], of.retangulo(0.050, 0.040, 0.005), cima=(1, 0, 0)), tin, costurado=True)
        s.add(of.caixa(0.075, 0.012, 0.085, 0.003), sup, of.mover(xb, y * 1.02, Z + 0.004))
        s.add(of.parafuso(0.012, 0.011), sup, of.alinhar((xb, y * 1.02 + math.copysign(0.006, y), Z + 0.012), (0, math.copysign(1, y), 0)), den=0.5)
    s.add(of.tubo(of.arco((xb, 0, Z), 0.180, math.pi, of.DUAS_PI, 18, (0, 1, 0), (0, 0, 1)), of.retangulo(0.020, 0.046, 0.004), cima=(1, 0, 0), torcao=lambda f: math.pi / 2), sup, costurado=True)
    s.add(of.tubo([(xb, -0.290, 0.385), (xb, 0.290, 0.385)], viga_i(0.070, 0.060), cima=(0, 0, 1)), tin, costurado=True, den=0.8)
    for y in (-0.300, 0.300):
        s.add(of.tubo([(xb, y, 0.142), (xb, y, 0.420)], of.retangulo(0.055, 0.050, 0.005), cima=(1, 0, 0)), tin, costurado=True, den=0.8)

    def dist_eixo(n):
        x, y, z = n.sep(n.pos())
        dz = n.soma(z, -Z)
        return n.m("SQRT", n.soma(n.vezes(y, y), n.vezes(dz, dz))), n.m("ARCTAN2", dz, y), x, y, dz

    def quente(n):
        _, _, x, _, _ = dist_eixo(n)
        ru = n.vezes(n.m("SUBTRACT", n.ruido(n.pos(), 5, 5), 0.5), 0.22)
        return n.maior(n.faixa(n.soma(x, ru), 0.05, -0.12), n.faixa(n.soma(x, ru), 0.34, 0.70, 0.0, 0.62))

    def fuligem_sino(n):
        r, a, x, y, dz = dist_eixo(n)
        _, ny, nz = n.sep(n.normal())
        dentro = n.faixa(n.soma(n.vezes(ny, y), n.vezes(nz, dz)), 0.0, -0.03)
        ris = n.ruido(n.junta(n.vezes(a, 7.0), n.vezes(x, 1.3), 0.0), 3.0, 5, 0.6)
        i = n.vezes(dentro, n.faixa(ris, 0.25, 0.70, 0.45, 0.97))
        b = n.vezes(n.faixa(n.soma(x, n.vezes(n.m("SUBTRACT", ris, 0.5), 0.18)), 0.53, 0.64), 0.75)
        return n.maior(i, b)

    def aco_sino(n):
        cor, rug, metal, alt = mt.aco(tom=(0.47, 0.455, 0.44), rugo=(0.28, 0.46), sujeira=0.35, risco=0.4, quente=quente, fuligem=fuligem_sino, raio=0.003, arr=0.0015)(n)
        r, a, x, y, dz = dist_eixo(n)
        # tubos de refrigeração soldados lado a lado ao longo do sino
        t = n.m("ABSOLUTE", n.m("SINE", n.vezes(a, 42.0)))
        faz = n.faixa(x, X_GARG - 0.02, X_GARG + 0.05)
        cor = n.cor(cor, n.faixa(t, 0.0, 0.55, 0.42, 1.0), n.vezes(faz, 0.85), "MULTIPLY")
        return cor, rug, metal, n.soma(alt, n.vezes(n.m("SQRT", t), faz, n.vezes(r, 0.020)))

    return {
        "pecas": [e, s],
        "mats": {sino: aco_sino, aco: mt.aco(tom=(0.40, 0.40, 0.41), rugo=(0.28, 0.48), sujeira=0.55, raio=0.003, arr=0.0015),
                 cobre: mt.aco(tom=(0.62, 0.30, 0.16), rugo=(0.25, 0.45), sujeira=0.6, risco=0.5, raio=0.002, arr=0.001),
                 tin: mt.pintado((0.40, 0.235, 0.022), lascas=0.42, sujeira=0.75, raio=0.006, brilho=0.42, ferrugem=0.6, arr=0.003),
                 sup: mt.aco(tom=(0.27, 0.27, 0.28), rugo=(0.38, 0.58), sujeira=0.7, risco=0.6, raio=0.003, arr=0.002)},
        "ancoras": {"centro_da_saida": of.godot((X_SAIDA, 0, Z)), "raio_da_saida": R_SAIDA, "garganta": of.godot((X_GARG, 0, Z)), "raio_da_garganta": R_GARG},
        "ao": 0.12, "angulo": 38.0, "margem": 0.002,
        "camera": {"azim": -48, "elev": 16, "dist": 3.3, "perto": {"alvo": (0.0, 0, Z), "dist": 2.4, "elev": 18, "azim": -70}},
    }
