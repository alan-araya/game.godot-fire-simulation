"""Imagens das partículas da explosão do AnyFire, feitas por conta (numpy), sem nenhuma foto:

  puffs.png       16 tufos de fumaça (4 x 4), calculados em volume
  scorch.png      marca de queimado no chão: R fuligem, G o que ainda brilha logo depois

Uso: python tools/anyfire/sprites.py [puffs] [scorch]     (sem nada: todas)

Cada tufo é um monte de esferas (uma grande, outras na casca dela, outras na casca dessas), o que dá
o contorno de couve-flor da fumaça grossa, com o contorno desmanchado por ruído. O volume é iluminado por
quatro lados e pela frente, e a imagem guarda como a luz entra, não uma cor pronta:

  R  luz que vem da direita menos a que vem da esquerda   (0.5 = igual)
  G  luz que vem de cima menos a que vem de baixo         (0.5 = igual)
  B  luz que vem da frente (de quem olha): menos nas dobras e nas encostas dos gomos
  A  quanto o tufo tapa

Assim o shader ilumina o tufo pelo lado certo com qualquer sol ou chama.
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image

OUT = Path(__file__).resolve().parents[2] / "addons/anyfire/props"


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def noise(shape, cells, rng, octaves=4, gain=0.55):
    """Ruído suave que se repete nas bordas, 0..1, por soma de malhas aleatórias (n dimensões).
    cells: malhas por lado, ou uma lista com as de cada eixo."""
    cells = [cells] * len(shape) if isinstance(cells, int) else list(cells)
    out = np.zeros(shape, np.float32)
    amp, total = 1.0, 0.0
    for _ in range(octaves):
        v = rng.random(cells).astype(np.float32)
        for axis, n in enumerate(shape):
            x = np.arange(n, dtype=np.float32) * cells[axis] / n
            i = np.floor(x).astype(int)
            f = x - i
            f = f * f * f * (f * (f * 6 - 15) + 10)
            a = np.take(v, i % cells[axis], axis=axis)
            b = np.take(v, (i + 1) % cells[axis], axis=axis)
            sh = [1] * v.ndim
            sh[axis] = n
            v = a + (b - a) * f.reshape(sh)
        out += v * amp
        total += amp
        amp *= gain
        cells = [c * 2 for c in cells]
    return out / total


def blur(img, sigma):
    r = int(3 * sigma + 1)
    k = np.exp(-0.5 * (np.arange(-r, r + 1) / sigma) ** 2)
    k /= k.sum()
    for axis in (0, 1):
        pad = [(0, 0), (0, 0)]
        pad[axis] = (r, r)
        img = np.apply_along_axis(lambda v: np.convolve(v, k, "valid"), axis, np.pad(img, pad, "edge"))
    return img.astype(np.float32)


def puff(rng, n=224, depth=112):
    """Um tufo: devolve n x n x 4 (float 0..1)."""
    half = 1.0
    ax = (np.arange(n, dtype=np.float32) + 0.5) / n * 2 - 1
    az = (np.arange(depth, dtype=np.float32) + 0.5) / depth * 2 - 1
    field = np.full((n, n, depth), 9.0, np.float32)      # y (para baixo), x, z (para longe)

    def ball(c, r):
        lo = [int(np.clip((c[k] - r - 0.12 + half) / 2 * s, 0, s - 1)) for k, s in enumerate((n, n, depth))]
        hi = [int(np.clip((c[k] + r + 0.12 + half) / 2 * s + 1, 1, s)) for k, s in enumerate((n, n, depth))]
        y = ax[lo[0]:hi[0], None, None] - c[0]
        x = ax[None, lo[1]:hi[1], None] - c[1]
        z = az[None, None, lo[2]:hi[2]] - c[2]
        d = np.sqrt(x * x + y * y + z * z) - r
        part = field[lo[0]:hi[0], lo[1]:hi[1], lo[2]:hi[2]]
        # união macia: as esferas se fundem em dobras
        k = 0.045
        h = np.clip(0.5 + 0.5 * (part - d) / k, 0, 1)
        field[lo[0]:hi[0], lo[1]:hi[1], lo[2]:hi[2]] = part * (1 - h) + d * h - k * h * (1 - h)

    def way():
        v = rng.normal(size=3)
        return v / np.linalg.norm(v)

    core = rng.uniform(0.47, 0.56)
    ball((0, 0, 0), core)
    for _ in range(rng.integers(13, 19)):
        d = way() * np.array([1, 1, 0.9])
        r1 = rng.uniform(0.18, 0.31)
        c1 = d * (core + rng.uniform(-0.05, 0.08))
        ball(c1, r1)
        for _ in range(rng.integers(3, 7)):
            e = way()
            e = e + d * 0.8
            e /= np.linalg.norm(e)
            r2 = rng.uniform(0.06, 0.14)
            c2 = c1 + e * r1
            if np.linalg.norm(c2) + r2 < 0.93:
                ball(c2, r2)

    wisps = noise((n, n, depth), 6, rng, 5, 0.6)
    field += (wisps - 0.5) * 0.24
    y = ax[:, None, None]
    x = ax[None, :, None]
    z = az[None, None, :]
    rim = np.sqrt(x * x + y * y + z * z)
    rho = smooth(0.035, -0.10, field) * (0.55 + 0.9 * wisps) * smooth(0.97, 0.84, rim)

    dl = 2.0 / n
    dz = 2.0 / depth
    dense = 7.5
    def through(axis, flip, step, k=0.62):
        r = np.flip(rho, axis) if flip else rho
        t = np.exp(-(np.cumsum(r, axis) - r * 0.5) * step * dense * k)
        return np.flip(t, axis) if flip else t

    view = np.exp(-(np.cumsum(rho, 2) - rho * 0.5) * dz * dense * 1.25)
    weight = rho * view
    mass = np.maximum(weight.sum(2), 1e-4)
    def seen(t):
        return (weight * t).sum(2) / mass

    right, left = seen(through(1, True, dl)), seen(through(1, False, dl))
    top, bottom = seen(through(0, False, dl)), seen(through(0, True, dl))
    front = seen(through(2, False, dz))
    # a luz da frente entra quase igual em toda parte; o que dá volume são as dobras entre os gomos
    near = blur(seen(np.broadcast_to(-az[None, None, :], rho.shape)), 1.2)
    gy, gx = np.gradient(near, 2.0 / n)
    facing = 1.0 / np.sqrt(1.0 + (gx * gx + gy * gy) * 0.8)
    fold = np.clip((near - blur(near, 7.0)) * 5.5, -0.5, 0.35)
    front = front / max(front.max(), 1e-3) * (0.35 + 0.75 * facing) * (1.0 + fold)
    alpha = 1.0 - np.exp(-rho.sum(2) * dz * dense * 1.25)
    out = np.stack([0.5 + 0.5 * (right - left), 0.5 + 0.5 * (top - bottom), np.clip(front, 0, 1), alpha], -1)
    # a cor continua para fora do tufo: sem isso a borda pega cinza do vazio ao reduzir
    solid = smooth(0.0, 0.03, alpha)[..., None]
    out[..., :3] = out[..., :3] * solid + np.array([0.5, 0.5, 0.75]) * (1 - solid)
    return out


def puffs(size=1024):
    cell = size // 4
    sheet = np.zeros((size, size, 4), np.float32)
    for i in range(16):
        rng = np.random.default_rng(700 + i)
        p = puff(rng)
        im = Image.fromarray((np.clip(p, 0, 1) * 255 + 0.5).astype(np.uint8), "RGBA")
        if im.size[0] != cell:
            # cada canal em separado: o PIL não pode misturar pela transparência
            im = Image.merge("RGBA", [c.resize((cell, cell), Image.LANCZOS) for c in im.split()])
        r, c = divmod(i, 4)
        sheet[r * cell:(r + 1) * cell, c * cell:(c + 1) * cell] = np.asarray(im, np.float32) / 255
        print("tufo", i, flush=True)
    Image.fromarray((sheet * 255 + 0.5).astype(np.uint8), "RGBA").save(OUT / "puffs.png", optimize=True)
    print("ok puffs.png", (OUT / "puffs.png").stat().st_size // 1024, "kB")


def scorch(n=1024, out=512):
    rng = np.random.default_rng(43)
    ax = (np.arange(n, dtype=np.float32) + 0.5) / n * 2 - 1
    x, y = np.meshgrid(ax, ax)
    fine = noise((n, n), 24, rng, 5, 0.6)
    broad = noise((n, n), 3, rng, 5, 0.55)
    r = np.sqrt(x * x + y * y)
    a = np.arctan2(y, x) / (2 * np.pi) + 0.5 + (broad - 0.5) * 0.03 * smooth(0.05, 0.5, r)

    # o sopro risca o chão do meio para fora: ruído em coordenadas polares, comprido no raio
    def polar(cells, octaves):
        field = noise((2048, 512), cells, rng, octaves, 0.62)
        i = np.floor(a * 2048).astype(int) % 2048
        j = np.clip((np.sqrt(r) * 0.92 * 511), 0, 511).astype(int)
        return field[i, j]

    wide, thin = polar((14, 2), 4), polar((70, 3), 3)
    jag = (broad - 0.5) * 2.1 + (wide - 0.5) * 0.95 + (thin - 0.5) * 0.4
    alpha = smooth(-0.22, 0.66, 0.72 - r * 1.22 + jag * smooth(0.04, 0.5, r) * 0.6)
    alpha = alpha * (0.74 + 0.5 * fine) * 0.98
    # poeira queimada ainda mais longe, rala
    haze = smooth(1.0, 0.25, r) * smooth(0.42, 0.8, 0.5 * thin + 0.5 * wide) * 0.42 * (0.5 + fine)
    alpha = np.maximum(alpha, haze)
    for _ in range(420):      # respingos
        d = rng.uniform(0.2, 0.93) ** 0.8
        t = rng.uniform(0, 2 * np.pi)
        s = rng.uniform(0.0015, 0.006) * (1.3 - d) * 1.5
        cx, cy = d * np.cos(t), d * np.sin(t)
        u = (x - cx) * np.cos(t) + (y - cy) * np.sin(t)
        v = -(x - cx) * np.sin(t) + (y - cy) * np.cos(t)
        q = np.sqrt((u / 1.8) ** 2 + v ** 2)
        alpha = np.maximum(alpha, smooth(s, s * 0.4, q) * rng.uniform(0.3, 0.8))
    alpha = np.clip(alpha, 0, 1) * smooth(0.99, 0.84, r)
    # brasa: pontos e manchas que ficam acesos, mais fortes no meio
    dots = smooth(0.62, 0.80, noise((n, n), 110, rng, 2, 0.6)) * smooth(0.40, 0.66, broad * 0.5 + fine * 0.5)
    veins = 1 - np.abs(noise((n, n), 18, rng, 4, 0.65) * 2 - 1)
    veins = smooth(0.93, 1.0, veins) * smooth(0.5, 0.66, fine)
    hot = np.clip(dots + veins * 0.7, 0, 1) * smooth(0.62, 0.08, r) * smooth(0.25, 0.8, alpha)
    pic = np.stack([alpha, hot, np.zeros_like(hot)], -1)
    pic = Image.fromarray((np.clip(pic, 0, 1) * 255 + 0.5).astype(np.uint8), "RGB")
    pic.resize((out, out), Image.LANCZOS).save(OUT / "scorch.png", optimize=True)
    print("ok scorch.png", (OUT / "scorch.png").stat().st_size // 1024, "kB")


if __name__ == "__main__":
    what = sys.argv[1:] or ["puffs", "scorch"]
    if "puffs" in what:
        puffs()
    if "scorch" in what:
        scorch()
