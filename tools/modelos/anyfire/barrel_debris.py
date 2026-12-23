"""Dez estilhaços do tambor explosivo (`explosive_barrel.py`): a mesma chapa e a mesma pintura,
rasgada em células irregulares, dobrada para fora e com espessura. Cada `PieceN` tem a origem no
próprio centro e fica onde estava no tambor inteiro."""

import math
import random

import bmesh
from mathutils import Vector

import materiais as mt
import oficina as of
import tambor as tb

ESPESSURA = 0.0035
# sementes das células: (ângulo, z) na parede, mais a tampa e o fundo
CELULAS = [(0.5, 0.70), (1.75, 0.64), (3.0, 0.72), (4.3, 0.66), (5.5, 0.73), (0.9, 0.24), (2.4, 0.20), (3.9, 0.26), (5.3, 0.21)]


def malha_tambor():
    """Casca fina (só a superfície de fora) do tambor: parede em grade e a tampa de cima."""
    n = 48
    H, R = tb.H, tb.R
    perfil = [(R - 0.0085, 0.003), (R + 0.0020, 0.004), (R + 0.0030, 0.013), (R - 0.0045, 0.0185)]
    perfil += [(tb.raio_parede(z), z) for z in tb.zs_parede(0.044)]
    perfil += [(R - 0.0045, H - 0.0185), (R + 0.0030, H - 0.013), (R + 0.0020, H - 0.002), (R - 0.0085, H - 0.003), (R - 0.014, H - 0.012), (R - 0.030, H - 0.0165)]
    parede = len(perfil)
    perfil += [(R * 0.76, H - 0.0165), (R * 0.72, H - 0.0165), (R * 0.69, H - 0.0130), (R * 0.42, H - 0.0130), (R * 0.39, H - 0.0165), (R * 0.2, H - 0.0165)]
    vs, fs, _ = of.torno(perfil, n, tampas=(False, True))
    return [tb.amassar(v) for v in vs], [Vector(v) for v in vs], fs, parede * n


def distancia(p, cel):
    a = math.atan2(p.y, p.x)
    da = (a - cel[0] + math.pi) % of.DUAS_PI - math.pi
    q = Vector((math.cos(a), math.sin(a), p.z * 3)) * 2.4
    rasgo = 0.055 * of.ruido(q, 1.0, cel[0] * 3) + 0.030 * of.ruido(q, 3.2, cel[1] * 7)
    return math.hypot(da * tb.R, (p.z - cel[1]) * 1.05) + rasgo


def construir():
    pos, lps, fs, corte = malha_tambor()
    grupos = {i: [] for i in range(10)}
    for f in fs:
        c = sum((lps[i] for i in f), Vector()) / len(f)
        if max(f) >= corte and math.hypot(c.x, c.y) < tb.R - 0.028:
            grupos[9].append(f)              # a tampa voa inteira
        else:
            grupos[min(range(len(CELULAS)), key=lambda k: distancia(c, CELULAS[k]))].append(f)
    pecas, origens = [], {}
    for k in range(10):
        rnd = random.Random(500 + k)
        nome = "Piece%d" % k
        bm = bmesh.new()
        lay = bm.verts.layers.float_vector.new("lp")
        mapa = {}
        for f in grupos[k]:
            for i in f:
                if i not in mapa:
                    mapa[i] = bm.verts.new(pos[i])
                    mapa[i][lay] = lps[i]
            bm.faces.new([mapa[i] for i in f])
        # só o maior pedaço conexo (o ruído da divisa pode soltar ilhas)
        bm.verts.index_update()
        vistos, melhor = set(), []
        for v0 in bm.verts:
            if v0 in vistos:
                continue
            pilha, grupo = [v0], []
            vistos.add(v0)
            while pilha:
                v = pilha.pop()
                grupo.append(v)
                for e in v.link_edges:
                    o = e.other_vert(v)
                    if o not in vistos:
                        vistos.add(o)
                        pilha.append(o)
            if len(grupo) > len(melhor):
                melhor = grupo
        fora = set(bm.verts) - set(melhor)
        bmesh.ops.delete(bm, geom=list(fora), context="VERTS")
        # borda rasgada: dentes irregulares, e a chapa enrola para fora perto do rasgo
        # o corte segue a grade: alisa a divisa (vira diagonal) antes de criar os dentes
        for _ in range(4):
            med = {}
            for v in bm.verts:
                viz = [e.other_vert(v) for e in v.link_edges if e.is_boundary]
                if len(viz) == 2:
                    med[v] = (v.co * 0.4 + (viz[0].co + viz[1].co) * 0.3, v[lay] * 0.4 + (viz[0][lay] + viz[1][lay]) * 0.3)
            for v, (c, l) in med.items():
                v.co, v[lay] = c, l
        bm.normal_update()
        centro = sum((v.co for v in bm.verts), Vector()) / len(bm.verts)
        borda = [v for v in bm.verts if v.is_boundary]
        bco = [v.co.copy() for v in borda]
        tampa = k == 9
        nm = Vector((0, 0, 1)) if tampa else Vector((centro.x, centro.y, 0)).normalized()
        eixo = Vector((rnd.uniform(-1, 1), rnd.uniform(-1, 1), rnd.uniform(-1, 1)))
        eixo = (eixo - nm * eixo.dot(nm)).normalized()
        lado = nm.cross(eixo)
        curva = rnd.uniform(0.9, 1.7) * rnd.choice((1, 1, -0.7))
        torce = rnd.uniform(-1.6, 1.6)
        novos = {}
        for v in bm.verts:
            p = v.co - centro
            db = min(((v.co - b).length for b in bco), default=1.0)
            q = v.co * 1.0
            d = 0.030 * math.exp(-db / 0.022) * (0.35 + of.ruido(q, 14, k + 20)) + 0.012 * math.exp(-db / 0.05) * of.ruido(q, 30, k)
            u, w = p.dot(eixo), p.dot(lado)
            p = p + nm * (curva * w * w * (1 if not tampa else 0.55) + torce * u * w * 0.5) + v.normal * d + nm * 0.010 * of.ruido(q, 9, k + 3)
            if v.is_boundary:
                p += (p - nm * p.dot(nm)).normalized() * 0.016 * of.ruido(q, 48, k + 9)
            q = centro + p
            novos[v] = Vector((q.x, q.y, max(q.z, 0.006)))      # não atravessa o chão (física)
        for v, c in novos.items():
            v.co = c
        # reduz a malha (a grade fina só serviu para o rasgo e a dobra)
        bmesh.ops.triangulate(bm, faces=bm.faces[:])
        bm.normal_update()
        # espessura: a face de dentro vira o material queimado
        bm.verts.ensure_lookup_table()
        bm.verts.index_update()
        nv = len(bm.verts)
        vs = [v.co.copy() for v in bm.verts] + [v.co - v.normal * ESPESSURA for v in bm.verts]
        lp = [v[lay].copy() for v in bm.verts] * 2
        ff = [tuple(v.index for v in f.verts) for f in bm.faces]
        fd = [tuple(i + nv for i in reversed(f)) for f in ff]
        bordas = []
        for e in bm.edges:
            if e.is_boundary:
                l = e.link_loops[0]
                a, b = l.vert.index, l.link_loop_next.vert.index
                bordas.append((b, a, a + nv, b + nv))
        bm.free()
        o = sum(vs, Vector()) / len(vs)
        m = of.Malha(nome)
        m.add_dois((vs, ff, lp), fd + bordas, "BarrelSteel", "BurntSteel")
        pecas.append(m)
        origens[nome] = o
    return {
        "pecas": pecas, "origens": origens,
        "mats": {"BarrelSteel": tb.aco_vermelho(0.75, fuligem=queimado, raio=0.0018), "BurntSteel": mt.aco_enferrujado(fuligem=dentro)},
        "ancoras": {n: of.godot(o) for n, o in origens.items()},
        "ao": 0.05, "angulo": 42.0, "margem": 0.002,
        "camera": {"azim": -90, "elev": 20, "dist": 3.7, "perto": {"alvo": (0, 0, 0.6), "dist": 1.3, "elev": 40, "azim": -30}},
    }


def queimado(n):
    """Fuligem da explosão: manchas largas, mais fortes perto do rasgo."""
    r = n.ruido(n.pos(), 7, 6, 0.65)
    return n.vezes(n.faixa(r, 0.46, 0.66), n.faixa(n.ruido(n.pos(), 60, 3), 0.25, 0.6, 0.55, 1.0), 0.92)


def dentro(n):
    return n.vezes(n.faixa(n.ruido(n.pos(), 6, 5), 0.32, 0.62), 0.9)
