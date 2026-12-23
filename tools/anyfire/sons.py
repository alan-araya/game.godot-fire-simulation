"""Sintetiza os sons do AnyFire. Nenhuma gravação nem amostra de terceiros: só NumPy.

    python tools/anyfire/sons.py [nome ...]        refaz todos, ou só os citados
    python tools/anyfire/sons.py --medir           pico, volume, emenda e espectro de cada um
    python tools/anyfire/sons.py --ver=<png>       espectrogramas numa folha

Saída: addons/anyfire/sounds/*.wav (mono, 44,1 kHz, 16 bits).

Como cada som é feito (nove rodadas julgadas às cegas pelo Gemini, que ouve áudio; ficou o que ele reconheceu):
- O que faz o ouvido dizer "fogo" são os estalos: muitos, minúsculos, em rajadas, com tamanho em lei
  de potência. Cada um é uma pancada curtíssima que faz a madeira tocar, com um pouco de reflexo do
  chão. Poucos e grandes soam como clique digital.
- A chama que bate como pano é ruído de 20 a 50 Hz dobrado por uma curva suave: os harmônicos dão o
  "vuf-vuf" sem ritmo. Pulsos com volume que abre e fecha soam como passos no cascalho.
- O ronco é ruído dividido em faixas, cada uma com um vaivém raso. Vaivém lento e fundo vira onda do
  mar ou vento no microfone; grave demais (100 a 350 Hz) cobre os estalos.
- Foguete e lança-chamas rasgam porque a crista da onda anda mais depressa que o vale e a frente vira
  onda de choque: `choque` faz essa conta em cima do ruído, em vez de imitar com filtro.
- Água é bolha: senoide amortecida cuja nota sobe (`bolhas`). Chiado sem bolha soa como areia.
- Nada tem nota longa e aguda: em destroço soa como madeira batendo, em gota soa como vidro.
- Os *_loop são circulares por construção (tudo no domínio da frequência ou com índice módulo n), e o
  arquivo leva o bloco `smpl`: o Godot e os editores de áudio já sabem que é um laço.
- O limitador só segura picos soltos (poucos dB). Som amassado por ele perde a força.
"""
import os
import struct
import sys
import wave

import numpy as np

SR = 44100
AQUI = os.path.dirname(os.path.abspath(__file__))
SAIDA = os.path.normpath(os.path.join(AQUI, "..", "..", "addons", "anyfire", "sounds"))
rng = np.random.default_rng(7)


# ---- blocos ------------------------------------------------------------------------------------

def _mag(f, pontos):
    """amplitude por frequência a partir de [(Hz, dB por oitava)]: 0 em tudo é ruído rosa"""
    x = np.log10(np.maximum(f, 1.0))
    db = np.interp(x, np.log10([p[0] for p in pontos]), [p[1] for p in pontos])
    corte = 1.0 / (1.0 + (22.0 / np.maximum(f, 1e-3)) ** 8)
    return 10 ** ((db - 10 * np.log10(np.maximum(f, 1.0))) / 20) * np.sqrt(corte)


def _branco(n):
    k = n // 2 + 1
    return rng.normal(size=k) + 1j * rng.normal(size=k)


def ruido(n, pontos):
    """ruído com o espectro pedido, circular em n"""
    f = np.fft.rfftfreq(n, 1 / SR)
    x = np.fft.irfft(_branco(n) * _mag(f, pontos), n)
    return x / np.std(x)


def lento(n, lo, hi, queda=0.5):
    """vaivém gaussiano entre lo e hi Hz (variância 1), circular"""
    f = np.fft.rfftfreq(n, 1 / SR)
    m = np.where((f > 0) & (f < hi * 6), np.maximum(f, 1e-3) ** -(0.5 + queda), 0.0)
    m *= 1 / (1 + (lo / np.maximum(f, 1e-4)) ** 6) / (1 + (f / hi) ** 6)
    x = np.fft.irfft(_branco(n) * m, n)
    return x / np.std(x)


def textura(n, pontos, fundo, comum=0.6, hz=(0.25, 7.0), faixas=14, agudo=1.6):
    """ruído em faixas, cada uma com o seu vaivém; `fundo` é quanto elas variam (grave, agudo)"""
    f = np.fft.rfftfreq(n, 1 / SR)
    X = _branco(n) * _mag(f, pontos)
    lf = np.log2(np.maximum(f, 1.0))
    a, b = np.log2(32.0), np.log2(16000.0)
    centros = np.linspace(a, b, faixas)
    larg = centros[1] - centros[0]
    junto = lento(n, *hz)
    out = np.zeros(n)
    for i, c in enumerate(centros):
        u = np.clip((lf - c) / larg, -1, 1)
        if i == 0:
            u = np.maximum(u, 0.0)
        if i == faixas - 1:
            u = np.minimum(u, 0.0)
        jan = np.cos(u * np.pi / 2)
        k = i / (faixas - 1)
        g = comum * junto + np.sqrt(1 - comum ** 2) * lento(n, hz[0] * (1 + k), hz[1] * (1 + k * agudo))
        d = fundo[0] + (fundo[1] - fundo[0]) * k
        out += np.fft.irfft(X * jan, n) * np.exp(d * g - d * d)
    return out / np.std(out)


def bater(n, centro=32.0, largura=16.0, dobra=2.2, agudo=420.0):
    """a chama que bate como pano: ruído bem grave, dobrado, sem ritmo"""
    f = np.fft.rfftfreq(n, 1 / SR)
    x = np.fft.irfft(_branco(n) * np.exp(-((f - centro) / largura) ** 2), n)
    x = np.tanh(x / np.std(x) * dobra)
    # os harmônicos valem mais que o fundo: abaixo de 50 Hz caixa de notebook não toca, só gasta volume
    X = np.fft.rfft(x) * np.minimum(f / 130.0, 1.0) ** 0.8 / np.sqrt(1 + (f / agudo) ** 4) / np.sqrt(1 + (48.0 / np.maximum(f, 1e-3)) ** 8)
    x = np.fft.irfft(X, n)
    return x / np.std(x)


def choque(x, forca):
    """propagação não linear: quem tem mais pressão chega antes, e a frente da onda vira um degrau.
    É o que faz jato e foguete "rasgarem". `forca` em amostras por desvio padrão do sinal."""
    p = 8192
    y = np.concatenate([x[-p:], x, x[:p]]) / np.std(x)
    chega = np.maximum.accumulate(np.arange(len(y)) - forca * y)
    y = np.interp(np.arange(len(y)), chega, y)[p:-p]
    return y / np.std(y)


def banda(n, lo, hi, incl=0.0):
    """ruído entre lo e hi Hz com bordas íngremes; `incl` inclina o espectro (potência de f)"""
    f = np.fft.rfftfreq(n, 1 / SR)
    m = 1 / (1 + (lo / np.maximum(f, 1e-3)) ** 6) / (1 + (f / hi) ** 6) * np.maximum(f, 20) ** incl
    x = np.fft.irfft(_branco(n) * m, n)
    return x / np.std(x)


def bolhas(n, quantas, quando, menor=0.0008, maior=0.006):
    """água: cada bolha de raio r toca em 3/r Hz, amortece depressa e a nota sobe um pouco"""
    out = np.zeros(n)
    for _ in range(quantas):
        r = np.exp(rng.uniform(np.log(menor), np.log(maior)))
        d = 0.13 / r + 0.0072 * r ** -1.5
        dur = int(SR * min(6.0 / d, 0.12))
        t = np.arange(dur) / SR
        s = np.sin(2 * np.pi * (3.0 / r) * (1 + rng.uniform(0.02, 0.12) * d * t) * t) * np.exp(-d * t) * np.minimum(np.arange(dur) / 12.0, 1)
        i = int(SR * quando())
        if 0 <= i < n - dur:
            out[i:i + dur] += s * rng.random() ** 2.5 * (r / maior) ** 0.55
    return out


def tremor(n, hz, prof):
    """vaivém rápido e raso, em torno de 1"""
    return np.exp(prof * lento(n, hz * 0.45, hz, 0.0) - prof * prof)


def _estalo(tam, grave):
    """uma pancada: tam 0..1 (do tique ao estouro), grave multiplica o tempo e divide a frequência"""
    tau = (0.00022 + 0.0026 * tam ** 1.3) * grave * rng.uniform(0.7, 1.4)
    dur = int(SR * min(tau * 9 + 0.002, 0.1))
    t = np.arange(dur) / SR
    x = rng.normal(size=dur) * np.exp(-t / tau)
    x = np.convolve(x, [0.25, 0.5, 0.25], mode="same")             # tira o gume digital
    for _ in range(rng.integers(2, 5)):
        fc = np.exp(rng.uniform(np.log(650), np.log(5200))) / grave / (1 + 1.6 * tam)
        x += np.sin(2 * np.pi * fc * t + rng.uniform(0, 6.28)) * np.exp(-t / (tau * rng.uniform(0.6, 1.5))) * rng.uniform(0.15, 0.6)
    if tam > 0.45:
        fg = rng.uniform(140, 420) / grave                          # estouro de seiva: corpo grave
        x += np.sin(2 * np.pi * fg * t) * np.exp(-t / (tau * 2.2)) * 1.2 * tam
    x *= np.minimum(np.arange(dur) / 6.0, 1.0)
    return x / np.max(np.abs(x))


def estalos(n, por_seg, grave=1.0, lei=1.7, menor=0.02, rajada=0.35, eco=0.5):
    """estalos com tamanho em lei de potência, em rajadas, com o reflexo do chão; circular"""
    out = np.zeros(n)
    alvo = rng.poisson(por_seg * n / SR)
    feitos = 0
    while feitos < alvo:
        t0 = rng.integers(0, n)
        quantos = 1 + (rng.geometric(0.3) if rng.random() < rajada else 0)
        forte = menor * (1 - rng.random()) ** (-1 / lei)
        for j in range(quantos):
            a = min(forte * np.exp(0.7 * rng.normal()), 1.0)
            s = _estalo(min(a * 1.15, 1.0) ** 0.6, grave)
            i = (t0 + np.arange(len(s))) % n
            out[i] += s * a
            t0 += int(SR * rng.exponential(0.035))
            feitos += 1
    return out + reflexo(out, eco) if eco > 0 else out


def reflexo(x, quanto=0.5, cauda=0.09, corte=3500.0):
    """reflexos curtos e uma cauda difusa: põe o som num lugar"""
    n = len(x)
    ir = np.zeros(n)
    for _ in range(7):
        d = rng.uniform(0.0025, 0.022)
        ir[int(d * SR)] += rng.choice([-1, 1]) * 0.42 * np.exp(-d / 0.012)
    m = int(SR * cauda * 5)
    t = np.arange(min(m, n)) / SR
    ir[:len(t)] += rng.normal(size=len(t)) * np.exp(-t / cauda) * 0.012 * np.minimum(t / 0.006, 1)
    f = np.fft.rfftfreq(n, 1 / SR)
    H = np.fft.rfft(ir) / np.sqrt(1 + (f / corte) ** 2)
    return np.fft.irfft(np.fft.rfft(x) * H, n) * quanto


def filtro(x, pontos):
    """equaliza (dB por frequência, sem o peso por oitava)"""
    f = np.fft.rfftfreq(len(x), 1 / SR)
    db = np.interp(np.log10(np.maximum(f, 1)), np.log10([p[0] for p in pontos]), [p[1] for p in pontos])
    return np.fft.irfft(np.fft.rfft(x) * 10 ** (db / 20), len(x))


def varre(x, corte, passos=48):
    """passa-baixas cujo corte (Hz) muda no tempo: mistura de versões filtradas"""
    n = len(x)
    f = np.fft.rfftfreq(n, 1 / SR)
    X = np.fft.rfft(x)
    lc = np.log2(np.clip(corte, 40, 20000))
    grade = np.linspace(lc.min(), lc.max() + 1e-6, passos)
    out = np.zeros(n)
    pos = np.clip((lc - grade[0]) / max(grade[1] - grade[0], 1e-9), 0, passos - 1.001)
    for i, g in enumerate(grade):
        w = np.clip(1 - np.abs(pos - i), 0, 1)
        if w.max() > 0:
            out += np.fft.irfft(X / (1 + (f / 2 ** g) ** 4) ** 0.75, n) * w
    return out


def limita(x, teto=0.84, antes=0.0015, solta=0.03, laco=True):
    """limitador com antecipação: abaixa o volume em volta do pico, sem deformar a onda"""
    from numpy.lib.stride_tricks import sliding_window_view
    p = int(SR * antes)
    pad = int(SR * solta * 6)
    y = np.concatenate([x[-pad:], x, x[:pad]]) if laco else np.concatenate([np.zeros(pad), x, np.zeros(pad)])
    g = np.minimum(1.0, teto / np.maximum(np.abs(y), 1e-9))
    g = np.pad(g, p, mode="edge")
    g = sliding_window_view(g, 2 * p + 1).min(axis=1)
    k = np.exp(-1.0 / (SR * solta))
    db = np.log(g)
    s = np.empty_like(db)
    a = 0.0
    for i, v in enumerate(db):           # ataque imediato (já antecipado), soltura suave
        a = min(v, a * k)
        s[i] = a
    j = np.hanning(p + 2)[1:-1]
    s = np.convolve(s, j / j.sum(), mode="same")
    y = y * np.exp(s)
    return np.clip(y[pad:-pad], -0.98, 0.98)


def _pesoA(f):
    f2 = np.maximum(f, 1.0) ** 2
    return 1.2589 * (12194.0 ** 2 * f2 ** 2) / ((f2 + 20.6 ** 2) * np.sqrt((f2 + 107.7 ** 2) * (f2 + 737.9 ** 2)) * (f2 + 12194.0 ** 2))


def volume(x):
    """volume percebido aproximado: RMS com ponderação A, em dB"""
    X = np.fft.rfft(x) * _pesoA(np.fft.rfftfreq(len(x), 1 / SR))
    return 10 * np.log10(np.mean(np.fft.irfft(X, len(x)) ** 2) + 1e-20)


def nivel(x, db, **kw):
    """leva ao volume pedido (dB com ponderação A); avisa se os picos tiveram de baixar demais"""
    for _ in range(2):
        x = x * 10 ** ((db - volume(x)) / 20)
        antes = np.max(np.abs(x))
        x = limita(x, **kw)
    if antes > 1.6:
        print("    limitador: %.1f dB nos picos" % (20 * np.log10(antes / np.max(np.abs(x)))))
    return x


def soma(*camadas):
    """mistura camadas (sinal, volume em dB com ponderação A): o ouvido decide a proporção, não a energia"""
    return sum(x * 10 ** ((db - volume(x)) / 20) for x, db in camadas)


def chaminhas(n, seg, quantas, hz, lo, hi, fundo=0.3):
    """chamas pequenas lado a lado: cada uma é um ruído próprio que pulsa no seu ritmo (ciclos inteiros: laço exato)"""
    t = np.arange(n) / n
    jan = np.hanning(401) / np.hanning(401).sum()
    out = np.zeros(n)
    for _ in range(quantas):
        k = round(rng.normal(hz, hz * 0.14) * seg)
        fase = k * t + 0.35 * lento(n, 0.4, 3.0) + rng.random()
        u = fase % 1.0
        pulso = np.exp(-((u - 0.28) / 0.16) ** 2) + 0.45 * np.exp(-((u - 0.55) / 0.2) ** 2)
        pulso = np.convolve(np.concatenate([pulso[-200:], pulso, pulso[:200]]), jan, "same")[200:-200]
        fc = np.exp(rng.uniform(np.log(lo), np.log(hi)))
        out += banda(n, fc * 0.6, fc * 1.7, -0.5) * (fundo + pulso) * rng.uniform(0.5, 1.0)
    return out / np.std(out)


# ---- laços ---------------------------------------------------------------------------------------

def campfire(seg=14.0):
    """fogueira: chama que bate baixo, corpo morno, chuva de estalinhos e lenha que estoura"""
    n = int(SR * seg)
    ronco = textura(n, [(35, -16), (70, -7), (140, -3), (280, 0), (560, -1), (1000, -5), (2200, -14), (6000, -25), (16000, -40)], (0.2, 0.2), 0.6, (0.4, 7.0))
    ondas = np.exp(0.75 * lento(n, 0.25, 1.6) - 0.4)                  # a chama sobe e a lenha estala junto
    miudo = estalos(n, 38, 0.85, 1.8, 0.02, 0.55, 0.45) * ondas
    lenha = estalos(n, 5.5, 1.35, 1.7, 0.05, 0.55, 0.6) * ondas ** 0.6
    grossos = estalos(n, 0.6, 2.0, 1.8, 0.15, 0.6, 0.8)
    x = bater(n, 30, 13) * 0.026 * tremor(n, 2.5, 0.3) + ronco * 0.03 * ondas ** 0.35 + miudo * 0.68 + lenha * 0.55 + grossos * 0.42
    return nivel(filtro(x, [(20, 0), (2500, 0), (5000, -2.5), (9000, -3), (18000, -5)]), -26.0)


def bigfire(seg=14.0):
    """fogo grande em madeira (casa, árvore, pilha de caixotes): ronco cheio e estalos por toda parte"""
    n = int(SR * seg)
    ronco = textura(n, [(32, -13), (64, -5), (125, -1), (250, 0), (500, -2), (1000, -5), (2200, -12), (6000, -23), (16000, -38)], (0.16, 0.14), 0.45, (0.5, 9.0))
    ondas = np.exp(0.6 * lento(n, 0.2, 1.6) - 0.28)
    miudo = estalos(n, 55, 0.85, 1.8, 0.022, 0.5, 0.45) * ondas
    lenha = estalos(n, 8, 1.3, 1.6, 0.06, 0.5, 0.6)
    grossos = estalos(n, 1.0, 2.3, 1.7, 0.17, 0.6, 0.8)
    x = bater(n, 26, 11, 2.6) * 0.04 * tremor(n, 2.0, 0.3) + ronco * 0.058 * ondas ** 0.4 + miudo * 0.62 + lenha * 0.52 + grossos * 0.45
    return nivel(filtro(x, [(20, 0), (2500, 0), (4500, -2.5), (8000, -3), (18000, -5)]), -23.5)


def brush(seg=10.0):
    """capim e gravetos: chuva de estalinhos secos sobre um sopro leve"""
    n = int(SR * seg)
    ronco = textura(n, [(40, -12), (90, -3), (180, 0), (400, -2), (900, -7), (2200, -14), (6000, -24), (16000, -38)], (0.24, 0.22), 0.6, (0.3, 8.0))
    ondas = np.exp(0.8 * lento(n, 0.2, 1.6) - 0.5)
    miudo = estalos(n, 62, 0.65, 1.95, 0.02, 0.5, 0.35) * ondas
    galhos = estalos(n, 5, 1.1, 1.6, 0.05, 0.45)
    x = bater(n, 34, 14) * 0.022 + ronco * 0.034 + miudo * 0.76 + galhos * 0.45
    return nivel(filtro(x, [(20, 0), (4000, 0), (8000, -3), (18000, -6)]), -26.0)


def torch(seg=12.0):
    """tocha: a chama bate como pano, o breu ferve em estalinhos e às vezes cospe"""
    n = int(SR * seg)
    ar = textura(n, [(60, -18), (120, -9), (240, -4), (480, 0), (900, -2), (1800, -9), (4000, -20), (16000, -40)], (0.2, 0.2), 0.5, (0.9, 10.0))
    vivo = np.exp(0.55 * lento(n, 0.5, 3.2) - 0.25)
    miudo = estalos(n, 44, 0.8, 1.85, 0.02, 0.55, 0.45) * vivo
    cospe = estalos(n, 5.0, 1.25, 1.7, 0.05, 0.6, 0.55) * vivo ** 0.6
    x = bater(n, 40, 17, 2.4, 620) * 0.026 * vivo + ar * 0.018 * vivo ** 0.6 + miudo * 0.62 + cospe * 0.5
    return nivel(filtro(x, [(20, -6), (110, -4), (240, -2), (500, 0), (3500, 0), (7000, -3), (18000, -6)]), -27.5)


def fireball(seg=8.0):
    """bola de fogo em voo: labareda que rasga o ar e estala"""
    n = int(SR * seg)
    ar = textura(n, [(50, -10), (110, -3), (240, -2), (500, 0), (1000, -3), (2000, -9), (5000, -20), (16000, -38)], (0.18, 0.2), 0.5, (1.0, 14.0))
    vivo = np.exp(0.35 * lento(n, 0.6, 3.5) - 0.12)
    x = bater(n, 46, 20, 3.0, 800) * 0.085 * tremor(n, 6, 0.24) + choque(ar, 18) * 0.075 * vivo
    x += estalos(n, 32, 0.75, 1.8, 0.03, 0.5, 0.35) * 0.5 * vivo
    return nivel(filtro(x, [(20, 0), (110, 0), (260, -2), (500, 0), (6000, 0), (9000, -3), (18000, -8)]), -23.5)


def flamethrower(seg=10.0):
    """lança-chamas: o combustível em chamas sai sob pressão. O peso está de 60 a 180 Hz (sem ele soa como
    mato seco ou fogareiro), o rasgar vem do choque e o borrifo é só um fio de agudo por cima"""
    n = int(SR * seg)
    ronco = ruido(n, [(50, -18), (85, -5), (150, 0), (380, 0), (700, -1), (1300, -6), (2600, -16), (6000, -30), (16000, -46)])
    pressao = np.exp(0.22 * lento(n, 0.6, 3.5) - 0.22 * 0.22)         # a bomba não é constante: golfadas curtas
    ronco = choque(ronco * tremor(n, 9, 0.18) * pressao, 15)
    chama = bater(n, 62, 24, 3.0, 900) * tremor(n, 5, 0.2) * pressao
    borrifo = banda(n, 4200, 11000, -0.6) * np.exp(0.18 * lento(n, 1.0, 9.0) - 0.03)
    gotas = estalos(n, 40, 1.1, 1.9, 0.03, 0.4, 0.35) * pressao
    x = ronco * 0.125 + chama * 0.045 + borrifo * 0.0042 + gotas * 0.22
    return nivel(filtro(x, [(20, -14), (50, -4), (80, 0), (1500, 0), (2600, -4), (5000, -4), (7000, -2), (18000, -9)]), -21.5)


def gas(seg=10.0):
    """boca de fogão: o ronco grave da queima, as chaminhas azuis pulsando cada uma no seu ritmo e o
    chiado fino do gás. (Só com sopro contínuo soava como cachoeira.)"""
    n = int(SR * seg)
    ronco = ruido(n, [(60, -20), (100, -4), (150, 0), (230, 0), (340, -6), (600, -18), (1200, -34), (5000, -60), (16000, -80)])
    ronco *= np.exp(0.25 * lento(n, 6, 16, 0.0) - 0.06)
    azuis = chaminhas(n, seg, 14, 11.0, 190, 640, 0.2) * np.exp(0.2 * lento(n, 3.5, 8.0, 0.0) - 0.04)
    chiado = ruido(n, [(900, -50), (1700, -28), (2600, -11), (3600, -3), (4800, 0), (6500, -1), (9000, -7), (13000, -18), (18000, -32)])
    chiado *= np.exp(0.07 * lento(n, 4.0, 14.0) - 0.005)
    return nivel(soma((ronco, -42), (azuis, -38), (chiado, -41.5)), -36.0)


def rocket(seg=10.0):
    """motor de foguete: ruído grave tão forte que as cristas viram ondas de choque, em molhos (o rasgar).
    (Com mais agudo soa como caixa estourada; com os estouros soltos, como lenha.)"""
    n = int(SR * seg)
    base = ruido(n, [(28, -14), (50, -4), (85, 0), (170, 0), (330, -4), (700, -12), (1500, -24), (5000, -44), (16000, -64)])
    molho = np.exp(0.5 * lento(n, 5, 20, 0.0) - 0.25)                  # as ondas de choque chegam aos punhados
    rasgo = choque(base * molho, 115)
    rasgo = np.where(rasgo > 0, np.abs(rasgo) ** 1.45, -np.abs(rasgo) ** 0.8)      # crista alta e fina, vale largo e raso
    rasgo -= np.mean(rasgo)
    perto = choque(ruido(n, [(120, -20), (240, -3), (480, 0), (900, -4), (2000, -14), (8000, -36), (16000, -52)]) * molho ** 0.7, 26)
    x = rasgo / np.std(rasgo) * 0.13 + perto * 0.045
    x += reflexo(x, 0.35, 0.16, 1800)                                  # o chão e a base devolvem o ronco
    return nivel(filtro(x, [(20, -16), (42, -3), (65, 0), (1500, 0), (3000, -4), (7000, -9), (18000, -18)]), -21.0)


def arcane(seg=14.0):
    """fogo arcano: labareda macia, um acorde grave que respira e centelhas de vidro"""
    n = int(SR * seg)
    t = np.arange(n) / SR
    x = np.zeros(n)
    for hz, vol, r in [(73.4, 0.5, 1), (110, 0.6, 2), (146.8, 0.45, 2), (220, 0.32, 3), (293.7, 0.16, 4), (440, 0.07, 5), (587.3, 0.04, 6)]:
        k = round(hz * seg)                                           # ciclos inteiros: laço exato
        nota = sum(np.sin(2 * np.pi * (k + d * r) / seg * t + rng.uniform(0, 6.28)) * (0.6 if d else 1.0) for d in (-1, 0, 1))
        x += nota * vol * np.exp(0.4 * lento(n, 0.1, 0.6) - 0.12)
    centelha = np.zeros(n)
    escala = [1174.7, 1318.5, 1568.0, 1760.0, 2093.0, 2349.3, 2637.0, 3136.0, 3520.0]
    for _ in range(int(seg * 5)):
        dur = int(SR * rng.uniform(0.15, 0.5))
        u = np.arange(dur) / SR
        fc = rng.choice(escala) * rng.uniform(0.996, 1.004)
        g = (np.sin(2 * np.pi * fc * u) + 0.35 * np.sin(2 * np.pi * fc * 2.76 * u) * np.exp(-u / 0.03)) * np.exp(-u / rng.uniform(0.03, 0.1)) * np.minimum(u / 0.002, 1)
        centelha[(rng.integers(0, n) + np.arange(dur)) % n] += g * np.exp(0.9 * rng.normal())
    centelha = reflexo(centelha, 2.0, 0.35, 5000) + centelha * 0.25      # longe: mais eco que sino
    vivo = np.exp(0.45 * lento(n, 0.5, 3.0) - 0.2)
    ar = textura(n, [(100, -20), (220, -7), (450, 0), (900, -2), (1800, -9), (4500, -21), (16000, -40)], (0.2, 0.2), 0.5, (0.9, 9.0))
    fogo_ = estalos(n, 40, 0.65, 1.85, 0.02, 0.5, 0.8) * vivo
    y = x * 0.024 + bater(n, 38, 16, 2.2, 620) * 0.024 * vivo + ar * 0.013 * vivo + centelha * 0.0045 + fogo_ * 0.5
    return nivel(y, -30.0)


# ---- uma vez só ------------------------------------------------------------------------------------

def _fim(x, seg):
    n = len(x)
    m = int(SR * seg)
    x[-m:] *= 0.5 + 0.5 * np.cos(np.linspace(0, np.pi, m))
    return x


def _cacos(n, por_seg, grave):
    """pedra e metal caindo: grãos curtos com um pouco de corpo, em rajadas"""
    out = np.zeros(n)
    for _ in range(int(n / SR * por_seg)):
        t0 = rng.integers(0, n)
        for j in range(1 if rng.random() < 0.75 else rng.integers(2, 6)):
            dur = int(SR * rng.uniform(0.003, 0.02) * grave)
            t = np.arange(dur) / SR
            s = np.exp(-t * rng.uniform(250, 900) / grave) * (rng.normal(size=dur) * 0.6 + np.sin(2 * np.pi * rng.uniform(900, 5200) / grave * t))
            i = t0 + j * int(SR * rng.uniform(0.004, 0.03))
            if i + dur < n:
                out[i:i + dur] += s * min(rng.pareto(2.2) * 0.12 + 0.03, 1.0)
    return out


def explosion(semente, seg=5.2):
    """estalo, soco grave que cai, corpo, destroços que chovem e o rolar do terreno"""
    global rng
    rng = np.random.default_rng(300 + semente)
    n = int(SR * seg)
    t = np.arange(n) / SR
    pe = rng.uniform(0.9, 1.12)                                        # cada tomada tem o seu tamanho
    soco = np.sin(2 * np.pi * np.cumsum((34 + 95 * np.exp(-t * 9)) * pe) / SR) * np.exp(-t * 3.0)
    estouro = banda(n, 80, 9000, -0.35) * np.exp(-t * 16)
    corpo = banda(n, 40, 900 * pe, -0.5) * np.exp(-t * 2.8) * (1 - np.exp(-t * 90))
    vaivem = lento(n, 0.7, 5)
    cauda = banda(n, 34, 240, -0.4) * (0.75 * np.exp(-t * 1.0) + 0.25 * np.exp(-t * 0.55)) * (1 - np.exp(-t * 6)) * np.exp(0.4 * vaivem - 0.16)
    x = np.tanh((soco * 2.2 + estouro * 1.0 + corpo * 0.9) * 0.82) / 0.82 + cauda * 0.42
    cacos = _cacos(n, 30, 1.6) * np.exp(-np.abs(t - rng.uniform(0.75, 1.05)) * 1.4)
    longe = filtro(cacos, [(20, 0), (4000, 0), (8000, -5), (18000, -12)])
    longe += reflexo(longe, 0.9, 0.22, 3500)
    y = x + longe * 0.32
    y = filtro(y, [(20, -14), (34, -2), (48, 0), (18000, 0)])
    y = y / np.max(np.abs(y)) * 1.12
    return _fim(limita(y, 0.94, solta=0.05, laco=False), 1.4)


def cast(seg=1.7):
    """arremesso: a labareda se solta da mão, passa e some"""
    n = int(SR * seg)
    t = np.arange(n) / SR
    env = np.where(t < 0.16, (t / 0.16) ** 2.0, np.exp(-(np.maximum(t - 0.16, 0) / 0.26) ** 1.1))
    sopro = ruido(n, [(45, -12), (100, -2), (220, 0), (500, -2), (1100, -8), (2500, -17), (7000, -30), (16000, -44)]) * env * tremor(n, 16, 0.3)
    bum = np.sin(2 * np.pi * np.cumsum(46 + 40 * np.exp(-np.maximum(t - 0.08, 0) / 0.1)) / SR) * env ** 1.3
    fica = np.clip((t - 0.16) / 0.3, 0, 1) * np.exp(-t / 0.75)
    x = sopro * 0.42 + bum * 0.34 + bater(n, 34, 15, 2.6, 620) * 0.2 * (env * 0.6 + fica) + estalos(n, 50, 0.85, 1.85, 0.03, 0.5, 0.45) * fica * 0.75
    return _fim(nivel(x, -21.0, laco=False), 0.7)


def ignite(seg=1.6):
    """pegar fogo: o sopro que acende de uma vez, e a chama que fica"""
    n = int(SR * seg)
    t = np.arange(n) / SR
    env = np.where(t < 0.13, (t / 0.13) ** 1.6, np.exp(-(np.maximum(t - 0.13, 0) / 0.33) ** 1.15))
    cheio = ruido(n, [(70, -14), (150, -4), (320, 0), (800, -1), (1800, -5), (4000, -11), (9000, -20), (16000, -32)])
    escuro = filtro(cheio, [(20, 0), (400, 0), (1000, -7), (3000, -20), (16000, -40)])
    brilho = np.exp(-((t - 0.13) / 0.16) ** 2)                         # mais claro só na passagem, sem varrer filtro
    ar = (cheio * brilho + escuro * (1 - brilho)) * env * tremor(n, 38, 0.32) * tremor(n, 13, 0.25)
    chama = choque(bater(n, 40, 18, 3.0, 900), 6) * env ** 0.7 * tremor(n, 8, 0.3)
    soco = np.sin(2 * np.pi * np.cumsum(58 + 60 * np.exp(-t * 14)) / SR) * np.minimum(t / 0.03, 1) * np.exp(-t * 9)
    fica = np.clip((t - 0.1) / 0.15, 0, 1) * np.exp(-t / 0.5)
    x = ar * 0.34 + chama * 0.3 + soco * 0.35 + estalos(n, 60, 0.9, 1.8, 0.05, 0.5, 0.4) * fica * 0.8
    return _fim(nivel(x, -23.0, laco=False), 0.5)


def sizzle(seg=3.0):
    """água na brasa: o tapa da água, o vapor que sopra e as bolhas que fervem até secar"""
    n = int(SR * seg)
    t = np.arange(n) / SR
    tapa = ruido(n, [(90, -12), (200, 0), (450, 0), (1000, -5), (3000, -14), (16000, -34)]) * np.minimum(t / 0.012, 1) * np.exp(-t / 0.075)
    sobe = 1 - np.exp(-t / 0.06)
    vapor = ruido(n, [(300, -26), (800, -11), (1800, -4), (3600, 0), (6500, -1), (10000, -7), (16000, -20)]) * sobe * (0.7 * np.exp(-t / 0.5) + 0.42 * np.exp(-t / 1.25))
    vapor *= tremor(n, 32, 0.3) * tremor(n, 7, 0.25)
    frita = estalos(n, 130, 0.4, 2.1, 0.02, 0.3, 0.3) * sobe * np.exp(-t / 1.0)      # a gordura da água na brasa
    molhado = bolhas(n, 900, lambda: rng.exponential(0.2)) + bolhas(n, 1500, lambda: 0.05 + rng.gamma(1.5, 0.45), 0.0007, 0.004) * 0.7
    x = tapa * 0.16 + vapor * 0.12 + (molhado + reflexo(molhado, 0.5, 0.1, 4000)) * 0.13 + frita * 0.3
    return _fim(nivel(x, -25.0, laco=False), 1.0)


SONS = {
    "campfire_loop": campfire, "bigfire_loop": bigfire, "brush_loop": brush, "torch_loop": torch,
    "fireball_loop": fireball, "flamethrower_loop": flamethrower, "gas_loop": gas, "rocket_loop": rocket,
    "arcane_loop": arcane,
    "explosion_1": lambda: explosion(1), "explosion_2": lambda: explosion(2), "explosion_3": lambda: explosion(3),
    "fireball_cast": cast, "ignite": ignite, "sizzle": sizzle,
}


# ---- gravar e medir ------------------------------------------------------------------------------------

# a tomada que foi ouvida e escolhida (os outros usam 40 + a posição na lista)
SEMENTES = {"flamethrower_loop": 900, "gas_loop": 702, "rocket_loop": 703}


def grava(nome, x):
    if nome.endswith("_loop"):
        x = x - x.mean()        # deslocamento constante vira estalo quando o som começa e para
    x = x + (rng.random(len(x)) - rng.random(len(x))) / 32768.0        # dither
    pcm = (np.clip(x, -1, 1) * 32767).astype("<i2").tobytes()
    blocos = b"fmt " + struct.pack("<IHHIIHH", 16, 1, 1, SR, SR * 2, 2, 16)
    if nome.endswith("_loop"):
        # laço para a frente, do começo ao fim (o importador do Godot lê: loop_mode "Detect From WAV")
        blocos += b"smpl" + struct.pack("<I9I6I", 60, 0, 0, int(1e9 / SR), 60, 0, 0, 0, 1, 0, 0, 0, 0, len(x) - 1, 0, 0)
    blocos += b"data" + struct.pack("<I", len(pcm)) + pcm
    with open(os.path.join(SAIDA, nome + ".wav"), "wb") as w:
        w.write(b"RIFF" + struct.pack("<I", 4 + len(blocos)) + b"WAVE" + blocos)


def le(nome):
    with wave.open(os.path.join(SAIDA, nome + ".wav"), "rb") as w:
        return np.frombuffer(w.readframes(w.getnframes()), "<i2") / 32768.0


def mede(nome):
    x = le(nome)
    f = np.fft.rfftfreq(len(x), 1 / SR)
    P = np.abs(np.fft.rfft(x)) ** 2
    oit = [10 * np.log10(P[(f >= c / 1.414) & (f < c * 1.414)].sum() + 1e-9) for c in (31, 63, 125, 250, 500, 1000, 2000, 4000, 8000, 16000)]
    oit = np.array(oit) - max(oit)
    salto = abs(x[0] - x[-1]) / (np.std(np.diff(x)) + 1e-9)
    print("%-18s %5.1f s  pico %5.1f dB  volume(A) %5.1f dB  crista %4.1f dB  emenda %s  | %s" % (
        nome, len(x) / SR, 20 * np.log10(np.max(np.abs(x))), volume(x), 20 * np.log10(np.max(np.abs(x)) / np.std(x)),
        ("%.1fx" % salto) if nome.endswith("_loop") else " -  ", " ".join("%4.0f" % v for v in oit)))


def folha(png):
    from PIL import Image, ImageDraw
    larg, alt = 620, 250
    cols = 3
    nomes = list(SONS)
    img = Image.new("RGB", (larg * cols, (alt + 18) * ((len(nomes) + cols - 1) // cols)))
    d = ImageDraw.Draw(img)
    for k, nome in enumerate(nomes):
        x = le(nome)
        N = 2048
        passo = max(1, (len(x) - N) // larg)
        q = np.stack([np.abs(np.fft.rfft(x[i * passo:i * passo + N] * np.hanning(N))) for i in range(min(larg, (len(x) - N) // passo))], 1)
        db = 20 * np.log10(q + 1e-6)
        y = np.geomspace(30, 20000, alt)[::-1]
        im = np.array([db[np.clip(int(v * N / SR), 1, N // 2)] for v in y])
        im = np.clip((im + 55) / 85, 0, 1)
        rgb = np.stack([np.clip(im * 1.8, 0, 1), np.clip(im * 1.8 - 0.6, 0, 1), np.clip(im * 2.5 - 1.6, 0, 1)], 2)
        p = ((k % cols) * larg, (k // cols) * (alt + 18))
        img.paste(Image.fromarray((rgb * 255).astype("uint8")), (p[0], p[1] + 18))
        d.text((p[0] + 4, p[1] + 3), "%s  %.1f s" % (nome, len(x) / SR), fill="white")
    img.save(png)


if __name__ == "__main__":
    pedidos = [a for a in sys.argv[1:] if not a.startswith("--")]
    ver = [a.split("=", 1)[1] for a in sys.argv[1:] if a.startswith("--ver=")]
    if "--medir" not in sys.argv and not ver or pedidos:
        os.makedirs(SAIDA, exist_ok=True)
        for i, (nome, faz) in enumerate(SONS.items()):
            if not pedidos or nome in pedidos:
                rng = np.random.default_rng(SEMENTES.get(nome, 40 + i))
                grava(nome, faz())
                mede(nome)
    else:
        if "--medir" in sys.argv:
            for nome in SONS:
                mede(nome)
    if ver:
        folha(ver[0])
