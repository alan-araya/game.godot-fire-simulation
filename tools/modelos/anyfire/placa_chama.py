"""Desenha o pictograma de chama (losango com uma labareda, desenho próprio) usado na faixa amarela
do tambor explosivo: branco = tinta preta. Roda no Python do sistema:

    python tools/modelos/anyfire/placa_chama.py      -> tools/modelos/anyfire/ref/perigo_chama.png
"""
import os

from PIL import Image, ImageDraw, ImageFilter

L = 512
S = 4 * L
im = Image.new("L", (S, S), 0)
d = ImageDraw.Draw(im)


def losango(r, cor):
    c = S / 2
    d.polygon([(c, c - r), (c + r, c), (c, c + r), (c - r, c)], fill=cor)


def bezier(p0, p1, p2, p3, n=40):
    return [tuple((1 - t) ** 3 * a + 3 * (1 - t) ** 2 * t * b + 3 * (1 - t) * t * t * c + t ** 3 * e
                  for a, b, c, e in zip(p0, p1, p2, p3)) for t in [i / n for i in range(n + 1)]]


def curva(segs, cor, esc=1.0, dx=0.0, dy=0.0):
    pts = []
    for s in segs:
        pts += bezier(*s)
    d.polygon([(S / 2 + (x * esc + dx) * S, S / 2 + (y * esc + dy) * S) for x, y in pts], fill=cor)


losango(0.485 * S, 255)
losango(0.445 * S, 0)
# labareda de fora: três línguas (coordenadas relativas ao centro, y para baixo)
curva([((0.00, 0.215), (-0.13, 0.215), (-0.185, 0.115), (-0.150, 0.015)),
       ((-0.150, 0.015), (-0.135, -0.030), (-0.120, -0.045), (-0.128, -0.105)),
       ((-0.128, -0.105), (-0.085, -0.075), (-0.070, -0.045), (-0.066, -0.010)),
       ((-0.066, -0.010), (-0.035, -0.085), (-0.050, -0.165), (0.010, -0.265)),
       ((0.010, -0.265), (0.020, -0.180), (0.085, -0.125), (0.092, -0.040)),
       ((0.092, -0.040), (0.112, -0.065), (0.116, -0.090), (0.112, -0.125)),
       ((0.112, -0.125), (0.175, -0.050), (0.185, 0.030), (0.165, 0.095)),
       ((0.165, 0.095), (0.140, 0.180), (0.080, 0.215), (0.00, 0.215))], 255)
# miolo vazado
curva([((0.005, 0.180), (-0.065, 0.180), (-0.085, 0.115), (-0.052, 0.062)),
       ((-0.052, 0.062), (-0.030, 0.030), (0.000, 0.005), (0.004, -0.055)),
       ((0.004, -0.055), (0.045, -0.010), (0.040, 0.025), (0.052, 0.050)),
       ((0.052, 0.050), (0.090, 0.110), (0.070, 0.180), (0.005, 0.180))], 0)
# chão
d.rounded_rectangle([S * 0.36, S * 0.742, S * 0.64, S * 0.766], radius=S * 0.01, fill=255)
im = im.resize((L, L), Image.LANCZOS).filter(ImageFilter.GaussianBlur(0.6)).convert("RGB")
saida = os.path.join(os.path.dirname(os.path.abspath(__file__)), "ref", "perigo_chama.png")
os.makedirs(os.path.dirname(saida), exist_ok=True)
im.save(saida)
print(saida)
