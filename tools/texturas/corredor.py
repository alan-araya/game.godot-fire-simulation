"""Texturas PBR do corredor do castelo (Python 3 + numpy + Pillow).

    python tools/texturas/corredor.py            # refaz tudo
    python tools/texturas/corredor.py parede     # só uma superfície (parede, piso, teto, fuligem)

Entrada: os albedos brutos gerados no Codex, em assets/textures/corredor/ref/<nome>_codex.png.
Saída, em assets/textures/corredor/ (2048 × 2048, um ladrilho = 2 m × 2 m, 1 px ≈ 1 mm):
- <nome>_albedo.png  cor (sRGB), sem emenda nos dois eixos;
- <nome>_normal.png  normal em convenção OpenGL (+Y para cima, como o Godot espera), linear;
- <nome>_orm.png     R = oclusão, G = rugosidade, B = metal (0), linear;
- fuligem.png        decalque RGBA (512 × 1024) da mancha de fuligem acima da tocha (procedural).
Prévias 2 × 2 (albedo, normal, ORM e o albedo iluminado pela normal) em build/texturas/.

Como funciona:
1. Emenda: se a borda do bruto não casa com a borda oposta, a imagem é trocada perto das
   bordas por ela mesma deslocada de meia imagem. A fronteira entre as duas é um corte de custo
   mínimo (programação dinâmica) dentro de uma faixa junto a cada borda, que prefere passar onde
   as duas imagens já se parecem e pelas juntas escuras; o corte é suavizado por poucos pixels.
2. Luz: tira o degradê de baixa frequência (a luz que sobrou no bruto), para o ladrilho não marcar.
3. Altura: razão entre a luminância e a média local (assim a fuligem, que é larga, não vira
   buraco), mais o volume suave de cada bloco. Junta e argamassa = escuro em relação à vizinhança,
   viram um vale fundo na altura (máscara de junta).
4. Normal, oclusão (vale em relação à média local, em duas escalas) e rugosidade (junta mais
   áspera que a pedra) saem da altura e da máscara. Todo filtro é periódico (FFT), então os mapas
   derivados também não têm emenda.
"""

import os
import sys

import numpy as np
from PIL import Image

AQUI = os.path.dirname(os.path.abspath(__file__))
RAIZ = os.path.normpath(os.path.join(AQUI, "..", ".."))
SAIDA = os.path.join(RAIZ, "assets", "textures", "corredor")
REF = os.path.join(SAIDA, "ref")
PREVIA = os.path.join(RAIZ, "build", "texturas")

N = 2048  # lado do ladrilho em px (2 m)

# Parâmetros por superfície.
#   junta_lim: (início, fim) da máscara de junta sobre "quanto mais escuro que a vizinhança"
#   linhas / linha_comp: a junta tem de continuar por ~linha_comp px numa de `linhas` direções
#     (2 = horizontal e vertical); descarta manchas escuras isoladas. anis: peso que desconta
#     manchas redondas (fuligem) quando há muitas direções
#   junta_sigma: desfoque (px) antes de procurar junta, para os poros não virarem junta
#   borda_min / faixa: onde fica o corte da emenda (ver tornar_sem_emenda)
#   prof_junta: profundidade da junta em px (1 px ≈ 1 mm) para o mapa de normais
#   relevo: altura do volume do bloco e do detalhe, em px
#   rug_pedra / rug_junta: rugosidade base; rug_var: variação pela textura
SUPERFICIES = {
    "parede": dict(
        junta_lim=(0.22, 0.40), linhas=2, linha_comp=28.0, junta_sigma=3.0, borda_min=230, faixa=0.24, prof_junta=22.0, relevo=10.0, detalhe=1.8,
        rug_pedra=0.80, rug_junta=0.96, rug_var=0.10, ao_forca=1.1, delight=0.85,
    ),
    "piso": dict(
        junta_lim=(0.12, 0.24), linhas=2, linha_comp=28.0, junta_sigma=3.0, borda_min=230, faixa=0.24, prof_junta=12.0, relevo=5.0, detalhe=1.2,
        rug_pedra=0.62, rug_junta=0.97, rug_var=0.12, ao_forca=0.9, delight=0.85,
    ),
    "teto": dict(
        junta_lim=(0.25, 0.40), linhas=6, linha_comp=26.0, anis=0.6, junta_sigma=3.0, borda_min=230, faixa=0.24, prof_junta=18.0, relevo=12.0, detalhe=2.2,
        rug_pedra=0.86, rug_junta=0.96, rug_var=0.08, ao_forca=1.1, delight=0.6,
    ),
}


# ---------------------------------------------------------------- utilidades

def srgb_para_linear(c):
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def luminancia(rgb):
    return rgb[..., 0] * 0.2126 + rgb[..., 1] * 0.7152 + rgb[..., 2] * 0.0722


def desfoque(img, sigma):
    """Gaussiana periódica (a imagem é tratada como ladrilho) via FFT."""
    if sigma <= 0:
        return img
    h, w = img.shape[:2]
    fy = np.fft.fftfreq(h)[:, None]
    fx = np.fft.rfftfreq(w)[None, :]
    g = np.exp(-2.0 * (np.pi * sigma) ** 2 * (fx * fx + fy * fy))
    if img.ndim == 2:
        return np.fft.irfft2(np.fft.rfft2(img) * g, s=(h, w))
    return np.stack([desfoque(img[..., c], sigma) for c in range(img.shape[2])], axis=-1)


def desfoque_orientado(img, s_ao_longo, s_atravessado, angulo):
    """Gaussiana periódica alongada na direção `angulo` (radianos, 0 = horizontal)."""
    h, w = img.shape
    fy = np.fft.fftfreq(h)[:, None]
    fx = np.fft.rfftfreq(w)[None, :]
    c, s_ = np.cos(angulo), np.sin(angulo)
    u = fx * c + fy * s_
    v = -fx * s_ + fy * c
    g = np.exp(-2.0 * np.pi ** 2 * ((s_ao_longo * u) ** 2 + (s_atravessado * v) ** 2))
    return np.fft.irfft2(np.fft.rfft2(img) * g, s=(h, w))


def sstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def carregar(caminho, tamanho=N):
    im = Image.open(caminho).convert("RGB")
    if im.size != (tamanho, tamanho):
        # recorta no quadrado central e redimensiona
        w, h = im.size
        s = min(w, h)
        im = im.crop(((w - s) // 2, (h - s) // 2, (w - s) // 2 + s, (h - s) // 2 + s))
        im = im.resize((tamanho, tamanho), Image.LANCZOS)
    return np.asarray(im, dtype=np.float64) / 255.0


def gravar(arr, caminho, modo="RGB"):
    a = np.clip(np.rint(arr * 255.0), 0, 255).astype(np.uint8)
    Image.fromarray(a, modo).save(caminho, optimize=True)


def emenda_relativa(img):
    """Diferença na emenda (última coluna/linha contra a primeira) dividida pela diferença
    típica entre colunas/linhas vizinhas. ~1 = sem emenda visível."""
    # meia resolução: os brutos do Codex foram ampliados 2× e as colunas vêm aos pares
    l = luminancia(img)
    l = 0.25 * (l[0::2, 0::2] + l[1::2, 0::2] + l[0::2, 1::2] + l[1::2, 1::2])
    dx = np.abs(np.diff(l, axis=1)).mean()
    dy = np.abs(np.diff(l, axis=0)).mean()
    ex = np.abs(l[:, -1] - l[:, 0]).mean()
    ey = np.abs(l[-1, :] - l[0, :]).mean()
    return max(ex / dx, ey / dy)


# ---------------------------------------------------------------- emenda

def _corte_minimo(custo, salto=40):
    """Caminho de cima para baixo de custo mínimo (uma coluna por linha). De uma linha para a
    seguinte o caminho pode andar até `salto` colunas, pagando o custo das colunas que
    atravessa: assim ele consegue seguir uma junta horizontal até a próxima junta vertical."""
    h, w = custo.shape
    acum = custo[0].copy()
    de = np.zeros((h, w), dtype=np.int16)
    j = np.arange(w)
    for r in range(1, h):
        cs = np.r_[0.0, np.cumsum(custo[r])]
        melhor = np.full(w, np.inf)
        arg = np.zeros(w, dtype=np.int16)
        for k in range(-salto, salto + 1):
            src = j + k
            ok = (src >= 0) & (src < w)
            lo = np.minimum(j, src)
            hi = np.maximum(j, src)
            cand = np.full(w, np.inf)
            cand[ok] = acum[src[ok]] + cs[hi[ok] + 1] - cs[lo[ok]]
            m = cand < melhor
            melhor[m] = cand[m]
            arg[m] = k
        acum = melhor
        de[r] = arg
    cam = np.zeros(h, dtype=np.int64)
    cam[-1] = int(np.argmin(acum))
    for r in range(h - 1, 0, -1):
        cam[r - 1] = np.clip(cam[r] + de[r, cam[r]], 0, w - 1)
    return cam


def _relativo(img):
    """Luminância dividida pela média local: junta ~0,5 a 0,8, pedra ~1."""
    l = desfoque(luminancia(img), 1.5)
    return l / np.maximum(desfoque(l, 40.0), 1e-4)


def _sem_emenda_x(img, faixa, borda_min, peso_dif):
    """Emenda só no eixo x: troca as faixas da esquerda e da direita pela imagem deslocada de
    meia largura (cujas bordas são o meio da original, contínuo de um lado para o outro).
    O corte corre pelas juntas (onde uma das duas imagens é escura em relação à vizinhança) e,
    junto dele, fica o pixel mais escuro das duas: a fronteira vira uma junta inteira."""
    h, w = img.shape[:2]
    a = img
    b = np.roll(img, w // 2, axis=1)
    ra, rb = _relativo(a), _relativo(b)
    junta = np.minimum(ra, rb)
    dif = desfoque(np.abs(a - b).sum(axis=2), 2.0)
    custo = junta ** 4 + peso_dif * dif
    bw = borda_min + int(faixa * w)
    col = np.arange(w)[None, :]
    c_esq = _corte_minimo(custo[:, borda_min:bw]) + borda_min
    c_dir = _corte_minimo(custo[:, w - bw:w - borda_min]) + (w - bw)
    mascara = ((col < c_esq[:, None]) | (col > c_dir[:, None])).astype(np.float64)  # 1 = usa b
    # fronteira estreita onde ela passa por junta e larga onde atravessa pedra (lá não há junta
    # para esconder a troca, então a troca vira um degradê)
    na_pedra = sstep(0.85, 0.97, desfoque(junta, 4.0))
    m = desfoque(mascara, 2.0) * (1.0 - na_pedra) + desfoque(mascara, 14.0) * na_pedra
    m = np.clip(m, 0.0, 1.0)
    m[:, :borda_min - 8] = 1.0
    m[:, w - (borda_min - 8):] = 1.0
    out = a * (1.0 - m[..., None]) + b * m[..., None]
    # perto do corte, onde uma das duas tem junta, fica a mais escura (a junta continua inteira)
    perto = np.clip(desfoque(mascara, 5.0), 0.0, 1.0)
    perto = sstep(0.0, 0.25, np.minimum(perto, 1.0 - perto))
    perto[:, :borda_min - 8] = 0.0
    perto[:, w - (borda_min - 8):] = 0.0
    escolha = np.where((rb < ra)[..., None], b, a)
    peso = perto * sstep(0.95, 0.80, junta)
    return out * (1.0 - peso[..., None]) + escolha * peso[..., None]


def tornar_sem_emenda(img, faixa=0.24, borda_min=230, peso_dif=0.3):
    """Torna a imagem um ladrilho: primeiro no eixo x, depois no y (sobre o resultado do x).
    Em cada eixo, as faixas junto às bordas viram a imagem deslocada de meia imagem, com a
    fronteira num corte de custo mínimo dentro de uma faixa de `faixa` × lado que começa a
    `borda_min` px da borda (até `borda_min` px da borda é sempre a imagem deslocada). Em dois
    passes separados, a sujeira de borda de um eixo nunca vai parar na borda do outro."""
    x = _sem_emenda_x(img, faixa, borda_min, peso_dif)
    y = _sem_emenda_x(np.transpose(x, (1, 0, 2)), faixa, borda_min, peso_dif)
    return np.ascontiguousarray(np.transpose(y, (1, 0, 2)))


# ---------------------------------------------------------------- mapas

def tirar_luz(rgb, forca):
    """Remove o degradê de luz de baixa frequência (escala de ~1/3 do ladrilho)."""
    lin = srgb_para_linear(rgb)
    l = luminancia(lin)
    baixa = desfoque(l, N / 6.0)
    fator = (l.mean() / np.maximum(baixa, 1e-4)) ** forca
    lin = np.clip(lin * fator[..., None], 0.0, 1.0)
    return np.where(lin <= 0.0031308, lin * 12.92, 1.055 * lin ** (1 / 2.4) - 0.055)


def mapas(rgb, p):
    l = luminancia(srgb_para_linear(rgb))
    # escurecimento relativo à vizinhança (razão: a fuligem larga some, a junta estreita fica).
    # A luminância é suavizada antes, para os poros escuros da pedra não virarem junta.
    l_suave = desfoque(l, p["junta_sigma"])
    viz = desfoque(l, 40.0)
    escuro_rel = 1.0 - l_suave / np.maximum(viz, 1e-4)
    junta = sstep(p["junta_lim"][0], p["junta_lim"][1], escuro_rel)
    if p.get("linhas"):
        # junta é linha; mancha escura isolada (marca de cinzel, poro, fuligem) não é. Fica só o
        # que continua ao longo de uma das `linhas` direções (2 = horizontal e vertical).
        k = p["linhas"]
        resp = np.array([desfoque_orientado(junta, p["linha_comp"], 3.0, np.pi * i / k)
                         for i in range(k)])
        # anis > 0: desconta a resposta na direção mais fraca (mancha redonda responde igual
        # em todas as direções; linha, só na dela)
        ao_longo = resp.max(axis=0) - p.get("anis", 0.0) * resp.min(axis=0)
        # a máscara de "é linha" é alargada um pouco, para a junta não sair afinada
        e_linha = np.clip(desfoque(sstep(0.25, 0.50, ao_longo), 4.0) * 1.8, 0.0, 1.0)
        junta = junta * e_linha
    junta = np.clip(desfoque(junta, 1.5), 0.0, 1.0)

    # volume suave de cada bloco: longe da junta = mais alto (distância aproximada por desfoques)
    longe = 1.0 - np.clip(desfoque(junta, 10.0) * 2.0, 0.0, 1.0)
    longe = 0.5 * longe + 0.5 * (1.0 - np.clip(desfoque(junta, 30.0) * 2.5, 0.0, 1.0))
    # detalhe da superfície (lascas do cinzel, desgaste), normalizado e sem o grão de pixel
    l1 = desfoque(l, 1.5)
    det = np.log(np.maximum(l1, 1e-4)) - np.log(np.maximum(desfoque(l, 12.0), 1e-4))
    det = np.clip(det / (det.std() + 1e-6), -3, 3)

    macro = p["relevo"] * longe - p["prof_junta"] * junta
    altura_px = macro + p["detalhe"] * det

    # normal (OpenGL: +Y = para cima na imagem). y da imagem cresce para baixo.
    ddx = (np.roll(altura_px, -1, axis=1) - np.roll(altura_px, 1, axis=1)) * 0.5
    ddy = (np.roll(altura_px, -1, axis=0) - np.roll(altura_px, 1, axis=0)) * 0.5
    n = np.stack([-ddx, ddy, np.ones_like(ddx)], axis=-1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    normal = n * 0.5 + 0.5

    # oclusão: quanto o ponto está abaixo da média local (relevo grande: junta e borda do bloco),
    # mais um pouco das cavidades pequenas
    esc = p["prof_junta"] + p["relevo"]
    cav = (np.clip(desfoque(macro, 18.0) - macro, 0, None) / esc * 1.6
           + np.clip(desfoque(altura_px, 4.0) - altura_px, 0, None) / esc * 0.8)
    ao = np.clip(1.0 - p["ao_forca"] * cav, 0.35, 1.0)

    # rugosidade: junta mais áspera; na pedra, partes mais claras (gastas/lisas) um pouco menos
    var = desfoque(l / np.maximum(viz, 1e-4) - 1.0, 3.0)
    var = np.clip(var / (var.std() + 1e-6), -2.5, 2.5)
    rug = (p["rug_pedra"] * (1.0 - junta) + p["rug_junta"] * junta
           - p["rug_var"] * 0.4 * var * (1.0 - junta))
    rug = np.clip(rug, 0.35, 1.0)

    orm = np.stack([ao, rug, np.zeros_like(ao)], axis=-1)
    return normal, orm, junta


def previa(nome, albedo, normal, orm):
    """Prévia 2 × 2 de cada mapa (reduzida) e o albedo iluminado de lado pela normal."""
    def ladrilho(x):
        t = np.concatenate([x, x], axis=1)
        t = np.concatenate([t, t], axis=0)
        im = Image.fromarray(np.clip(np.rint(t * 255), 0, 255).astype(np.uint8), "RGB")
        return im.resize((1024, 1024), Image.LANCZOS)

    n = normal * 2.0 - 1.0
    luz = np.array([-0.55, 0.55, 0.63])
    luz /= np.linalg.norm(luz)
    difuso = np.clip((n * luz).sum(-1), 0, 1)
    lin = srgb_para_linear(albedo) * (0.08 + 1.1 * difuso[..., None]) * orm[..., :1]
    lit = np.where(lin <= 0.0031308, lin * 12.92, 1.055 * np.clip(lin, 0, 1) ** (1 / 2.4) - 0.055)

    painel = Image.new("RGB", (2048 + 8, 2048 + 8), (255, 0, 255))
    painel.paste(ladrilho(albedo), (0, 0))
    painel.paste(ladrilho(normal), (1032, 0))
    painel.paste(ladrilho(orm), (0, 1032))
    painel.paste(ladrilho(lit), (1032, 1032))
    os.makedirs(PREVIA, exist_ok=True)
    painel.save(os.path.join(PREVIA, f"previa_{nome}.png"))
    # emenda de perto: centro do 2 × 2 (onde as quatro cópias se encontram) em tamanho real
    t = np.concatenate([lit, lit], axis=1)
    t = np.concatenate([t, t], axis=0)
    gravar(t[N - 512:N + 512, N - 512:N + 512], os.path.join(PREVIA, f"previa_{nome}_emenda.png"))


def superficie(nome):
    p = SUPERFICIES[nome]
    bruto = os.path.join(REF, f"{nome}_codex.png")
    rgb = carregar(bruto)
    e0 = emenda_relativa(rgb)
    # Sempre refaz a emenda: o Codex devolve "sem emenda" espelhando e misturando ~200 px junto
    # às bordas (a borda casa, mas fica um reflexo visível). A faixa trocada começa depois disso.
    rgb = tornar_sem_emenda(rgb, faixa=p["faixa"], borda_min=p["borda_min"])
    rgb = tirar_luz(rgb, p["delight"])
    e1 = emenda_relativa(rgb)
    normal, orm, junta = mapas(rgb, p)
    gravar(rgb, os.path.join(SAIDA, f"{nome}_albedo.png"))
    gravar(normal, os.path.join(SAIDA, f"{nome}_normal.png"))
    gravar(orm, os.path.join(SAIDA, f"{nome}_orm.png"))
    previa(nome, rgb, normal, orm)
    Image.fromarray(np.rint(junta * 255).astype(np.uint8)).resize((1024, 1024), Image.LANCZOS).save(
        os.path.join(PREVIA, f"previa_{nome}_junta.png"))
    print(f"{nome}: emenda {e0:.2f} -> {e1:.2f} (1 = sem emenda); junta {junta.mean() * 100:.1f}% da área; "
          f"rugosidade média {orm[..., 1].mean():.2f}; oclusão média {orm[..., 0].mean():.2f}")


# ---------------------------------------------------------------- fuligem

def ruido(shape, sigma, semente, esticar_y=1.0):
    rng = np.random.default_rng(semente)
    r = rng.standard_normal(shape)
    h, w = shape
    fy = np.fft.fftfreq(h)[:, None] * esticar_y
    fx = np.fft.rfftfreq(w)[None, :]
    g = np.exp(-2.0 * (np.pi * sigma) ** 2 * (fx * fx + fy * fy))
    x = np.fft.irfft2(np.fft.rfft2(r) * g, s=shape)
    return x / (x.std() + 1e-9)


def fuligem():
    """Mancha vertical: estreita e mais densa logo acima da chama (embaixo), larga e rala em
    cima, com estrias verticais. Alfa 0 em toda a borda da imagem."""
    w, h = 512, 1024
    y = np.linspace(0.0, 1.0, h)[:, None]  # 0 = topo, 1 = base (a tocha fica logo abaixo)
    x = np.linspace(-1.0, 1.0, w)[None, :]
    s = 1.0 - y  # 0 na base, 1 no topo

    # meia-largura (fração da meia-largura da imagem): 0,14 na base, 0,85 no topo
    larg = 0.14 + 0.71 * s ** 0.8
    # desvio lateral suave da coluna (a fumaça não sobe reta)
    desvio = 0.06 * ruido((h, 1), 120.0, 7)[:, :1] * s
    u = (x - desvio) / larg
    perfil = np.exp(-(u ** 2) * 1.3)

    # densidade: forte em baixo, rala em cima; sumindo na base (chama) e no topo
    dens = (0.60 + 0.40 * (1.0 - s) ** 1.2) * sstep(0.0, 0.10, s) * sstep(1.0, 0.80, s)

    # estrias verticais e manchas
    estrias = ruido((h, w), 5.0, 11, esticar_y=10.0)
    manchas = ruido((h, w), 22.0, 13)
    fino = ruido((h, w), 2.0, 17)
    var = 1.0 + 0.25 * estrias + 0.20 * manchas + 0.04 * fino
    # bordas recortadas pelo ruido
    perfil = perfil * sstep(0.0, 0.25, perfil + 0.12 * manchas)

    # 1 - exp: a fuligem acumula como camada (satura devagar no miolo, espalha nas bordas)
    alfa = 0.93 * (1.0 - np.exp(-2.8 * np.clip(perfil * dens * var, 0.0, None)))
    # garante transparência na moldura
    bx = sstep(0.0, 0.06, 1.0 - np.abs(x))
    alfa *= bx
    alfa[:2, :] = 0
    alfa[-2:, :] = 0
    alfa[:, :2] = 0
    alfa[:, -2:] = 0

    # cor: preto-amarronzado, um pouco mais marrom nas bordas ralas
    t = np.clip(alfa / 0.9, 0, 1)[..., None]
    marrom = np.array([0.20, 0.13, 0.08])
    preto = np.array([0.045, 0.035, 0.03])
    cor = marrom * (1 - t) + preto * t
    rgba = np.concatenate([cor * np.ones((h, w, 1)), alfa[..., None]], axis=-1)
    gravar(rgba, os.path.join(SAIDA, "fuligem.png"), "RGBA")

    # prévia: o decalque sobre a parede (se já existir)
    parede = os.path.join(SAIDA, "parede_albedo.png")
    if os.path.exists(parede):
        fundo = Image.open(parede).convert("RGBA").resize((1024, 1024), Image.LANCZOS)
        dec = Image.open(os.path.join(SAIDA, "fuligem.png")).resize((256, 512), Image.LANCZOS)
        for cx in (256, 768):
            fundo.alpha_composite(dec, (cx - 128, 380))
        os.makedirs(PREVIA, exist_ok=True)
        fundo.convert("RGB").save(os.path.join(PREVIA, "previa_fuligem.png"))
    print(f"fuligem: {w}×{h}, alfa máx {alfa.max():.2f}, borda {alfa[0].max() + alfa[:, 0].max():.2f}")


def main():
    os.makedirs(SAIDA, exist_ok=True)
    os.makedirs(PREVIA, exist_ok=True)
    # build/ fica dentro do projeto: sem isto o editor do Godot importaria as prévias
    open(os.path.join(PREVIA, ".gdignore"), "a").close()
    alvos = sys.argv[1:] or ["parede", "piso", "teto", "fuligem"]
    for a in alvos:
        if a == "fuligem":
            fuligem()
        else:
            superficie(a)


if __name__ == "__main__":
    main()
