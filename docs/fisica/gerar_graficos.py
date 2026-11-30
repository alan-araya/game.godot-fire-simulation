"""Gera os gráficos de docs/FISICA.md.

As curvas usam as mesmas equações e constantes dos shaders (blackbody.gd,
gas_sources.comp, volume_march.comp). Os números de desempenho e de divergência
foram medidos no jogo (RTX 4060 Laptop, preset inferno) e estão escritos aqui.

    python docs/fisica/gerar_graficos.py
"""
import math
import os

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

OUT = os.path.dirname(os.path.abspath(__file__))

INK = "#2b2118"
MUTED = "#8a7a6c"
GRID = "#e9e1d8"
FIRE = ["#7a1e05", "#c2410c", "#f97316", "#fbbf24", "#fde68a"]
BLUE = "#4f6fa8"

plt.rcParams.update({
    "font.family": "DejaVu Sans",
    "font.size": 11,
    "axes.edgecolor": MUTED,
    "axes.labelcolor": INK,
    "axes.titlesize": 13,
    "axes.titleweight": "bold",
    "axes.titlecolor": INK,
    "xtick.color": MUTED,
    "ytick.color": MUTED,
    "axes.grid": True,
    "grid.color": GRID,
    "grid.linewidth": 0.8,
    "axes.spines.top": False,
    "axes.spines.right": False,
    "figure.facecolor": "white",
    "axes.facecolor": "white",
    "legend.frameon": False,
    "savefig.dpi": 160,
    "savefig.bbox": "tight",
})


def sstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


# ---------------------------------------------------------------- corpo negro
def _g(x, mu, s1, s2):
    t = (x - mu) / np.where(x < mu, s1, s2)
    return np.exp(-0.5 * t * t)


def blackbody_rgb(kelvin):
    lam = np.arange(380.0, 781.0, 5.0)
    planck = 1.0 / (lam ** 5 * (np.exp(1.4388e7 / (lam * kelvin)) - 1.0))
    x = 1.056 * _g(lam, 599.8, 37.9, 31.0) + 0.362 * _g(lam, 442.0, 16.0, 26.7) - 0.065 * _g(lam, 501.1, 20.4, 26.2)
    y = 0.821 * _g(lam, 568.8, 46.9, 40.5) + 0.286 * _g(lam, 530.9, 16.3, 31.1)
    z = 1.217 * _g(lam, 437.0, 11.8, 36.0) + 0.681 * _g(lam, 459.0, 26.0, 13.8)
    X, Y, Z = (x * planck).sum(), (y * planck).sum(), (z * planck).sum()
    r = max(3.2406 * X - 1.5372 * Y - 0.4986 * Z, 0.0)
    g = max(-0.9689 * X + 1.8758 * Y + 0.0415 * Z, 0.0)
    b = max(0.0557 * X - 0.2040 * Y + 1.0570 * Z, 0.0)
    m = max(r, g, b, 1e-30)
    return np.array([r, g, b]) / m


def fire_color(t):
    c = blackbody_rgb(800.0 + t * 1100.0)
    on = sstep(0.1, 0.4, t)
    intensity = on * t ** 2.2 * (1.0 + 0.9 * t * t)
    sat = sstep(0.2, 0.9, t)
    return np.array([c[0], c[1] * (0.72 + 0.28 * sat), c[2] * (0.5 + 0.5 * sat)]) * intensity, intensity


def to_srgb(c):
    c = np.clip(c, 0.0, 1.0)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - 0.055)


def grafico_corpo_negro():
    ts = np.linspace(0.0, 2.0, 400)
    cols, ints = zip(*(fire_color(t) for t in ts))
    cols = np.array(cols)
    ints = np.array(ints)
    # para mostrar na tela: uma exposição simples (o jogo usa AgX)
    shown = to_srgb(1.0 - np.exp(-cols * 1.6))

    fig, (ax0, ax1) = plt.subplots(2, 1, figsize=(9, 4.6), height_ratios=[1, 3], sharex=True)
    ax0.imshow(shown[np.newaxis, :, :], aspect="auto", extent=[0, 2, 0, 1])
    ax0.set_yticks([])
    ax0.grid(False)
    ax0.set_title("Cor do fogo por temperatura (LUT de corpo negro)", loc="left")
    for s in ax0.spines.values():
        s.set_visible(False)

    ax1.plot(ts, ints, color=FIRE[1], lw=2.4, label="intensidade da LUT")
    ax1.fill_between(ts, ints, color=FIRE[3], alpha=0.18)
    ax1.axvline(0.15, color=MUTED, lw=1, ls="--")
    ax1.text(0.17, ints.max() * 0.82, "ponto de Draper:\nabaixo disso o gás\nnão brilha", color=MUTED, fontsize=9.5)
    ax1.axvline(1.0, color=MUTED, lw=1, ls=":")
    ax1.text(1.02, ints.max() * 0.1, "1 ≈ 1900 K\n(chama com fuligem)", color=MUTED, fontsize=9.5)
    ax1.set_xlabel("temperatura normalizada T (0 a 2)")
    ax1.set_ylabel("brilho relativo")
    ax1.set_xlim(0, 2)
    top = ax1.secondary_xaxis("top", functions=(lambda t: 800 + t * 1100, lambda k: (k - 800) / 1100))
    top.set_xlabel("kelvin", color=MUTED)
    top.tick_params(colors=MUTED)
    fig.tight_layout()
    fig.savefig(os.path.join(OUT, "lut-corpo-negro.png"))
    plt.close(fig)


# ---------------------------------------------------------------- combustão
def parcela(slow, seconds=3.0, dt=1 / 60):
    BURN_RATE, HEAT, COOL, SOOT_YIELD, SOOT_FADE = 2.2, 0.9, 1.6, 1.5, 0.42
    fuel, T, soot = 0.7, 0.5, 0.0
    out = []
    for i in range(int(seconds / dt)):
        burned = min(fuel, BURN_RATE * dt * float(sstep(0.1, 0.28, T)))
        fuel -= burned
        T += burned * HEAT
        before = T
        T = max(T * math.exp(-COOL * (slow * 1.2 + 1.0) * dt) - T ** 4 * dt * 0.4, 0.0)
        soot += (before - T) * SOOT_YIELD * slow * (1.0 - float(sstep(0.35, 0.95, T)))
        soot *= math.exp(-SOOT_FADE * dt)
        out.append((i * dt, fuel, T, soot))
    return np.array(out)


def grafico_combustao():
    fig, axes = plt.subplots(1, 2, figsize=(10, 3.9), sharey=True)
    for ax, slow, title in ((axes[0], 0.0, "Gás rápido (dentro do jato)"), (axes[1], 1.0, "Gás lento (fora do jato)")):
        d = parcela(slow)
        ax.plot(d[:, 0], d[:, 1], color=BLUE, lw=2.2, label="combustível")
        ax.plot(d[:, 0], d[:, 2], color=FIRE[2], lw=2.6, label="temperatura")
        ax.plot(d[:, 0], d[:, 3], color=INK, lw=2.2, ls="--", label="fuligem (fumaça)")
        ax.set_title(title, loc="left")
        ax.set_xlabel("tempo (s)")
        ax.set_xlim(0, 3)
    axes[0].set_ylabel("quantidade (normalizada)")
    axes[1].legend(loc="upper right")
    fig.suptitle("Uma célula de gás queimando, com as equações do shader", x=0.01, ha="left", fontweight="bold", color=INK)
    fig.tight_layout()
    fig.savefig(os.path.join(OUT, "combustao.png"))
    plt.close(fig)


# ---------------------------------------------------------------- divergência (medida)
# % da divergência que sobra depois da projeção de pressão, preset inferno, --diag
# (média das leituras de t = 6, 9 e 12 s de cada execução)
DIVERGENCIA = {
    "colocada": {},   # preenchido por medir_divergencia.txt
    "mac": {},
}


def carregar_divergencia():
    path = os.path.join(OUT, "divergencia-medida.txt")
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line or line.startswith("#"):
                continue
            solver, it, pct = line.split()
            DIVERGENCIA[solver][int(it)] = float(pct)


def grafico_divergencia():
    carregar_divergencia()
    its = sorted(DIVERGENCIA["mac"])
    x = np.arange(len(its))
    w = 0.38
    fig, ax = plt.subplots(figsize=(9, 3.9))
    a = ax.bar(x - w / 2, [DIVERGENCIA["colocada"][i] for i in its], w, color=MUTED, label="grade colocada (original)")
    b = ax.bar(x + w / 2, [DIVERGENCIA["mac"][i] for i in its], w, color=FIRE[2], label="grade escalonada (MAC)")
    for bars in (a, b):
        for r in bars:
            ax.text(r.get_x() + r.get_width() / 2, r.get_height() + 1.0, f"{r.get_height():.0f}%", ha="center", color=INK, fontsize=9.5)
    ax.set_xticks(x, [f"{i} iterações" for i in its])
    ax.set_ylabel("divergência que sobra (%)")
    ax.set_ylim(0, max(DIVERGENCIA["colocada"].values()) * 1.25)
    ax.set_title("Quanto da compressão a projeção de pressão não consegue tirar", loc="left")
    ax.legend(loc="upper right")
    fig.tight_layout()
    fig.savefig(os.path.join(OUT, "divergencia.png"))
    plt.close(fig)


# ---------------------------------------------------------------- orçamento de GPU
def grafico_orcamento():
    etapas = [("gás", 2.5, FIRE[0]), ("velocidade", 4.7, FIRE[1]), ("luz", 1.1, FIRE[2]), ("raymarch", 3.3, FIRE[3])]
    fig, (ax0, ax1) = plt.subplots(1, 2, figsize=(11.5, 3.8), width_ratios=[1.15, 1])

    ax0.set_axisbelow(True)
    left = 0.0
    for nome, ms, cor in etapas:
        ax0.barh([0], [ms], left=left, color=cor, height=0.55)
        ax0.text(left + ms / 2, 0, f"{nome}\n{ms:.1f} ms".replace(".", ","), ha="center", va="center", fontsize=9.5,
                 color="white" if cor in (FIRE[0], FIRE[1]) else INK)
        left += ms
    ax0.axvline(1000 / 60, color=INK, lw=1.5, ls="--")
    ax0.text(1000 / 60 - 0.2, 0.42, "orçamento de 60 Hz\n16,7 ms", ha="right", fontsize=9.5, color=INK)
    ax0.set_xlim(0, 18)
    ax0.set_ylim(-0.6, 0.75)
    ax0.set_yticks([])
    ax0.set_xlabel("ms de GPU por passo (inferno, 14,2 M voxels)")
    ax0.set_title("Onde vai o tempo de cada passo", loc="left")

    presets = ["potato", "low", "medium", "high", "ultra", "inferno", "cataclismo", "three.js\n(inferno)"]
    fps = [240, 240, 240, 240, 145, 77, 33, 32]
    cores = [GRID] * 4 + [FIRE[3], FIRE[2], FIRE[1], BLUE]
    ax1.set_axisbelow(True)
    bars = ax1.bar(presets, fps, color=cores)
    bars[5].set_edgecolor(INK)
    ax1.errorbar([5, 7], [77, 32], yerr=[[12, 3], [13, 3]], color=INK, capsize=4, lw=1.2, ls="none")
    ax1.text(1.5, 246, "limite do monitor (240 Hz)", ha="center", fontsize=9, color=MUTED)
    ax1.text(7, 44, "original", ha="center", fontsize=8.5, color=BLUE)
    ax1.set_ylabel("fps (RTX 4060 Laptop)")
    ax1.set_ylim(0, 275)
    ax1.set_title("Quadros por segundo por preset", loc="left")
    ax1.tick_params(axis="x", rotation=30)
    fig.tight_layout()
    fig.savefig(os.path.join(OUT, "desempenho.png"))
    plt.close(fig)


# ---------------------------------------------------------------- grades
def grafico_grades():
    grades = [
        ("gás\n384×192×192", 384 * 192 * 192, FIRE[1]),
        ("velocidade e\npressão\n192×96×96", 192 * 96 * 96, FIRE[2]),
        ("luz perto\n96×48×48", 96 * 48 * 48, FIRE[3]),
        ("luz longe e\nmáscara\n48×24×24", 48 * 24 * 24, FIRE[4]),
    ]
    fig, ax = plt.subplots(figsize=(9, 3.6))
    ax.set_axisbelow(True)
    nomes = [g[0] for g in grades]
    vals = [g[1] for g in grades]
    bars = ax.bar(nomes, vals, color=[g[2] for g in grades], edgecolor=INK, linewidth=0.6)
    ax.set_yscale("log")
    for r, v in zip(bars, vals):
        ax.text(r.get_x() + r.get_width() / 2, v * 1.25, (f"{v / 1e6:.2f} M" if v > 1e6 else f"{v / 1e3:.0f} mil").replace(".", ","), ha="center", color=INK)
    ax.set_ylabel("células (escala log)")
    ax.set_ylim(1e4, 1e8)
    ax.set_title("Quatro grades, cada uma na resolução de que precisa (inferno)", loc="left")
    fig.tight_layout()
    fig.savefig(os.path.join(OUT, "grades.png"))
    plt.close(fig)


# ---------------------------------------------------------------- Henyey-Greenstein
def grafico_fase():
    th = np.linspace(0, 2 * np.pi, 720)
    fig = plt.figure(figsize=(5.2, 4.4))
    ax = fig.add_subplot(projection="polar")
    for g, cor, nome in ((0.0, MUTED, "g = 0 (igual para todo lado)"), (0.35, FIRE[1], "g = 0,35 (fumaça do jogo)"), (0.2, FIRE[3], "g = 0,2")):
        p = (1 - g * g) / (1 + g * g - 2 * g * np.cos(th)) ** 1.5
        ax.plot(th, p, color=cor, lw=2.2, label=nome)
    ax.set_theta_zero_location("E")
    ax.set_yticklabels([])
    ax.set_title("Para onde a fumaça espalha o luar\n(a luz chega pela esquerda)", fontsize=11.5)
    ax.legend(loc="lower center", bbox_to_anchor=(0.5, -0.32), fontsize=9)
    fig.savefig(os.path.join(OUT, "fase-hg.png"))
    plt.close(fig)


if __name__ == "__main__":
    grafico_corpo_negro()
    grafico_combustao()
    grafico_orcamento()
    grafico_grades()
    grafico_fase()
    if os.path.exists(os.path.join(OUT, "divergencia-medida.txt")):
        grafico_divergencia()
    print("ok")
