"""Trama de pano com piche sem as franjas, para a ponta da tocha (Pillow).

Rodar: python tools/modelos/tocha_pano.py

A textura do Codex (assets/models/tocha/ref/pano_piche.png) tem faixas horizontais com
franjas de fibra entre elas. Na ponta, as faixas são da geometria (espiral) e as fibras vêm
de uma máscara nas bordas delas; as franjas da imagem cruzariam as faixas da malha. Aqui
tiramos uma faixa limpa do meio da imagem (linhas 660 a 800, sem franja), espelhamos na
vertical para fechar sem emenda e empilhamos até formar um quadrado: ref/pano_trama.png.
A imagem já fecha na horizontal.
"""

import os

from PIL import Image, ImageOps

AQUI = os.path.dirname(os.path.abspath(__file__))
REF = os.path.normpath(os.path.join(AQUI, "..", "..", "assets", "models", "tocha", "ref"))

src = Image.open(os.path.join(REF, "pano_piche.png")).convert("RGB")
w, _ = src.size
faixa = src.crop((0, 660, w, 800))
par = Image.new("RGB", (w, faixa.height * 2))
par.paste(faixa, (0, 0))
par.paste(ImageOps.flip(faixa), (0, faixa.height))
n = 4
pilha = Image.new("RGB", (w, par.height * n))
for i in range(n):
    pilha.paste(par, (0, par.height * i))
pilha.resize((w, w), Image.LANCZOS).save(os.path.join(REF, "pano_trama.png"))
print("ok", os.path.join(REF, "pano_trama.png"))
