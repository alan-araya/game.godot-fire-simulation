"""Importação das texturas de modelo: comprimidas na memória de vídeo (4 a 8 vezes menores).

Sem isto o Godot as guarda sem compressão até alguém abrir a cena no editor, que então refaz a
importação no meio do trabalho. Rode depois de importar textura nova e importe outra vez:

    python tools/modelos/texturas_import.py addons/anyfire/props assets/models/anyfire
    godot --headless --path . --import
"""
import os
import re
import sys

BASE = {
    "compress/mode": "2",            # memória de vídeo
    "compress/high_quality": "true",  # BPTC: sem os blocos do S3TC nos degradês
    "mipmaps/generate": "true",
    "roughness/mode": "1",           # nada de detectar pelo uso
    "detect_3d/compress_to": "0",
}


def main():
    n = 0
    for folder in sys.argv[1:]:
        for base, _, files in os.walk(folder):
            for f in files:
                if not f.endswith((".jpg.import", ".png.import")):
                    continue
                path = os.path.join(base, f)
                s = old = open(path, encoding="utf-8").read()
                want = dict(BASE)
                normal = "_normal" in f
                want["compress/normal_map"] = "1" if normal else "2"
                if normal:
                    want["compress/high_quality"] = "false"   # RGTC, o formato de normal
                for k, v in want.items():
                    s, hits = re.subn(rf"^{re.escape(k)}=.*$", f"{k}={v}", s, flags=re.M)
                    assert hits == 1, (path, k)
                # sobra do tempo em que o Godot extraía a imagem do GLB
                s = re.sub(r"generator_parameters=\{.*?\}\n", "", s, flags=re.S)
                if s != old:
                    open(path, "w", encoding="utf-8", newline="\n").write(s)
                    n += 1
    print(n, "arquivos")


if __name__ == "__main__":
    main()
