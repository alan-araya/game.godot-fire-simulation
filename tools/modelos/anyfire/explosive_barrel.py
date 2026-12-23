"""Tambor explosivo: tambor de aço fechado (0,88 × 0,29 m), vermelho lascado, com faixa amarela de
perigo e pictograma de chama (sem texto nem marca). Origem no centro da base."""

import math


import oficina as of
import tambor as tb


def construir():
    m = of.Malha("Barrel")
    n = 52
    H, R = tb.H, tb.R
    # um torno só: fundo rebaixado, borda cravada, parede com frisos, borda e tampa rebaixada
    perfil = [(0, 0.016), (R - 0.030, 0.016), (R - 0.014, 0.012), (R - 0.0085, 0.003), (R - 0.004, 0.0), (R + 0.0015, 0.0012), (R + 0.0035, 0.006), (R + 0.0020, 0.014), (R - 0.0045, 0.0185)]
    perfil += [(tb.raio_parede(z), z) for z in tb.zs_parede()]
    perfil += [(R - 0.0045, H - 0.0185), (R + 0.0020, H - 0.014), (R + 0.0035, H - 0.006), (R + 0.0015, H - 0.0012), (R - 0.004, H), (R - 0.0085, H - 0.003), (R - 0.014, H - 0.012),
               (R - 0.030, H - 0.0165), (R * 0.72, H - 0.0165), (R * 0.69, H - 0.0130), (R * 0.42, H - 0.0130), (R * 0.39, H - 0.0165), (0, H - 0.0165)]
    m.add(of.torno(perfil, n, tampas=(False, False)), "BarrelSteel", costurado=True, fn=lambda p, l: tb.amassar(p))
    # bocais da tampa: bujão grande e respiro
    for a, d, r, h in ((0.9, 0.193, 0.034, 0.0125), (0.9 + math.pi, 0.198, 0.019, 0.0105)):
        c = of.mover(d * math.cos(a), d * math.sin(a), H - 0.0172)
        m.add(of.torno([(r * 1.32, 0), (r * 1.28, 0.0035), (r * 1.06, 0.0045), (r * 1.02, h), (r * 0.90, h + 0.0012), (r * 0.72, h + 0.0004), (r * 0.70, h - 0.0045), (0, h - 0.0045)], 20, tampas=(False, False)),
              "BarrelSteel", c, costurado=True, den=0.8, fn=None)
        m.add(of.caixa(r * 1.36, r * 0.24, 0.0065, 0.0012), "BarrelSteel", c @ of.mover(0, 0, h - 0.002) @ of.rot("Z", 35), den=0.6)
    return {
        "pecas": [m],
        "mats": {"BarrelSteel": tb.aco_vermelho(0.64)},
        "ancoras": {"centro": of.godot((0, 0, H / 2)), "bujao": of.godot((0.193 * math.cos(0.9), 0.193 * math.sin(0.9), H - 0.005)), "raio": 0.29, "altura": H},
        "ao": 0.08, "angulo": 38.0,
        "camera": {"azim": -90, "elev": 22, "dist": 3.7, "perto": {"alvo": (0, -0.1, 0.62), "dist": 1.05, "elev": 26, "azim": -70}},
    }


