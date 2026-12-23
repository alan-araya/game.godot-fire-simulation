"""Crescimento de árvore por colonização do espaço (pontos de atração dentro da copa) e malha dos galhos."""

import math

from cenario_base import *  # noqa: F403
from mathutils.kdtree import KDTree


class No:
    __slots__ = ("p", "pai", "filhos", "r", "d")

    def __init__(self, p, pai):
        self.p, self.pai, self.filhos, self.r, self.d = p, pai, [], 0.0, None


def crescer(tronco, atratores, passo=0.12, alcance=1.3, mata=0.26, torto=0.25, cima=0.08, rng=None, limite=260):
    """tronco: pontos iniciais (de baixo para cima). Devolve a lista de nós (o primeiro é a raiz)."""
    nos = []
    for p in tronco:
        n = No(Vector(p), nos[-1] if nos else None)
        if n.pai:
            n.pai.filhos.append(n)
        nos.append(n)
    vivos = [Vector(a) for a in atratores]
    ini = max(0, len(nos) - max(3, int(len(nos) * 0.45)))    # galhos só na parte de cima do tronco
    for _ in range(limite):
        if not vivos:
            break
        kd = KDTree(len(nos) - ini)
        for i in range(ini, len(nos)):
            kd.insert(nos[i].p, i)
        kd.balance()
        puxa = {}
        resta = []
        for a in vivos:
            _, i, d = kd.find(a)
            if d < mata:
                continue
            resta.append(a)
            if d < alcance:
                puxa.setdefault(i, []).append((a - nos[i].p).normalized())
        vivos = resta
        if not puxa:
            break
        cresceu = False
        for i, ds in puxa.items():
            n = nos[i]
            if len(n.filhos) >= 3:
                continue
            d = sum(ds, Vector())
            if d.length < 1e-3:
                continue
            ant = (n.p - n.pai.p).normalized() if n.pai else Vector((0, 0, 1))
            d = d.normalized() + ant * 0.35 + Vector((0, 0, cima)) + Vector([rng.gauss(0, torto) for _ in range(3)])
            q = n.p + d.normalized() * passo
            if any((q - f.p).length < passo * 0.55 for f in n.filhos):
                continue
            f = No(q, n)
            n.filhos.append(f)
            nos.append(f)
            cresceu = True
        if not cresceu:
            break
    return nos


def engrossar(nos, ponta, base, exp=2.4):
    """Raio pelo modelo dos canos (soma das áreas dos filhos), ajustado para o tronco ter `base` na raiz."""
    for n in reversed(nos):
        n.r = ponta if not n.filhos else sum(f.r ** exp for f in n.filhos) ** (1 / exp)
    k = math.log(base / ponta) / math.log(max(nos[0].r / ponta, 1.0001))
    for n in nos:
        n.r = ponta * (n.r / ponta) ** k


def cadeias(nos):
    """Divide a árvore em galhos: cada um segue sempre o filho mais grosso."""
    out = []
    pilha = [(None, nos[0])]
    while pilha:
        ant, n = pilha.pop()
        c = [ant] if ant else []
        while True:
            c.append(n)
            if not n.filhos:
                break
            fs = sorted(n.filhos, key=lambda f: -f.r)
            for f in fs[1:]:
                pilha.append((n, f))
            n = fs[0]
        out.append(c)
    return out


def suavizar(nos, vezes=2):
    """Alisa a árvore inteira de uma vez (cada nó com o pai e o filho mais grosso): os galhos continuam presos."""
    for _ in range(vezes):
        novo = {}
        for n in nos:
            if n.pai and n.filhos:
                f = max(n.filhos, key=lambda x: x.r)
                novo[id(n)] = n.p * 0.5 + (n.pai.p + f.p) * 0.25
        for n in nos:
            n.p = novo.get(id(n), n.p)


def quebrar(nos, chance, rng, r_min=0.012, r_max=0.07):
    """Corta galhos no meio e joga fora tudo o que nascia dali para cima. Marca o toco (n.d = True)."""
    fora = set()
    for c in cadeias(nos)[1:]:
        if r_min < c[1].r < r_max and rng.random() < chance and len(c) > 5:
            k = max(3, int(len(c) * rng.uniform(0.25, 0.65)))
            c[k].d = True
            pilha = list(c[k].filhos)
            c[k].filhos = []
            while pilha:
                n = pilha.pop()
                fora.add(id(n))
                pilha.extend(n.filhos)
    return [n for n in nos if id(n) not in fora]


def malha_galhos(M, nos, tex, altura, relevo, lados, rng, forma=None, tom=lambda p: (1, 1, 1), minimo=0.0):
    """`lados(r)`: lados do tubo; `forma(z, th)`: secção do tronco."""
    pontas = []
    for k, c in enumerate(cadeias(nos)):
        if len(c) < 3:
            continue
        pts = [n.p for n in c]
        rs = [n.r for n in c]
        if k:
            rs[0] = min(rs[0], rs[1] * 1.35)       # o galho nasce de dentro do pai
        if rs[1] < minimo:
            continue
        quebrado = c[-1].d is True
        # afina até a ponta
        if not quebrado:
            m = len(rs)
            for i in range(m):
                rs[i] *= mix(1.0, 0.35, sstep(0.45, 1.0, i / (m - 1)))
        L = lados(rs[1])
        # menos anéis onde o galho é fino
        # (mas nunca pula um nó de onde sai outro galho: ele ficaria solto no ar)
        idx = [i for i in range(len(pts)) if rs[1] > 0.045 or i % 2 == 0 or i == len(pts) - 1 or len(c[i].filhos) > 1]
        pts = [pts[i] for i in idx]
        rs = [rs[i] for i in idx]
        if k == 0 and forma:
            f = lambda j, th, pts=pts: forma(pts[j].z, th)
        else:
            f = None
        grosso = rs[0] > 0.05
        tubo(M, pts, rs, L, tex, rng=rng, relevo=relevo, altura=altura if grosso else None, cor_f=tom, forma=f,
             ponta=quebrado or L > 3)
        pontas.append((k, c))
    return pontas
