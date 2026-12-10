"""Tora de madeira (alvo queimável): poste grosso, lavrado a machado, fincado em pé.

Rodar (sem janela):
    "D:\\Program Files\\Blender_5_2\\client\\blender.exe" -b --python tools/modelos/tora.py

Gera assets/models/tora/tora.glb e tora.blend. Medidas em metros; no Blender Z é para cima
(o glTF sai com +Y para cima). O dragão fica em -X: a face -X é a que leva o jato.

Forma: cilindro de ~0,6 m de diâmetro e ~2,6 m de altura, com bojos de ruído, faces planas
de machado, leve afinamento para cima, topo serrado um pouco inclinado com rachaduras
radiais e uma rachadura comprida na lateral. Depois: remesh por voxel (malha fechada e
uniforme), relaxação tangencial, triangulação, UV e checagem.
"""

import math
import os
import random
import sys

import bmesh
import bpy
from mathutils import Vector, noise

AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, AQUI)
import comum  # noqa: E402

RAIZ = os.path.normpath(os.path.join(AQUI, "..", ".."))
SAIDA = os.path.join(RAIZ, "assets", "models", "tora")

ALTURA = 2.58
RAIO = 0.30
VOXEL = 0.0245  # lado do voxel do remesh: arestas de ~2,5 cm depois de relaxar e triangular
SEMENTE = 7

random.seed(SEMENTE)

# faces lavradas a machado: (ângulo, distância do eixo relativa ao raio, z inicial, z final)
FACETAS = [
    (math.radians(15), 0.87, 0.10, 2.30),
    (math.radians(95), 0.93, 0.60, 2.60),
    (math.radians(170), 0.85, 0.00, 1.70),
    (math.radians(235), 0.94, 1.20, 2.60),
    (math.radians(300), 0.91, 0.30, 1.40),
]


def suave(a, b, x):
    t = min(max((x - a) / (b - a), 0.0), 1.0)
    return t * t * (3 - 2 * t)


def raio(theta, z):
    base = RAIO * (1.03 - 0.06 * z / ALTURA)  # afina um pouco para cima
    p = Vector((math.cos(theta) * 1.3, math.sin(theta) * 1.3, z * 0.9))
    bojo = 0.06 * noise.noise(p + Vector((3.1, 0.0, 0.0)))
    bojo += 0.015 * noise.noise(p * 3.0 + Vector((0.0, 5.0, 0.0)))
    r = base * (1.0 + bojo)
    for ang, d, z0, z1 in FACETAS:
        c = math.cos(theta - ang)
        if c <= 0.05:
            continue
        # a face entra e sai suave nas pontas (o machado não corta degrau)
        w = suave(z0 - 0.15, z0 + 0.15, z) * (1.0 - suave(z1 - 0.15, z1 + 0.15, z))
        dist = RAIO * (d + (1.0 - w) * 0.3)
        r = min(r, dist / c)
    return r


def topo(theta, rho):
    # corte de serra levemente inclinado
    return ALTURA - 0.03 * rho / RAIO * math.cos(theta - 0.6)


def tronco():
    n_th = 128
    n_z = 140
    bm = bmesh.new()
    aneis = []
    for j in range(n_z + 1):
        t = j / n_z
        anel = []
        for i in range(n_th):
            th = 2 * math.pi * i / n_th
            zt = topo(th, RAIO)
            z = t * zt
            r = raio(th, z)
            anel.append(bm.verts.new((r * math.cos(th), r * math.sin(th), z)))
        aneis.append(anel)
    for j in range(n_z):
        a, b = aneis[j], aneis[j + 1]
        for i in range(n_th):
            k = (i + 1) % n_th
            bm.faces.new((a[i], a[k], b[k], b[i]))
    centro_base = bm.verts.new((0.0, 0.0, 0.0))
    centro_topo = bm.verts.new((0.0, 0.0, topo(0.0, 0.0)))
    for i in range(n_th):
        k = (i + 1) % n_th
        bm.faces.new((aneis[0][k], aneis[0][i], centro_base))
        bm.faces.new((aneis[-1][i], aneis[-1][k], centro_topo))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return comum.objeto_de_bmesh(bm, "tora")


def cunha(pontos, nome):
    bm = bmesh.new()
    vs = [bm.verts.new(p) for p in pontos]
    bmesh.ops.convex_hull(bm, input=vs)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return comum.objeto_de_bmesh(bm, nome)


def rachadura_topo(psi, larg_fora, prof_fora, prof_dentro, nome):
    """Rachadura radial de secagem: larga e funda na casca, fina perto da medula."""
    u = Vector((math.cos(psi), math.sin(psi), 0.0))
    p = Vector((-math.sin(psi), math.cos(psi), 0.0))
    zt = ALTURA + 0.08
    r_in, r_out = 0.06, 0.45
    pts = [
        u * r_in + p * 0.003 + Vector((0, 0, zt)),
        u * r_in - p * 0.003 + Vector((0, 0, zt)),
        u * r_out + p * larg_fora / 2 + Vector((0, 0, zt)),
        u * r_out - p * larg_fora / 2 + Vector((0, 0, zt)),
        u * r_in + Vector((0, 0, ALTURA - prof_dentro)),
        u * r_out + Vector((0, 0, ALTURA - prof_fora)),
    ]
    return cunha(pts, nome)


def rachadura_lateral(psi, z0, z1, larg, prof, nome):
    """Fenda comprida na lateral, em forma de lente."""
    u = Vector((math.cos(psi), math.sin(psi), 0.0))
    p = Vector((-math.sin(psi), math.cos(psi), 0.0))
    zm = (z0 + z1) / 2
    r_out = 0.45
    r_in = RAIO - prof
    pts = [
        u * r_out + Vector((0, 0, z0)),
        u * r_out + Vector((0, 0, z1)),
        u * r_out + p * larg / 2 + Vector((0, 0, zm)),
        u * r_out - p * larg / 2 + Vector((0, 0, zm)),
        u * r_in + Vector((0, 0, zm + 0.1)),
        u * r_in + Vector((0, 0, zm - 0.1)),
    ]
    return cunha(pts, nome)


def subtrair(alvo, cortador):
    mod = alvo.modifiers.new("corte", "BOOLEAN")
    mod.operation = "DIFFERENCE"
    mod.solver = "EXACT"
    mod.object = cortador
    comum.aplicar_modificadores(alvo)
    bpy.data.objects.remove(cortador, do_unlink=True)


def main():
    comum.limpar_cena()
    os.makedirs(SAIDA, exist_ok=True)
    ob = tronco()
    cortes = [
        rachadura_topo(math.radians(40), 0.10, 0.38, 0.10, "rach1"),
        rachadura_topo(math.radians(160), 0.08, 0.28, 0.08, "rach2"),
        rachadura_topo(math.radians(275), 0.09, 0.50, 0.12, "rach3"),
        rachadura_lateral(math.radians(205), 0.9, 2.0, 0.075, 0.07, "fenda1"),
        rachadura_lateral(math.radians(330), 1.5, 2.25, 0.06, 0.055, "fenda2"),
    ]
    for c in cortes:
        subtrair(ob, c)
    comum.remesh_voxel(ob, VOXEL)
    comum.relaxar_tangencial(ob, iteracoes=4, fator=0.5)
    comum.triangular(ob)
    comum.assentar_no_chao(ob)
    comum.desembrulhar(ob)
    comum.material_simples(ob, "tora", (0.35, 0.25, 0.17))
    for p in ob.data.polygons:
        p.use_smooth = True
    print("CHECAGEM_BLENDER", comum.checar(ob))
    glb = os.path.join(SAIDA, "tora.glb")
    comum.exportar(ob, glb, os.path.join(SAIDA, "tora.blend"))
    print("CHECAGEM_GLB", comum.checar_glb(glb))


main()
