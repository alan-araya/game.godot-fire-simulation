"""Pilha de lenha rachada entre duas estacas: 22 achas, topos à vista (frente = -Y no Blender = +Z no Godot).

As secções das achas são células de Voronoi relaxadas dentro da silhueta da pilha: encaixam como lenha empilhada de verdade.
Cada acha tem um lado de casca e o resto rachado; os anéis do topo têm o centro no lado oposto ao da casca."""

import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cenario_base import *  # noqa: E402,F403

rng = random.Random(17)
LX, HZ, Y = 0.755, 0.84, 0.215     # meia largura, altura, meio comprimento
BASE = 0.062                       # as achas ficam sobre duas varas


def recortar(poli, p, n):
    """Mantém a parte de `poli` do lado de dentro do semiplano (x - p)·n <= 0."""
    out = []
    for a, b in zip(poli, poli[1:] + poli[:1]):
        da, db = (a - p).dot(n), (b - p).dot(n)
        if da <= 0:
            out.append(a)
        if (da < 0) != (db < 0) and abs(da - db) > 1e-12:
            out.append(a.lerp(b, da / (da - db)))
    return out


def silhueta():
    topo = []
    for i in range(9):
        x = mix(LX, -LX, i / 8)
        topo.append(Vector((x, HZ - 0.10 * (abs(x) / LX) ** 2 + 0.035 * math.sin(x * 9 + 1))))
    return [Vector((-LX, 0.0)), Vector((LX, 0.0))] + topo


def centro(p):
    a = cx = cy = 0.0
    for u, v in zip(p, p[1:] + p[:1]):
        k = u.x * v.y - v.x * u.y
        a += k
        cx += (u.x + v.x) * k
        cy += (u.y + v.y) * k
    return Vector((cx / (3 * a), cy / (3 * a))), a / 2


def celulas(n):
    borda = silhueta()
    s = [Vector((rng.uniform(-LX, LX), rng.uniform(0, HZ))) for _ in range(n)]
    for it in range(14):
        cs = []
        for i, p in enumerate(s):
            c = borda
            for j, q in enumerate(s):
                if i != j:
                    c = recortar(c, (p + q) / 2, (q - p).normalized())
            cs.append(c)
        if it < 13:
            s = [p.lerp(centro(c)[0], 0.8) if len(c) > 2 else p for p, c in zip(s, cs)]
    return cs


def vaivem(x):
    """Dente de serra que vai e volta entre 0 e 1 (a faixa do atlas nunca sai do quadro)."""
    return 1 - abs(1 - (x % 2.0))


def acha(M, c, k):
    ce, area = centro(c)
    R = math.sqrt(area / math.pi)
    # encolhe e tira arestas minúsculas
    c = [ce + (p - ce) * (1 - 0.0115 / R) for p in c]
    lim = []
    for p in c:
        if not lim or (p - lim[-1]).length > 0.018:
            lim.append(p)
    c = lim
    th = rng.uniform(0, 2 * math.pi)
    db = Vector((math.cos(th), math.sin(th)))
    toda = rng.random() < 0.16       # galho inteiro, casca em toda a volta
    # contorno: cada aresta subdividida, com o tipo (casca ou rachada)
    cont = []
    for a, b in zip(c, c[1:] + c[:1]):
        d = b - a
        nr = Vector((d.y, -d.x)).normalized()
        casca = toda or nr.dot(db) > 0.45
        for f in ([0.0, 0.10, 0.5, 0.90] if d.length > 0.07 else [0.12, 0.88]):
            p = a + d * f
            if f == 0.0:
                p = p.lerp(ce, 0.045)
            inc = 0.006 * math.sin(math.pi * f)
            p = p + nr * inc if casca else p - nr * (inc * rng.uniform(0.3, 1.5))
            cont.append((p, casca))
    n = len(cont)
    y0, y1 = -Y + rng.uniform(-0.03, 0.025), Y + rng.uniform(-0.03, 0.03)
    ny = 4
    s = rng.uniform(0, 50)
    tom = rng.uniform(0.70, 1.15)
    esq = Vector((rng.gauss(0, 0.004), rng.gauss(0, 0.004)))
    vs = []
    for j in range(ny + 1):
        f = j / ny
        for i, (p, casca) in enumerate(cont):
            q = p + esq * (2 * f - 1)
            q = ce + (q - ce) * (1 + (0.022 if casca else 0.030) * noise.noise(Vector((q.x * 9 + s, q.y * 9, f * 2.4))))
            if j in (0, ny):
                q = ce + (q - ce) * 0.985
            vs.append(Vector((q.x, mix(y0, y1, f), q.y + BASE)))
    per = [0.0]
    for (a, _), (b, _) in zip(cont, cont[1:] + cont[:1]):
        per.append(per[-1] + (b - a).length)
    fs, uvs = [], []
    ub, us, vb = rng.uniform(0.0, 0.5), rng.uniform(0, 1), rng.random()
    for j in range(ny):
        for i in range(n):
            i2 = (i + 1) % n
            if cont[i][1]:   # casca: metade esquerda do atlas (0,4 m × 0,8 m)
                g = lambda x: 0.006 + 0.488 * vaivem(x / 0.4 + ub)
                v = lambda f: vb + f * 0.43 / 0.8
            else:            # rachada: quarto de baixo, à direita
                g = lambda x: 0.506 + 0.488 * vaivem(x / 0.38 + us)
                v = lambda f: 0.006 + 0.488 * f
            fs.append((j * n + i, (j + 1) * n + i, (j + 1) * n + i2, j * n + i2))
            uvs.append(((g(per[i]), v(j / ny)), (g(per[i]), v((j + 1) / ny)), (g(per[i + 1]), v((j + 1) / ny)), (g(per[i + 1]), v(j / ny))))
    M.add(vs, fs, uvs, (tom, tom * 0.99, tom * 0.96))
    # topos: medula do lado oposto à casca
    if toda or not any(k2 for _, k2 in cont):
        medula, raio = ce, max((p - ce).length for p, _ in cont) * (1.0 if toda else 1.25)
    else:
        fundo = min((p - ce).dot(db) for p, _ in cont)
        medula = ce + db * (fundo * rng.uniform(0.85, 1.15))
        raio = max((p - medula).length for p, k2 in cont if k2)
    ge = rng.uniform(0, 2 * math.pi)
    for ini in (True, False):
        ys = -1 if ini else 1
        anel = vs[:n] if ini else vs[-n:]
        meio = Vector((ce.x, (y0 if ini else y1) + ys * 0.004, ce.y + BASE))

        def uv(p):
            q = Vector((p.x, p.z - BASE)) - medula
            r = min(q.length / raio, 1.0) * 0.238
            a = math.atan2(q.y, q.x) * -ys + ge
            return (0.75 + r * math.cos(a), 0.75 + r * math.sin(a))
        f2, u2 = [], []
        pts = [*anel, meio]
        for i in range(n):
            i2 = (i + 1) % n
            t = (i, i2, n) if ini else (i2, i, n)
            f2.append(t)
            u2.append(tuple(uv(pts[x]) for x in t))
        tt = tom * rng.uniform(0.88, 1.08)
        M.add(pts, f2, u2, (tt, tt * 0.98, tt * 0.93))


def main():
    limpar()
    L = Malha()
    for k, c in enumerate(celulas(22)):
        acha(L, c, k)
    S = Malha()
    kw = dict(rng=rng, atlas=(0.01, 0.49), disco=(0.75, 0.75, 0.235), amassa=0.10, base=True)
    for s in (-1, 1):
        x = s * 0.805
        pts = [Vector((x + s * 0.035 * f + 0.008 * math.sin(f * 7), 0.01 * math.sin(f * 5 + s), 1.03 * f)) for f in [i / 7 for i in range(8)]]
        tubo(S, pts, [0.041 - 0.007 * i / 7 for i in range(8)], 11, "casca", **kw)
        # vara de baixo
        y = s * 0.13
        pts = [Vector((mix(-0.80, 0.80, i / 7), y + 0.010 * math.sin(i * 1.3 + s), 0.032 + 0.002 * math.sin(i * 2.1))) for i in range(8)]
        tubo(S, pts, [0.029 + 0.002 * math.sin(i) for i in range(8)], 10, "casca", **kw)
    m = material("Firewood", "lenha")
    obs = [L.objeto("Logs", [m], 42), S.objeto("Stakes", [m], 60)]
    assar_ao(obs, dist=0.28, raios=32, minimo=0.22)
    exportar(obs, "woodpile")


main()
