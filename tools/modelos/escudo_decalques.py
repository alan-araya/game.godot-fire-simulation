"""Decalques do escudo para o TextureCraft (Python 3 + Pillow, sem Blender).

    python tools/modelos/escudo_decalques.py

Lê o brasão gerado no Codex (assets/models/escudo/ref/escudo_emblema.png) e grava, na mesma
pasta, duas imagens do tamanho da frente do escudo (1,62 m × 2,02 m, 1 px = 1 mm, centro da
imagem = centro do escudo):
- escudo_pintura.png: o brasão recortado no campo dentro da borda, com um furo para o umbo e
  a tinta lascada (alfa), para `layer.add.decal` no canal de cor;
- escudo_rebites.png: rebites (calotas brancas sobre fundo transparente) ao longo da borda e em
  volta do umbo, para `layer.add.decal` no canal de altura (viram relevo no mapa de normais).
O contorno repete `meia_largura()` de tools/modelos/escudo.py: mudou lá, mude aqui.
"""

import math
import os
import random

from PIL import Image, ImageChops, ImageDraw, ImageFilter

AQUI = os.path.dirname(os.path.abspath(__file__))
REF = os.path.normpath(os.path.join(AQUI, "..", "..", "assets", "models", "escudo", "ref"))

LARGURA = 1.60
ALTURA = 2.00
Z_OMBRO = 0.29
BORDA_LARG = 0.07
UMBO_RAIO = 0.20

W_M, H_M = 1.62, 2.02  # tamanho do decalque em metros
PX = 1000  # px por metro
W, H = int(W_M * PX), int(H_M * PX)


def meia_largura(z):
    w = LARGURA / 2
    if z >= Z_OMBRO:
        return w
    s = min((Z_OMBRO - z) / (Z_OMBRO + ALTURA / 2), 1.0)
    return w * max(math.cos(s * math.pi / 2), 0.0)


def para_px(y, z):
    return (W / 2 + y * PX, H / 2 - z * PX)


def contorno(recuo, n=300):
    """Contorno recuado `recuo` metros (aproximação: recua na horizontal e no topo)."""
    topo = ALTURA / 2 - recuo
    pts = []
    zs = [topo - (topo + ALTURA / 2) * i / n for i in range(n + 1)]
    for z in zs:
        w = meia_largura(z) - recuo * 1.15
        if w > 0:
            pts.append(para_px(w, z))
    for z in reversed(zs):
        w = meia_largura(z) - recuo * 1.15
        if w > 0:
            pts.append(para_px(-w, z))
    return pts


def lascas(semente):
    """Máscara de tinta lascada: branco = tinta, preto = ferro aparecendo."""
    rnd = random.Random(semente)
    m = Image.new("L", (W, H), 255)
    d = ImageDraw.Draw(m)
    for _ in range(150):
        x, y = rnd.uniform(0, W), rnd.uniform(0, H)
        r = rnd.uniform(2, 11) * (1 + 2 * rnd.random() ** 8)
        pts = []
        for k in range(9):
            a = 2 * math.pi * k / 9
            rr = r * rnd.uniform(0.5, 1.3)
            pts.append((x + rr * math.cos(a), y + rr * 0.7 * math.sin(a)))
        d.polygon(pts, fill=0)
    # riscos finos
    for _ in range(35):
        x, y = rnd.uniform(0, W), rnd.uniform(0, H)
        a = rnd.uniform(0, math.pi)
        L = rnd.uniform(30, 160)
        d.line((x, y, x + L * math.cos(a), y + L * math.sin(a)), fill=0, width=rnd.choice((1, 1, 2)))
    return m.filter(ImageFilter.GaussianBlur(0.8))


def pintura():
    emb = Image.open(os.path.join(REF, "escudo_emblema.png")).convert("RGB")
    # o fundo vermelho do brasão continua no resto do campo
    borda = [emb.getpixel((x, y)) for x in range(0, 1024, 8) for y in (8, 1015)]
    borda += [emb.getpixel((x, y)) for y in range(0, 1024, 8) for x in (8, 1015)]
    vermelho = tuple(sorted(c[i] for c in borda)[len(borda) // 2] for i in range(3))
    canvas = Image.new("RGB", (W, H), vermelho)
    lado = int(1.40 * PX)
    emb = emb.resize((lado, lado), Image.Resampling.LANCZOS)
    canvas.paste(emb, (int(W / 2 - lado / 2), int(H / 2 - lado / 2 - 0.09 * PX)))

    campo = Image.new("L", (W, H), 0)
    d = ImageDraw.Draw(campo)
    d.polygon(contorno(BORDA_LARG + 0.008), fill=255)
    cx, cy = para_px(0, 0)
    r = (UMBO_RAIO + 0.012) * PX
    d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=0)
    campo = campo.filter(ImageFilter.GaussianBlur(1.5))
    alfa = ImageChops.multiply(campo, lascas(11))
    canvas.putalpha(alfa)
    canvas.save(os.path.join(REF, "escudo_pintura.png"))


def rebites():
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    raio = 0.014 * PX

    def rebite(x, y):
        # calota: altura sqrt(1 - r²), em tons de cinza; alfa cobre o disco
        x0, y0 = int(x - raio - 2), int(y - raio - 2)
        for j in range(int(2 * raio) + 5):
            for i in range(int(2 * raio) + 5):
                px, py = x0 + i, y0 + j
                if not (0 <= px < W and 0 <= py < H):
                    continue
                rr = math.hypot(px - x, py - y) / raio
                if rr <= 1.0:
                    h = int(255 * math.sqrt(max(1 - rr * rr, 0.0)))
                    a = int(255 * min(1.0, (1.0 - rr) * 6 + 0.2))
                    img.putpixel((px, py), (h, h, h, a))

    # ao longo da borda, no meio da largura dela, a cada ~11 cm
    pts = contorno(BORDA_LARG / 2, n=600)
    acum = 0.0
    passo = 0.14 * PX
    ult = pts[0]
    rebite(*ult)
    for p in pts[1:]:
        acum += math.dist(p, ult)
        ult = p
        if acum >= passo:
            rebite(*p)
            acum = 0.0
    # anel em volta do umbo
    cx, cy = para_px(0, 0)
    for k in range(14):
        a = 2 * math.pi * k / 14
        rebite(cx + 0.25 * PX * math.cos(a), cy + 0.25 * PX * math.sin(a))
    img.save(os.path.join(REF, "escudo_rebites.png"))


if __name__ == "__main__":
    pintura()
    rebites()
    print("ok", REF)
