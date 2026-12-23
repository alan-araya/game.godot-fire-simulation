"""Texturas PBR dos cenários do AnyFire (Python 3 + numpy + Pillow).

    python tools/modelos/anyfire_cenario/texturas.py            # refaz tudo
    python tools/modelos/anyfire_cenario/texturas.py casca feno # só algumas

Entrada: ref/<nome>.jpg, albedos gerados no Codex (GPT image) com luz chapada, mais duas texturas que o projeto já
tinha (madeira lavrada da tora, ferro forjado da tocha).
Saída:
- build/tex/<nome>_{albedo,normal,orm}.jpg (1024 px): vão embutidas nos .glb pelos scripts de modelagem;
- build/tex/<nome>_altura.png: altura usada para deslocar a malha (casca, pedra);
- assets/textures/anyfire/{meadow,dirt,concrete}_{albedo,normal,orm}.png (2048 px): chão;
- build/repete_<nome>.png: ladrilho 3 × 3 iluminado pela normal, para procurar emenda e repetição.

ORM = oclusão, rugosidade, metal. Normal em convenção OpenGL (+Y para cima). A emenda usa o corte de custo mínimo de
tools/texturas/corredor.py. Todos os filtros são periódicos (FFT), então os mapas derivados também não têm emenda.
"""

import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

sys.dont_write_bytecode = True
AQUI = os.path.dirname(os.path.abspath(__file__))
RAIZ = os.path.normpath(os.path.join(AQUI, "..", "..", ".."))
sys.path.insert(0, os.path.join(RAIZ, "tools", "texturas"))
import corredor as cor  # noqa: E402

REF = os.path.join(AQUI, "ref")
TEX = os.path.join(AQUI, "build", "tex")
CHAO = os.path.join(RAIZ, "assets", "textures", "anyfire")

# emenda: sem nada = corte onde as duas imagens se parecem; "junta" = o de corredor.py, que segue juntas escuras; "trama" (recorta num número inteiro de fios e funde uma faixa estreita)
# fino / medio / largo: relevo em px (na resolução de saída) de cada faixa de detalhe da luminância
# rug, rug_var: rugosidade base e quanto o claro/escuro mexe nela; ao: força da oclusão
# sat, gama, tom: ajuste de cor; luz: quanto tirar do degradê de luz
SUP = {
    "palha_teto": dict(emenda="junta", fino=1.3, medio=4.0, largo=5.0, rug=0.92, rug_var=0.05, ao=0.9, sat=0.9, gama=1.05),
    "reboco": dict(fino=0.7, medio=1.8, largo=3.0, rug=0.90, rug_var=0.05, ao=0.7),
    "pedra_seca": dict(emenda="junta", fino=1.0, medio=3.0, largo=16.0, rug=0.84, rug_var=0.08, ao=1.0),
    "casca": dict(fino=1.5, medio=6.0, largo=9.0, rug=0.92, rug_var=0.05, ao=1.1),
    "feno": dict(fino=1.6, medio=5.0, largo=4.0, rug=0.88, rug_var=0.08, ao=1.1, sat=0.80, gama=1.12),
    "juta": dict(emenda="trama", fino=1.6, medio=3.0, largo=0.5, rug=0.95, rug_var=0.03, ao=1.0, sat=0.9),
    "tabua": dict(fino=0.6, medio=1.1, largo=0.7, rug=0.80, rug_var=0.10, ao=0.7),
    "carvalho": dict(fino=1.0, medio=3.0, largo=5.0, rug=0.78, rug_var=0.10, ao=0.9, sat=0.85, gama=1.55,
                     tom=(1.0, 0.88, 0.74)),
    "madeira_seca": dict(fino=1.2, medio=4.0, largo=6.0, rug=0.88, rug_var=0.06, ao=1.0, sat=0.42, gama=0.92),
    "rocha": dict(fino=1.0, medio=3.0, largo=6.0, rug=0.84, rug_var=0.08, ao=0.8),
    "calcario": dict(fino=1.0, medio=2.5, largo=4.0, rug=0.86, rug_var=0.06, ao=0.8),
    "ferro": dict(fino=0.6, medio=1.6, largo=3.0, rug=0.55, rug_var=0.10, ao=0.5, metal=0.85, gama=0.85),
    "campo": dict(saida="meadow", lado=2048, fino=1.4, medio=3.5, largo=4.0, rug=0.93, rug_var=0.04, ao=1.0,
                  sat=0.80, gama=1.08, tom=(1.06, 1.0, 0.92), luz=1.0),
    "terra": dict(saida="dirt", lado=2048, fino=1.3, medio=4.0, largo=6.0, rug=0.92, rug_var=0.05, ao=0.9, luz=1.0),
    "concreto": dict(saida="concrete", lado=2048, fino=0.7, medio=1.2, largo=1.0, rug=0.86, rug_var=0.08, ao=0.6,
                     luz=0.85, escala_luz=22.0, manchas=0.65),
}
ORIGEM = {
    "carvalho": os.path.join(RAIZ, "assets", "models", "tora", "ref", "madeira_lavrada.png"),
    "madeira_seca": os.path.join(RAIZ, "assets", "models", "tora", "ref", "madeira_lavrada.png"),
    "ferro": os.path.join(RAIZ, "assets", "models", "tocha", "ref", "ferro_forjado.png"),
}


def para_srgb(lin):
    lin = np.clip(lin, 0, 1)
    return np.where(lin <= 0.0031308, lin * 12.92, 1.055 * lin ** (1 / 2.4) - 0.055)


def abrir(caminho):
    return np.asarray(Image.open(caminho).convert("RGB"), dtype=np.float64) / 255.0


def redimensionar(img, lado):
    """Redimensiona um ladrilho sem criar emenda (margem periódica antes do filtro)."""
    h, w = img.shape[:2]
    if h == lado and w == lado:
        return img
    m = 32
    t = np.pad(img, ((m, m), (m, m)) + ((0, 0),) * (img.ndim - 2), mode="wrap")
    canais = [np.asarray(Image.fromarray(t[..., c].astype(np.float32), "F").resize(
        (lado, lado), Image.LANCZOS, box=(m, m, m + w, m + h))) for c in range(img.shape[2])]
    return np.clip(np.stack(canais, axis=-1).astype(np.float64), 0, 1)


def emenda_trama(img, faixa=48):
    """Tecido: escolhe o recorte em que o começo casa com o fim (fios alinhados) e funde uma faixa estreita."""
    def eixo(a):
        l = cor.luminancia(a)
        n = l.shape[1]
        ini = l[:, :faixa]
        melhor = min(range(int(n * 0.72), n - faixa), key=lambda k: np.abs(l[:, k:k + faixa] - ini).mean())
        t = cor.sstep(0, 1, np.linspace(0, 1, faixa))[None, :, None]
        out = a[:, :melhor].copy()
        out[:, :faixa] = a[:, melhor:melhor + faixa] * (1 - t) + a[:, :faixa] * t
        return out
    x = eixo(img)
    return np.transpose(eixo(np.transpose(x, (1, 0, 2))), (1, 0, 2))


def _corte_x(a, faixa, borda):
    """Troca as bordas esquerda e direita pela imagem deslocada de meia largura, com a fronteira onde as duas mais se
    parecem. Sem escolher o pixel mais escuro (isso é bom para junta de pedra e ruim para palha, veio e grama)."""
    h, w = a.shape[:2]
    b = np.roll(a, w // 2, axis=1)
    dif = cor.desfoque(np.abs(a - b).sum(axis=2), 1.2) ** 1.5 + 0.02
    bw = borda + int(faixa * w)
    col = np.arange(w)[None, :]
    e = cor._corte_minimo(dif[:, borda:bw], salto=24) + borda
    d = cor._corte_minimo(dif[:, w - bw:w - borda], salto=24) + (w - bw)
    m = ((col < e[:, None]) | (col > d[:, None])).astype(np.float64)
    m = np.clip(cor.desfoque(m, 1.6), 0, 1)[..., None]
    return a * (1 - m) + b * m


def emenda_geral(img, faixa=0.26):
    borda = int(img.shape[0] * 0.11)
    x = _corte_x(img, faixa, borda)
    return np.ascontiguousarray(np.transpose(_corte_x(np.transpose(x, (1, 0, 2)), faixa, borda), (1, 0, 2)))


def tirar_luz(rgb, forca, escala=7.0):
    lin = cor.srgb_para_linear(rgb)
    l = cor.luminancia(lin)
    baixa = cor.desfoque(l, rgb.shape[0] / escala)
    return para_srgb(lin * ((l.mean() / np.maximum(baixa, 1e-4)) ** forca)[..., None])


def ajustar_cor(rgb, p):
    lin = cor.srgb_para_linear(rgb)
    l = cor.luminancia(lin)[..., None]
    lin = np.clip(l + (lin - l) * p.get("sat", 1.0), 0, 1)
    media = lin.mean()
    lin = lin * np.array(p.get("tom", (1, 1, 1)))
    return np.clip(para_srgb(np.clip(lin, 0, 1)), 0, 1) ** p.get("gama", 1.0)


def normalizado(x, lim=2.5):
    return np.clip((x - x.mean()) / (x.std() + 1e-6), -lim, lim)


def mapas(rgb, p):
    """Altura a partir da luminância em três faixas (escuro = fundo), e dela a normal, a oclusão e a rugosidade."""
    n = rgb.shape[0]
    e = n / 1024.0
    l = np.log(np.maximum(cor.luminancia(cor.srgb_para_linear(rgb)), 0.004))
    b1, b3, b10, b45 = (cor.desfoque(l, s * e) for s in (0.7, 3.0, 10.0, 45.0))
    fino, medio, largo = normalizado(b1 - b3), normalizado(b3 - b10), normalizado(b10 - b45)
    alt = p["fino"] * fino * 0.5 + p["medio"] * medio * 0.5 + p["largo"] * largo * 0.5
    dx = (np.roll(alt, -1, 1) - np.roll(alt, 1, 1)) * 0.5
    dy = (np.roll(alt, -1, 0) - np.roll(alt, 1, 0)) * 0.5
    nor = np.stack([-dx, dy, np.ones_like(dx)], -1)
    nor /= np.linalg.norm(nor, axis=-1, keepdims=True)
    esc = alt.std() * 2 + 1e-6
    cav = np.clip(cor.desfoque(alt, 14 * e) - alt, 0, None) / esc + 0.5 * np.clip(cor.desfoque(alt, 4 * e) - alt, 0, None) / esc
    ao = np.clip(1.0 - 0.45 * p["ao"] * cav, 0.3, 1.0)
    rug = np.clip(p["rug"] - p["rug_var"] * normalizado(b1 - b10, 2) * 0.5, 0.2, 1.0)
    metal = np.full_like(ao, p.get("metal", 0.0))
    return nor * 0.5 + 0.5, np.stack([ao, rug, metal], -1), alt


def img8(a):
    return Image.fromarray(np.clip(np.rint(a * 255), 0, 255).astype(np.uint8))


def repeticao(nome, alb, nor, orm):
    """3 × 3 iluminado de lado pela normal."""
    n = nor * 2 - 1
    luz = np.array([-0.5, 0.5, 0.7])
    luz /= np.linalg.norm(luz)
    lin = cor.srgb_para_linear(alb) * (0.25 + 1.0 * np.clip((n * luz).sum(-1), 0, 1))[..., None] * orm[..., :1]
    lit = img8(para_srgb(lin)).resize((420, 420), Image.LANCZOS)
    W = Image.new("RGB", (1260, 1260))
    for i in range(9):
        W.paste(lit, ((i % 3) * 420, (i // 3) * 420))
    W.save(os.path.join(AQUI, "build", f"repete_{nome}.png"))


def superficie(nome):
    p = SUP[nome]
    rgb = abrir(ORIGEM.get(nome, os.path.join(REF, nome + ".jpg")))
    e0 = cor.emenda_relativa(rgb[:rgb.shape[0] // 2 * 2, :rgb.shape[1] // 2 * 2])
    if p.get("emenda") == "trama":
        rgb = emenda_trama(rgb)
        rgb = redimensionar(rgb, 1024) if rgb.shape[0] == rgb.shape[1] else np.asarray(
            Image.fromarray((rgb * 255).astype(np.uint8)).resize((1024, 1024), Image.LANCZOS), dtype=np.float64) / 255
    elif p.get("emenda") == "junta":
        rgb = cor.tornar_sem_emenda(rgb, faixa=0.24, borda_min=int(rgb.shape[0] * 0.11))
    else:
        rgb = emenda_geral(rgb)
    lado = p.get("lado", 1024)
    rgb = redimensionar(rgb, lado)
    rgb = ajustar_cor(tirar_luz(rgb, p.get("luz", 0.8), p.get("escala_luz", 7.0)), p)
    if p.get("manchas"):      # manchas médias (10 a 30 cm) denunciam a repetição num piso liso: baixa o contraste delas
        rgb = tirar_luz(rgb, p["manchas"], 110.0)
    if lado == 2048:
        # o bruto tem 1254 px: realça o detalhe fino que a ampliação amolece
        rgb = np.clip(rgb + 0.55 * (rgb - cor.desfoque(rgb, 1.3)), 0, 1)
    nor, orm, alt = mapas(rgb, p)
    if "saida" in p:
        os.makedirs(CHAO, exist_ok=True)
        s = os.path.join(CHAO, p["saida"])
        # paleta de 256 cores no albedo e 5 a 6 bits por canal no resto: não aparece (a textura é toda detalhe, e o Godot
        # ainda comprime em BC) e corta o PNG pela metade
        img8(rgb).quantize(256, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE).save(s + "_albedo.png", optimize=True)
        img8(np.round(nor * 42) / 42).save(s + "_normal.png", optimize=True)
        img8(np.round(orm * 31) / 31).save(s + "_orm.png", optimize=True)
    else:
        s = os.path.join(TEX, nome)
        img8(rgb).save(s + "_albedo.jpg", quality=90)
        img8(nor).save(s + "_normal.jpg", quality=78, subsampling=0)
        img8(orm).save(s + "_orm.jpg", quality=84, subsampling=0)
        for mapa, a in (("albedo", rgb), ("normal", nor), ("orm", orm)):     # meia resolução, para peças pequenas
            img8(a).resize((512, 512), Image.LANCZOS).save(os.path.join(TEX, "meia", f"{nome}_{mapa}.jpg"), quality=86, subsampling=0)
        a = np.clip(cor.desfoque(alt, 3.0) / (alt.std() * 5) + 0.5, 0, 1)
        img8(a).save(s + "_altura.png")
    repeticao(nome, rgb, nor, orm)
    print(f"{nome}: emenda {e0:.2f} -> {cor.emenda_relativa(rgb):.2f}; cor média {(rgb.mean((0, 1)) * 255).round()}")


# ---------------------------------------------------------------- folhas, palha solta, lenha, alvo, grama

def dilatar_cor(rgb, alfa, passos=24):
    """Espalha a cor das bordas para dentro do transparente (o mipmap não puxa a cor do fundo)."""
    ok = alfa > 0.5
    c = rgb * ok[..., None]
    w = ok.astype(np.float64)
    media = c.sum((0, 1)) / max(w.sum(), 1)
    s = 1.0
    for _ in range(passos):
        cb = np.stack([cor.desfoque(c[..., i], s) for i in range(3)], -1)
        wb = cor.desfoque(w, s)
        novo = (~(w > 0)) & (wb > 0.02)
        c[novo] = cb[novo] / wb[novo][:, None]
        w[novo] = 1.0
        s = min(s * 1.25, 12)
    c[w == 0] = media
    return c


def normal_de_altura(alt):
    dx = (np.roll(alt, -1, 1) - np.roll(alt, 1, 1)) * 0.5
    dy = (np.roll(alt, -1, 0) - np.roll(alt, 1, 0)) * 0.5
    nor = np.stack([-dx, dy, np.ones_like(dx)], -1)
    return nor / np.linalg.norm(nor, axis=-1, keepdims=True) * 0.5 + 0.5


def folhas():
    """Atlas 2 × 2 de galhos de carvalho: tira o magenta do fundo e limpa a cor da borda."""
    im = Image.open(os.path.join(REF, "folhas.jpg")).convert("RGB")
    a = np.asarray(im, dtype=np.float64) / 255
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    # magenta: vermelho e azul bem acima do verde. A folha tem azul baixo; o fundo, azul ~1
    m = np.clip((np.minimum(r, b) - g), 0, 1)
    alfa = 1.0 - cor.sstep(0.05, 0.45, m)
    # tira o derrame de magenta: azul nunca passa do verde numa folha ou galho
    b2 = np.minimum(b, g * 0.75)
    r2 = np.minimum(r, np.maximum(g * 1.15, b2 * 1.6))
    rgb = np.stack([r2, g, b2], -1)
    alfa_nucleo = cor.sstep(0.55, 0.95, alfa)
    rgb = dilatar_cor(rgb, alfa_nucleo)
    p = dict(sat=0.82, gama=0.88, tom=(1.0, 0.98, 0.95))
    rgb = ajustar_cor(rgb, p)
    lado = 1024
    rgba = np.concatenate([rgb, alfa[..., None]], -1)
    ch = [np.asarray(Image.fromarray(rgba[..., i].astype(np.float32), "F").resize((lado, lado), Image.LANCZOS)) for i in range(4)]
    rgba = np.clip(np.stack(ch, -1), 0, 1)
    im = img8(rgba)
    im.quantize(256, method=Image.Quantize.FASTOCTREE, dither=Image.Dither.NONE).save(
        os.path.join(TEX, "folhas_albedo.png"), optimize=True)
    l = cor.luminancia(rgba[..., :3])
    alt = 5.0 * normalizado(cor.desfoque(l, 2.0) - cor.desfoque(l, 14.0)) * 0.5
    img8(normal_de_altura(alt)).save(os.path.join(TEX, "folhas_normal.jpg"), quality=88, subsampling=0)
    orm = np.stack([np.ones_like(l), np.full_like(l, 0.62) - 0.05 * normalizado(l), np.zeros_like(l)], -1)
    img8(orm).resize((512, 512), Image.LANCZOS).save(os.path.join(TEX, "folhas_orm.jpg"), quality=85)
    print("folhas: cobertura", round(float((rgba[..., 3] > 0.5).mean()), 3))


def _tufos(nome, L, S, celulas, fios, larg, abre, paleta, base_escura, saida, curva_s=0.45, raiz=0.10, alt_min=0.45):
    """Atlas (celulas = colunas × linhas) de tufos desenhados fio a fio, com alfa: palha solta e capim."""
    rng = np.random.default_rng(5)
    nc, nl = celulas
    folha = np.zeros((nl * L, nc * L, 4))
    alt = np.zeros((nl * L, nc * L))
    for q in range(nc * nl):
        im = Image.new("RGBA", (L * S, L * S), (0, 0, 0, 0))
        hm = Image.new("L", (L * S, L * S), 0)
        d, dh = ImageDraw.Draw(im), ImageDraw.Draw(hm)
        n = fios[q % len(fios)]
        for k in range(n):
            x = L * (0.5 + float(np.clip(rng.normal(0, raiz), -0.38, 0.38)))
            y = L * 0.998
            ang = rng.normal(0, abre) + (x / L - 0.5) * 0.9
            comp = L * rng.uniform(alt_min, 0.95)
            curva = rng.normal(0, curva_s)
            lg = rng.uniform(*larg)
            pts = []
            m = 14
            for i in range(m + 1):
                pts.append((x, y))
                a = ang + curva * (i / m) ** 1.5
                x += math.sin(a) * comp / m
                y -= math.cos(a) * comp / m
            c = paleta[rng.integers(len(paleta))] * rng.uniform(0.80, 1.18) * (0.66 + 0.34 * k / n)
            for i in range(m):
                w0 = lg * (1 - 0.80 * (i / m) ** 1.4)
                (xa, ya), (xb, yb) = pts[i], pts[i + 1]
                if not (5 < xb < L - 5 and 5 < yb):
                    break
                nx, ny = yb - ya, xa - xb
                nn = math.hypot(nx, ny)
                nx, ny = nx / nn * w0 / 2, ny / nn * w0 / 2
                cc = c * mix(base_escura, 1.05, min(1, i / m * 1.6))

                def poli(e0, e1):
                    return [((xa + nx * e0) * S, (ya + ny * e0) * S), ((xb + nx * e0) * S, (yb + ny * e0) * S),
                            ((xb + nx * e1) * S, (yb + ny * e1) * S), ((xa + nx * e1) * S, (ya + ny * e1) * S)]
                d.polygon(poli(-1, 1), fill=tuple(int(min(v * 0.74, 255)) for v in cc) + (255,))
                d.polygon(poli(-0.6, 0.75), fill=tuple(int(min(v, 255)) for v in cc) + (255,))
                dh.polygon(poli(-1, 1), fill=int(70 + 120 * k / n))
                dh.polygon(poli(-0.4, 0.4), fill=int(95 + 150 * k / n))
        ox, oy = (q % nc) * L, (q // nc) * L
        folha[oy:oy + L, ox:ox + L] = np.asarray(im.resize((L, L), Image.LANCZOS), dtype=np.float64) / 255
        alt[oy:oy + L, ox:ox + L] = np.asarray(hm.resize((L, L), Image.LANCZOS), dtype=np.float64) / 255
    al = folha[..., 3]
    # o redimensionamento mistura a cor com o preto do vazio: desfaz antes de espalhar a cor das bordas
    rgb = np.where(al[..., None] > 0.02, folha[..., :3] / np.maximum(al[..., None], 0.02), 0)
    rgb = dilatar_cor(np.clip(rgb, 0, 1), cor.sstep(0.3, 0.9, al))
    w, h = nc * saida, nl * saida
    img8(np.concatenate([rgb, al[..., None]], -1)).resize((w, h), Image.BOX).save(os.path.join(TEX, nome + "_albedo.png"), optimize=True)
    img8(normal_de_altura(alt * 9)).resize((w, h), Image.LANCZOS).save(os.path.join(TEX, nome + "_normal.jpg"), quality=84, subsampling=0)
    img8(np.stack([np.ones((8, 8)), np.full((8, 8), 0.84), np.zeros((8, 8))], -1)).save(os.path.join(TEX, nome + "_orm.png"))
    print(nome, "cobertura", round(float((al > 0.5).mean()), 3))


def mix(a, b, t):
    return a + (b - a) * t


def palha_fios():
    feno = np.asarray(Image.open(os.path.join(TEX, "feno_albedo.jpg")).resize((64, 64), Image.LANCZOS), dtype=np.float64)
    pal = feno.reshape(-1, 3)
    pal = pal[pal.sum(1) > np.percentile(pal.sum(1), 55)] * 1.24
    _tufos("palha_fios", 512, 4, (2, 2), (75, 100, 66, 90), (4.0, 7.5), 0.34, pal, 0.80, 256)


def capim():
    pal = np.array([(112, 118, 52), (128, 128, 60), (98, 110, 46), (150, 140, 76), (170, 152, 90), (104, 116, 50), (136, 130, 64)], dtype=np.float64) * np.array([1.62, 1.62, 1.5])
    _tufos("capim", 512, 4, (2, 1), (54, 46), (8.0, 15.0), 0.20, pal, 0.62, 256, curva_s=0.55, raiz=0.17, alt_min=0.35)


def lenha():
    """Atlas da lenha: metade esquerda = casca; direita em cima = topo da tora; direita embaixo = face rachada."""
    N = 1024
    casca = Image.open(os.path.join(TEX, "casca_albedo.jpg")).resize((N, N), Image.LANCZOS).crop((0, 0, N // 2, N))
    topo = Image.open(os.path.join(REF, "topo_tora.jpg")).convert("RGB")
    rach = Image.open(os.path.join(TEX, "tabua_albedo.jpg")).crop((0, 0, 640, 640)).resize((N // 2, N // 2), Image.LANCZOS)
    r = cor.srgb_para_linear(np.asarray(rach, dtype=np.float64) / 255)
    alvo = np.array([0.42, 0.27, 0.145])  # lenha recém-rachada: mais clara e quente que a tábua curtida
    r = np.clip(r * alvo / r.mean((0, 1)) * 1.0, 0, 1)
    A = Image.new("RGB", (N, N))
    A.paste(casca, (0, 0))
    A.paste(topo.resize((N // 2, N // 2), Image.LANCZOS), (N // 2, 0))
    A.paste(img8(para_srgb(r)), (N // 2, N // 2))
    a = np.asarray(A, dtype=np.float64) / 255
    a = ajustar_cor(a, dict(sat=0.74, gama=1.0))
    img8(a).save(os.path.join(TEX, "lenha_albedo.jpg"), quality=90)
    nor = np.zeros((N, N, 3))
    orm = np.zeros((N, N, 3))
    for (x0, y0, w, h), p in (((0, 0, N // 2, N), dict(fino=1.5, medio=6.0, largo=8.0, rug=0.92, rug_var=0.05, ao=1.0)),
                              ((N // 2, 0, N // 2, N // 2), dict(fino=1.0, medio=1.6, largo=1.0, rug=0.86, rug_var=0.06, ao=0.8)),
                              ((N // 2, N // 2, N // 2, N // 2), dict(fino=1.0, medio=2.2, largo=2.0, rug=0.82, rug_var=0.08, ao=0.8))):
        parte = a[y0:y0 + h, x0:x0 + w]
        if h != w:
            parte = np.concatenate([parte, parte[:, ::-1]], 1)
        nn, oo, _ = mapas(parte, p)
        nor[y0:y0 + h, x0:x0 + w] = nn[:h, :w]
        orm[y0:y0 + h, x0:x0 + w] = oo[:h, :w]
    img8(nor).save(os.path.join(TEX, "lenha_normal.jpg"), quality=78, subsampling=0)
    img8(orm).save(os.path.join(TEX, "lenha_orm.jpg"), quality=84, subsampling=0)
    print("lenha: ok")


def alvo():
    """Alvo redondo: anéis pintados (creme, vermelho, preto) e gastos sobre tábuas."""
    N = 1024
    tab = np.asarray(Image.open(os.path.join(TEX, "tabua_albedo.jpg")), dtype=np.float64) / 255
    y, x = (np.mgrid[0:N, 0:N] + 0.5) / N * 2 - 1
    rng = np.random.default_rng(3)
    ondas = np.zeros((N, N))
    for s, w in ((60, 0.5), (18, 0.35), (4, 0.25)):
        g = cor.desfoque(rng.standard_normal((N, N)), s)
        ondas += w * g / g.std()
    r = np.hypot(x, y) + 0.004 * ondas
    cores = [(0.20, (0.60, 0.10, 0.07)), (0.42, (0.80, 0.74, 0.60)), (0.62, (0.60, 0.10, 0.07)), (0.82, (0.80, 0.74, 0.60)),
             (1.5, (0.13, 0.12, 0.12))]
    tinta = np.zeros((N, N, 3))
    ant = 0.0
    for lim, c in cores:
        m = (r >= ant) & (r < lim)
        tinta[m] = c
        ant = lim
    l = cor.luminancia(tab)
    veio = normalizado(cor.desfoque(l, 1.0) - cor.desfoque(l, 12.0))
    gasto = cor.sstep(0.15, 1.3, 0.75 * ondas - 0.75 * veio - 0.1)
    # furos de flecha
    furos = np.zeros((N, N))
    for _ in range(26):
        a, rr = rng.uniform(0, 2 * math.pi), abs(rng.normal(0, 0.38))
        d = np.hypot(x - rr * math.cos(a), y - rr * math.sin(a))
        furos = np.maximum(furos, 1 - cor.sstep(0.008, 0.016, d))
    rgb = tinta * (0.72 + 0.28 * (l / l.mean()))[..., None]
    rgb = rgb * (1 - gasto[..., None]) + tab * gasto[..., None]
    # frestas entre as tábuas
    fr = np.zeros((N, N))
    for xf in (-0.62, -0.2, 0.22, 0.61):
        fr = np.maximum(fr, 1 - cor.sstep(0.004, 0.012, np.abs(x - xf + 0.002 * ondas)))
    esc = np.maximum(fr, furos)
    rgb = np.clip(rgb * (1 - 0.88 * esc[..., None]), 0, 1)
    img8(rgb).resize((512, 512), Image.LANCZOS).save(os.path.join(TEX, "alvo_albedo.jpg"), quality=92)
    alt = 1.2 * veio - 9 * cor.desfoque(esc, 1.5) - 0.8 * gasto
    img8(normal_de_altura(alt)).resize((512, 512), Image.LANCZOS).save(os.path.join(TEX, "alvo_normal.jpg"), quality=90, subsampling=0)
    orm = np.stack([1 - 0.6 * esc, np.clip(0.62 + 0.2 * gasto + 0.2 * esc, 0, 1), np.zeros((N, N))], -1)
    img8(orm).resize((512, 512), Image.LANCZOS).save(os.path.join(TEX, "alvo_orm.jpg"), quality=88)
    print("alvo: ok")


EXTRAS = {"folhas": folhas, "palha_fios": palha_fios, "lenha": lenha, "alvo": alvo, "capim": capim}


def main():
    os.makedirs(os.path.join(TEX, "meia"), exist_ok=True)
    for n in sys.argv[1:] or list(SUP) + list(EXTRAS):
        EXTRAS[n]() if n in EXTRAS else superficie(n)


if __name__ == "__main__":
    main()
