"""Monta docs/media/anyfire-prefabs.jpg: um quadro por prefab do addon, com o nome do arquivo.

As fotos saem da galeria (uma por item) e das cenas da bola de fogo e da explosão:
    bash tools/cenas/folha_prefabs.sh
"""
import sys

from PIL import Image, ImageDraw, ImageFont

# foto, prefab, centro do corte (x, y) e largura, em fração da largura/altura da foto
QUADROS = [
    ("Vela", "candles", 0.5, 0.56, 0.42),
    ("Tocha", "hand_torch", 0.51, 0.52, 0.5),
    ("Fogueira", "campfire", 0.49, 0.44, 0.52),
    ("Braseiro", "brazier", 0.5, 0.5, 0.56),
    ("Tambor", "fire_barrel", 0.5, 0.48, 0.56),
    ("Arcano", "crystal_brazier", 0.49, 0.62, 0.44),
    ("Fogareiro", "gas_burner", 0.5, 0.56, 0.5),
    ("FogoRasteiro", "ground_fire", 0.52, 0.5, 0.56),
    ("LancaChamas", "flamethrower", 0.47, 0.5, 0.82),
    ("Foguete", "rocket_nozzle", 0.4, 0.5, 0.84),
    ("Fumaca", "smoke_column", 0.49, 0.5, 0.56),
    ("bola", "fireball", 0.3, 0.45, 0.62),
    ("explosao", "explosion", 0.52, 0.42, 0.72),
    ("Barril", "explosive_barrel", 0.5, 0.5, 0.62),
]
W, H, LETRA, VAO = 312, 234, 40, 8
COLUNAS = 5

pasta = sys.argv[1] if len(sys.argv) > 1 else "shots/pref"
fonte = ImageFont.truetype("C:/Windows/Fonts/seguisb.ttf", 21)
menor = ImageFont.truetype("C:/Windows/Fonts/segoeui.ttf", 19)
linhas = -(-(len(QUADROS) + 1) // COLUNAS)
folha = Image.new("RGB", (COLUNAS * (W + VAO) - VAO, linhas * (H + LETRA + VAO) - VAO), (13, 11, 10))
d = ImageDraw.Draw(folha)
for k, (foto, nome, x, y, z) in enumerate(QUADROS):
    im = Image.open(f"{pasta}/{foto}.png").convert("RGB")
    w, h = im.size
    cw = w * z
    ch = cw * H / W
    if ch > h:
        cw, ch = cw * h / ch, h
    l = min(max(w * x - cw / 2, 0), w - cw)
    t = min(max(h * y - ch / 2, 0), h - ch)
    q = im.crop((round(l), round(t), round(l + cw), round(t + ch))).resize((W, H), Image.LANCZOS)
    px, py = (k % COLUNAS) * (W + VAO), (k // COLUNAS) * (H + LETRA + VAO)
    folha.paste(q, (px, py))
    d.text((px + W / 2, py + H + LETRA / 2 - 1), nome + ".tscn", font=fonte, fill=(245, 236, 224), anchor="mm")
k = len(QUADROS)
px, py = (k % COLUNAS) * (W + VAO), (k // COLUNAS) * (H + LETRA + VAO)
d.rectangle((px, py, px + W - 1, py + H - 1), outline=(255, 146, 51), width=2)
d.text((px + W / 2, py + H / 2 - 18), "+ your own", font=ImageFont.truetype("C:/Windows/Fonts/seguisb.ttf", 30), fill=(255, 146, 51), anchor="mm")
d.text((px + W / 2, py + H / 2 + 22), "duplicate a profile .tres", font=menor, fill=(214, 200, 186), anchor="mm")
folha.save("docs/media/anyfire-prefabs.jpg", quality=88)
print(folha.size)
