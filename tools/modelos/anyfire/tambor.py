"""Partes comuns dos tambores de aço de 0,88 m × 0,29 m: perfil da parede com os dois frisos,
amassados, tampas e a pintura vermelha com a faixa amarela de perigo."""

import math
import os

from mathutils import Vector

import materiais as mt
import oficina as of

H, R = 0.88, 0.2865        # a borda cravada chega a 0,29
FRISOS = (0.300, 0.580)
FAIXA = (0.352, 0.528)     # faixa amarela, entre os frisos
PLACA = os.path.join(of.AQUI, "ref", "perigo_chama.png")


def raio_parede(z):
    """Raio da parede com os dois frisos de rolagem (salientes 6 mm) e as nervuras finas."""
    r = R - 0.0050
    for f in FRISOS:
        r += 0.0085 * math.exp(-((z - f) / 0.0095) ** 2)
    for f in (0.125, 0.150, 0.735, 0.760):
        r += 0.0022 * math.exp(-((z - f) / 0.0065) ** 2)
    return r


AMASSOS = [(0.9, 0.44, 0.30, 0.075, 0.017), (3.4, 0.70, 0.36, 0.070, 0.014), (4.9, 0.20, 0.42, 0.080, 0.013), (2.2, 0.17, 0.28, 0.055, 0.010)]


def amassar(p, forca=1.0, amassos=AMASSOS):
    """Amassados: covas suaves para dentro mais uma ondulação larga da chapa."""
    r = math.hypot(p[0], p[1])
    if r < 1e-4:
        return p
    a = math.atan2(p[1], p[0])
    d = 0.0
    for ang, z, larg, alt, prof in amassos:
        da = (a - ang + math.pi) % of.DUAS_PI - math.pi
        q = math.sqrt((da / larg) ** 2 + ((p[2] - z) / alt) ** 2)
        d -= prof * max(1 - q, 0.0) ** 1.4
        d += prof * 0.16 * math.exp(-((q - 1.05) / 0.22) ** 2)
    d += 0.0020 * of.ruido((math.cos(a) * 1.5, math.sin(a) * 1.5, p[2] * 3.5), 1.0, 11)
    k = (r + d * forca * of.sstep(0.6 * R, 0.92 * R, r)) / r
    return Vector((p[0] * k, p[1] * k, p[2]))


def zs_parede(passo_liso=0.040):
    """Alturas da parede: mais densas nos frisos e nas nervuras."""
    zs = set()
    for f in FRISOS:
        zs.update(f + d for d in (-0.022, -0.013, -0.007, 0.0, 0.007, 0.013, 0.022))
    for f in (0.125, 0.150, 0.735, 0.760):
        zs.update(f + d for d in (-0.008, 0.0, 0.008))
    z = 0.030
    while z < H - 0.028:
        if all(abs(z - q) > passo_liso * 0.45 for q in zs):
            zs.add(round(z, 4))
        z += passo_liso
    zs.update((0.022, H - 0.022))
    return sorted(zs)


def tinta_vermelha(n):
    """Vermelho com a faixa amarela: filetes em diagonal preta e três placas com a chama."""
    x, y, z = n.sep(n.lp0())
    ang = n.m("ARCTAN2", y, x)
    cor = n.cor((0.36, 0.018, 0.012), (0.27, 0.012, 0.009), n.faixa(n.ruido(n.lp0(), 5, 4), 0.3, 0.7))
    onda = n.vezes(n.m("SUBTRACT", n.ruido(n.lp0(), 60, 3), 0.5), 0.004)
    zz = n.soma(z, onda)
    na = n.vezes(n.m("GREATER_THAN", zz, FAIXA[0]), n.m("LESS_THAN", zz, FAIXA[1]))
    cor = n.cor(cor, (0.66, 0.37, 0.018), na)
    # filetes de 2 cm em cima e embaixo, com listras a 45°
    li = n.m("GREATER_THAN", n.m("FRACT", n.vezes(n.soma(n.vezes(ang, R), z), 1.0 / 0.0451)), 0.5)
    fil = n.maior(n.vezes(n.m("GREATER_THAN", zz, FAIXA[0]), n.m("LESS_THAN", zz, FAIXA[0] + 0.020)),
                  n.vezes(n.m("GREATER_THAN", zz, FAIXA[1] - 0.020), n.m("LESS_THAN", zz, FAIXA[1])))
    cor = n.cor(cor, (0.016, 0.015, 0.014), n.vezes(fil, li))
    # placas: o ângulo se repete a cada 120°, a imagem cobre 12,4 cm
    lado = 0.124
    u = n.m("FRACT", n.soma(n.vezes(ang, 3.0 / of.DUAS_PI), 0.25))
    ux = n.soma(n.vezes(n.soma(u, -0.5), of.DUAS_PI * R / 3.0 / lado), 0.5)
    vy = n.soma(n.vezes(n.soma(z, -(FAIXA[0] + FAIXA[1]) / 2), 1.0 / lado), 0.5)
    uv = n.junta(ux, vy, 0.0)
    dentro = n.vezes(n.m("GREATER_THAN", ux, 0.0), n.m("LESS_THAN", ux, 1.0), n.m("GREATER_THAN", vy, 0.0), n.m("LESS_THAN", vy, 1.0))
    alfa = n.foto(PLACA, uv, 1.0, caixa=False, nao_cor=True, saida="Color", ext="EXTEND")
    cor = n.cor(cor, (0.012, 0.011, 0.010), n.vezes(n.cinza(alfa), dentro))
    return cor


def aco_vermelho(lascas=0.55, fuligem=None, raio=0.006):
    return mt.pintado(tinta_vermelha, lascas=lascas, sujeira=0.6, raio=raio, brilho=0.36, fuligem=fuligem, ferrugem=0.65, arr=0.0018)
