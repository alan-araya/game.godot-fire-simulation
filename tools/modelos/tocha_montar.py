"""Monta a tocha final: põe as texturas do TextureCraft nos materiais, exporta o GLB com as
texturas embutidas e renderiza a prévia (três vistas).

Rodar (depois de tocha.py e do TextureCraft; `bash tools/modelos/texturizar.sh tocha` faz tudo):
    "D:\\Program Files\\Blender_5_2\\client\\blender.exe" -b --python tools/modelos/tocha_montar.py

Lê assets/models/tocha/tocha.blend e as texturas:
- build/modelos/tocha_tex/mesh_tocha_ferro_*.png e mesh_tocha_madeira_*.png (Suporte e Cabo);
- assets/models/tocha/tocha_ponta_albedo.png, _normal.png, _orm.png (Ponta).
Gera assets/models/tocha/tocha.glb (Suporte + Cabo, materiais PBR com albedo, normal e ORM
embutidos: o Godot importa sozinho) e assets/models/tocha/tocha_preview.png. Sem as texturas,
usa as cores lisas dos materiais (serve para olhar a forma antes de texturizar).

O ORM do preset "Godot 4 (ORM)" é oclusão em R, rugosidade em G e metal em B, que é o mesmo
arranjo do glTF: a mesma imagem vai para metallicRoughness e para occlusion.
"""

import math
import os
import sys

import bpy
from mathutils import Vector

AQUI = os.path.dirname(os.path.abspath(__file__))
RAIZ = os.path.normpath(os.path.join(AQUI, "..", ".."))
SAIDA = os.path.join(RAIZ, "assets", "models", "tocha")
TEX = os.path.join(RAIZ, "build", "modelos", "tocha_tex")
VISTAS_DIR = os.path.join(RAIZ, "build", "modelos")


def gb(p):
    """Godot (x, y, z) → Blender (x, -z, y)."""
    return Vector((p[0], -p[2], p[1]))


def texturas(prefixo):
    m = {k: prefixo + "_" + k + ".png" for k in ("albedo", "normal", "orm")}
    return m if all(os.path.exists(p) for p in m.values()) else None


def imagem(caminho, cor):
    im = bpy.data.images.load(caminho, check_existing=True)
    im.colorspace_settings.name = "sRGB" if cor else "Non-Color"
    return im


def gltf_saida(mat):
    """Grupo "glTF Material Output" (o exportador lê a oclusão dele)."""
    nome = "glTF Material Output"
    g = bpy.data.node_groups.get(nome)
    if g is None:
        g = bpy.data.node_groups.new(nome, "ShaderNodeTree")
        g.interface.new_socket("Occlusion", in_out="INPUT", socket_type="NodeSocketFloat")
    n = mat.node_tree.nodes.new("ShaderNodeGroup")
    n.node_tree = g
    return n


def material_texturizado(ob, tex):
    mat = ob.data.materials[0]
    nt = mat.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    alb = nt.nodes.new("ShaderNodeTexImage")
    alb.image = imagem(tex["albedo"], True)
    nt.links.new(alb.outputs["Color"], bsdf.inputs["Base Color"])
    orm = nt.nodes.new("ShaderNodeTexImage")
    orm.image = imagem(tex["orm"], False)
    sep = nt.nodes.new("ShaderNodeSeparateColor")
    nt.links.new(orm.outputs["Color"], sep.inputs["Color"])
    nt.links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])
    nt.links.new(sep.outputs["Blue"], bsdf.inputs["Metallic"])
    saida = gltf_saida(mat)
    nt.links.new(sep.outputs["Red"], saida.inputs["Occlusion"])
    nor = nt.nodes.new("ShaderNodeTexImage")
    nor.image = imagem(tex["normal"], False)
    nm = nt.nodes.new("ShaderNodeNormalMap")
    nt.links.new(nor.outputs["Color"], nm.inputs["Color"])
    nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])


def exportar(obs, caminho):
    for o in bpy.context.scene.objects:
        o.select_set(False)
    for o in obs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = obs[0]
    bpy.ops.export_scene.gltf(
        filepath=caminho, export_format="GLB", use_selection=True, export_yup=True,
        export_apply=True, export_texcoords=True, export_normals=True, export_tangents=True,
        export_materials="EXPORT", export_image_format="AUTO")


def cena_previa():
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = 48
    sc.cycles.use_denoising = True
    sc.render.resolution_x = 640
    sc.render.resolution_y = 900
    sc.render.film_transparent = False
    sc.view_settings.view_transform = "AgX"
    w = bpy.data.worlds.new("mundo")
    w.use_nodes = True
    w.node_tree.nodes["Background"].inputs["Color"].default_value = (0.40, 0.39, 0.37, 1)
    w.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.6
    sc.world = w
    # parede de pedra lisa no plano z = 0 do Godot
    bpy.ops.mesh.primitive_plane_add(size=3.0, location=gb((0, 0.05, -0.0005)), rotation=(math.radians(90), 0, 0))
    parede = bpy.context.active_object
    mp = bpy.data.materials.new("parede")
    mp.use_nodes = True
    mp.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.42, 0.40, 0.37, 1)
    mp.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 0.95
    parede.data.materials.append(mp)
    sol = bpy.data.lights.new("sol", "SUN")
    sol.energy = 3.0
    sol.angle = math.radians(8)
    so = bpy.data.objects.new("sol", sol)
    sc.collection.objects.link(so)
    so.rotation_euler = (math.radians(50), 0, math.radians(-35))
    cam = bpy.data.cameras.new("cam")
    cam.lens = 70
    co = bpy.data.objects.new("cam", cam)
    sc.collection.objects.link(co)
    sc.camera = co
    return co


def apontar(cam, olho, alvo):
    cam.location = gb(olho)
    d = gb(alvo) - gb(olho)
    cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()


def main():
    bpy.ops.wm.open_mainfile(filepath=os.path.join(SAIDA, "tocha.blend"))
    obs = {o.name: o for o in bpy.context.scene.objects if o.type == "MESH"}
    usados = []
    for nome, prefixo in (("Suporte", os.path.join(TEX, "mesh_tocha_ferro")),
                          ("Cabo", os.path.join(TEX, "mesh_tocha_madeira")),
                          ("Ponta", os.path.join(SAIDA, "tocha_ponta"))):
        tex = texturas(prefixo)
        if tex:
            material_texturizado(obs[nome], tex)
            usados.append(nome)
    print("TEXTURAS_EM", usados)
    if "Suporte" in usados and "Cabo" in usados:
        exportar([obs["Suporte"], obs["Cabo"]], os.path.join(SAIDA, "tocha.glb"))
    elif "--previa" not in sys.argv:
        print("AVISO: sem texturas do Suporte e do Cabo; tocha.glb não foi regravado")

    cam = cena_previa()
    alvo = (0.0, 0.12, 0.12)
    vistas = [
        ((0.62, 0.30, 0.75), alvo, 70),        # três quartos de frente
        ((0.93, 0.10, 0.30), (0.0, 0.12, 0.12), 70),  # quase de perfil: inclinação e distância da parede
        ((0.55, 0.25, 0.80), (0.0, 0.25, 0.20), 85),  # perto: ponta e colar
    ]
    arquivos = []
    for i, (dirc, a, lente) in enumerate(vistas):
        d = Vector(dirc).normalized()
        olho = Vector(a) + d * (1.3 if i < 2 else 0.62)
        cam.data.lens = lente
        apontar(cam, olho, a)
        f = os.path.join(VISTAS_DIR, "tocha_vista%d.png" % i)
        bpy.context.scene.render.filepath = f
        bpy.ops.render.render(write_still=True)
        arquivos.append(f)
    # junta as três vistas lado a lado
    ims = [bpy.data.images.load(f) for f in arquivos]
    w, h = ims[0].size
    folha = bpy.data.images.new("previa", w * 3, h)
    px = [0.0] * (w * 3 * h * 4)
    for k, im in enumerate(ims):
        src = list(im.pixels)
        for y in range(h):
            o = (y * w * 3 + k * w) * 4
            px[o:o + w * 4] = src[y * w * 4:(y + 1) * w * 4]
    folha.pixels = px
    folha.filepath_raw = os.path.join(SAIDA, "tocha_preview.png")
    folha.file_format = "PNG"
    folha.save()
    print("PREVIA", folha.filepath_raw)


main()
