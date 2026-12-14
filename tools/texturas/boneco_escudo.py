"""Texturas do escudo do boneco (madeira com ferro), a partir das referências da tocha.

  assets/textures/boneco/escudo_tabuas.png   seis tábuas verticais com frestas escuras (0,9 m de lado)
  assets/textures/boneco/escudo_ferro.png    ferro forjado (repete a cada 0,5 m)
  assets/textures/boneco/escudo_*_orm.png    oclusão, rugosidade e metal constantes

python tools/texturas/boneco_escudo.py
"""
import random
from pathlib import Path

from PIL import Image, ImageDraw, ImageEnhance, ImageFilter

RAIZ = Path(__file__).resolve().parents[2]
SAIDA = RAIZ / "assets/textures/boneco"
MADEIRA = RAIZ / "assets/models/tocha/ref/madeira_cabo.png"
FERRO = RAIZ / "assets/models/tocha/ref/ferro_forjado.png"
TAM = 1024
TABUAS = 6


def tabuas() -> Image.Image:
    rnd = random.Random(7)
    fonte = Image.open(MADEIRA).convert("RGB")
    out = Image.new("RGB", (TAM, TAM))
    largura = TAM // TABUAS
    for i in range(TABUAS):
        # cada tábua é um recorte diferente da madeira, com brilho e tom próprios
        x0 = rnd.randint(0, fonte.width - largura)
        y0 = rnd.randint(0, fonte.height - TAM // 2)
        tabua = fonte.crop((x0, y0, x0 + largura, y0 + TAM // 2)).resize((largura, TAM))
        tabua = ImageEnhance.Brightness(tabua).enhance(0.8 + rnd.random() * 0.35)
        tabua = ImageEnhance.Color(tabua).enhance(0.85 + rnd.random() * 0.3)
        out.paste(tabua, (i * largura, 0))
    d = ImageDraw.Draw(out)
    for i in range(TABUAS + 1):
        x = i * largura
        d.rectangle((x - 3, 0, x + 3, TAM), fill=(22, 14, 8))
    # pregos das cintas (duas fileiras, onde passam as cintas de ferro)
    for y in (TAM * 0.28, TAM * 0.72):
        for i in range(TABUAS):
            cx = i * largura + largura / 2
            d.ellipse((cx - 7, y - 7, cx + 7, y + 7), fill=(40, 38, 36))
    return out.filter(ImageFilter.SMOOTH)


def constante(cor) -> Image.Image:
    return Image.new("RGB", (64, 64), cor)


def main() -> None:
    SAIDA.mkdir(parents=True, exist_ok=True)
    tabuas().save(SAIDA / "escudo_tabuas.png")
    Image.open(FERRO).convert("RGB").resize((TAM, TAM)).save(SAIDA / "escudo_ferro.png")
    constante((255, 222, 0)).save(SAIDA / "escudo_tabuas_orm.png")
    constante((255, 140, 215)).save(SAIDA / "escudo_ferro_orm.png")
    print("ok:", SAIDA)


if __name__ == "__main__":
    main()
