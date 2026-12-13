"""Tira os prints "com e sem" cada etapa do algoritmo e monta as comparações do docs/FISICA.md.

Cada print roda o projeto no preset inferno com uma etapa desligada (ou reduzida) por
argumento de linha de comando, com a exposição fixa para a luz das imagens ser comparável.
As capturas brutas ficam em shots/etapas/ (fora do git); as montagens, em docs/media/etapas/
(<nome>.jpg com rótulos em português, <nome>.en.jpg em inglês).

    python docs/fisica/gerar_comparacoes.py              # captura e monta
    python docs/fisica/gerar_comparacoes.py --sem-captura  # só monta, com as capturas que já existem
"""
import os
import subprocess
import sys

from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
RAW = os.path.join(ROOT, "shots", "etapas")
OUT = os.path.join(ROOT, "docs", "media", "etapas")
GODOT = os.environ.get("GODOT", r"D:\Godot Global\Godot_4.8_Engine\Godot_v4.8-stable_win64_console.exe")

BASE = ["--q=inferno", "--autofire=1", "--hud=0", "--auto-exposure=0", "--quit-after-shot"]
REF_CAM = ["--cam=ref", "--shot-after=9"]
STUDIO = ["--cam=side", "--studio", "--shot-after=12"]

# nome da captura: argumentos que mudam em relação à cena completa
CAPTURAS = {
    "ref": REF_CAM,
    "gas_sl": REF_CAM + ["--maccormack=0"],
    "vel_noconf": REF_CAM + ["--set=confine=0,turbulence=0,subgrid=0"],
    "vel_noproj": REF_CAM + ["--jacobi=2"],
    "luz_off": REF_CAM + ["--look=fire_on_smoke=0,far_on_smoke=0", "--gi=0"],
    "ray_off": REF_CAM + ["--no-volume"],
    "ray_24": REF_CAM + ["--steps=24"],
    "soot_ref": STUDIO,
    "soot_off": STUDIO + ["--set=soot_yield=0"],
}

LARGO = (160, 60, 1600, 870)      # cena inteira, sem a borda vazia da esquerda
FOGO = (560, 180, 1600, 765)      # o jato e a pedra
DETALHE = (900, 300, 1600, 750)   # miolo do impacto, para ver o ruído do raymarch
LADO = (300, 150, 1600, 881)      # câmera lateral com a coluna de fumaça

# arquivo de saída: (captura sem a etapa, rótulos pt/en), (captura com a etapa, rótulos pt/en), recorte
COMPARACOES = {
    "gas-maccormack": (("gas_sl", "semi-Lagrangiano simples", "plain semi-Lagrangian"),
                       ("ref", "com MacCormack", "with MacCormack"), FOGO),
    "gas-fuligem": (("soot_off", "sem fuligem", "no soot"), ("soot_ref", "com fuligem", "with soot"), LADO),
    "vel-vorticidade": (("vel_noconf", "sem vorticidade e turbulência", "no vorticity or turbulence"),
                        ("ref", "com vorticidade e turbulência", "with vorticity and turbulence"), LARGO),
    "vel-pressao": (("vel_noproj", "pressão com 2 iterações", "pressure, 2 iterations"),
                    ("ref", "pressão com 40 iterações", "pressure, 40 iterations"), LARGO),
    "luz-fogo": (("luz_off", "sem a luz do fogo", "no fire light"), ("ref", "com a luz do fogo", "with fire light"), LARGO),
    "raymarch": (("ray_off", "sem o raymarch", "no raymarch"), ("ref", "com o raymarch", "with raymarch"), LARGO),
    "raymarch-passos": (("ray_24", "24 passos por pixel", "24 steps per pixel"),
                        ("ref", "176 passos por pixel", "176 steps per pixel"), DETALHE),
}

PAINEL_W = 960


def capturar():
    os.makedirs(RAW, exist_ok=True)
    for nome, extra in CAPTURAS.items():
        png = os.path.join(RAW, nome + ".png")
        cmd = [GODOT, "--path", ROOT, "--"] + BASE + extra + ["--shot=" + png]
        print("capturando", nome, flush=True)
        with open(os.path.join(RAW, nome + ".txt"), "w", encoding="utf-8") as log:
            subprocess.run(cmd, stdout=log, stderr=subprocess.STDOUT, check=False)
        if not os.path.exists(png):
            sys.exit(f"a captura {nome} não gerou {png}: veja {nome}.txt")


def fonte(tamanho):
    for f in (r"C:\Windows\Fonts\segoeuisb.ttf", r"C:\Windows\Fonts\segoeuib.ttf", "DejaVuSans-Bold.ttf"):
        try:
            return ImageFont.truetype(f, tamanho)
        except OSError:
            pass
    return ImageFont.load_default()


def painel(nome, rotulo, caixa, destaque):
    im = Image.open(os.path.join(RAW, nome + ".png")).convert("RGB").crop(caixa)
    im = im.resize((PAINEL_W, round(PAINEL_W * im.height / im.width)), Image.LANCZOS)
    d = ImageDraw.Draw(im, "RGBA")
    f = fonte(26)
    x0, y0, x1, y1 = d.textbbox((0, 0), rotulo, font=f)
    pad = 10
    d.rounded_rectangle((16, 16, 16 + x1 - x0 + 2 * pad, 16 + y1 - y0 + 2 * pad), 8,
                        fill=(194, 65, 12, 230) if destaque else (20, 16, 14, 200))
    d.text((16 + pad - x0, 16 + pad - y0), rotulo, font=f, fill=(255, 255, 255))
    return im


def montar():
    os.makedirs(OUT, exist_ok=True)
    for arquivo, (sem, com, caixa), idioma in ((a, c, i) for a, c in COMPARACOES.items() for i in (1, 2)):
        a = painel(sem[0], sem[idioma], caixa, False)
        b = painel(com[0], com[idioma], caixa, True)
        gap = 8
        out = Image.new("RGB", (a.width * 2 + gap, a.height), (255, 255, 255))
        out.paste(a, (0, 0))
        out.paste(b, (a.width + gap, 0))
        caminho = os.path.join(OUT, arquivo + (".jpg" if idioma == 1 else ".en.jpg"))
        out.save(caminho, quality=86, optimize=True, progressive=True)
        print(caminho, os.path.getsize(caminho) // 1024, "KB")


if __name__ == "__main__":
    if "--sem-captura" not in sys.argv:
        capturar()
    montar()
