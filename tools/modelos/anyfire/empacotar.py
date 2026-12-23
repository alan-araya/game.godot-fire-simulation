"""Junta os passes do bake (PNG) nas três texturas do glTF (JPEG): albedo, normal e ORM
(oclusão em R, rugosidade em G, metal em B). Roda no Python do sistema (Pillow + numpy);
quem chama é `oficina.assar`."""
import os
import sys

import numpy as np
from PIL import Image, ImageFilter

p = sys.argv[1]


def ler(n):
    return Image.open(os.path.join(p, n + ".png")).convert("RGB")


ler("cor").save(os.path.join(p, "albedo.jpg"), quality=90, subsampling=0)
ler("normal").save(os.path.join(p, "normal.jpg"), quality=92, subsampling=0)
rm = np.asarray(ler("rm")).copy()
rm[..., 0] = np.asarray(ler("ao").filter(ImageFilter.GaussianBlur(1.0)))[..., 0]
Image.fromarray(rm).save(os.path.join(p, "orm.jpg"), quality=87, subsampling=0)
