"""Prévia de um GLB (lido de volta, como o Godot vai ver): Cycles na CPU, sol + céu, chão neutro.

    blender -b --python previa.py -- <arquivo.glb> <saida.png> [az=35] [el=14] [dist=0] [alvo_z=-1] [lente=50] [lado=800]
    [alvo_x=0] [alvo_y=0] [chao=meadow]

`az` em graus a partir da frente (+Z do Godot = -Y do Blender), para a direita. `dist` 0 = enquadra sozinho.
"""

import math
import os
import sys

import bpy
from mathutils import Vector

AQUI = os.path.dirname(os.path.abspath(__file__))
RAIZ = os.path.normpath(os.path.join(AQUI, "..", "..", ".."))


def main():
    a = sys.argv[sys.argv.index("--") + 1:]
    op = dict(az=35.0, el=14.0, dist=0.0, alvo_z=-1.0, lente=50.0, lado=800, alvo_x=0.0, alvo_y=0.0, chao="", so_chao=0, verso=0, amostras=48, sol_az=-40.0)
    for x in a[2:]:
        k, v = x.split("=")
        op[k] = v if k == "chao" else float(v)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=a[0])
    obs = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    lo, hi = Vector((1e9,) * 3), Vector((-1e9,) * 3)
    for o in obs:
        for v in o.data.vertices:
            p = o.matrix_world @ v.co
            for i in range(3):
                lo[i], hi[i] = min(lo[i], p[i]), max(hi[i], p[i])
        # COLOR_0 multiplica o albedo (é o que o Godot faz)
        if o.data.color_attributes:
            nome = o.data.color_attributes[0].name
            for m in o.data.materials:
                nt = m.node_tree
                if nt.nodes.get("cor0"):
                    continue
                b = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
                l = b.inputs["Base Color"].links
                if not l or l[0].from_node.type != "TEX_IMAGE":
                    continue
                src = l[0].from_socket
                c = nt.nodes.new("ShaderNodeVertexColor")
                c.name = "cor0"
                c.layer_name = nome
                mx = nt.nodes.new("ShaderNodeMix")
                mx.data_type = "RGBA"
                mx.blend_type = "MULTIPLY"
                mx.inputs["Factor"].default_value = 1.0
                nt.links.new(src, mx.inputs[6])
                nt.links.new(c.outputs["Color"], mx.inputs[7])
                nt.links.new(mx.outputs[2], b.inputs["Base Color"])
    if op["verso"]:     # pinta de magenta toda face vista por trás (o Godot não a desenharia)
        for m in {m for o in obs for m in o.data.materials}:
            nt = m.node_tree
            if any(n.type == "MATH" for n in nt.nodes):      # recorte por alfa: cartões de duas faces, não entram no teste
                continue
            saida = next(n for n in nt.nodes if n.type == "OUTPUT_MATERIAL")
            orig = saida.inputs["Surface"].links[0].from_socket
            g, e, x = (nt.nodes.new(t) for t in ("ShaderNodeNewGeometry", "ShaderNodeEmission", "ShaderNodeMixShader"))
            e.inputs["Color"].default_value = (1, 0, 1, 1)
            e.inputs["Strength"].default_value = 3
            nt.links.new(g.outputs["Backfacing"], x.inputs[0])
            nt.links.new(orig, x.inputs[1])
            nt.links.new(e.outputs[0], x.inputs[2])
            nt.links.new(x.outputs[0], saida.inputs["Surface"])
    sc = bpy.context.scene
    if op["so_chao"]:
        for o in obs:
            o.hide_render = True
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = int(op["amostras"])
    sc.cycles.use_denoising = True
    sc.cycles.transparent_max_bounces = 24
    sc.render.threads_mode = "FIXED"
    sc.render.threads = 18
    sc.render.resolution_x = sc.render.resolution_y = int(op["lado"])
    sc.view_settings.view_transform = "AgX"
    sc.view_settings.look = "AgX - Medium High Contrast"
    w = bpy.data.worlds.new("ceu")
    w.use_nodes = True
    bg = w.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (0.42, 0.52, 0.66, 1)
    bg.inputs["Strength"].default_value = 0.75
    sc.world = w
    bpy.ops.mesh.primitive_plane_add(size=600)
    ch = bpy.context.active_object
    mc = bpy.data.materials.new("chao")
    mc.use_nodes = True
    b = mc.node_tree.nodes["Principled BSDF"]
    b.inputs["Roughness"].default_value = 0.95
    b.inputs["Base Color"].default_value = (0.20, 0.19, 0.17, 1)
    if op["chao"]:
        nt = mc.node_tree
        rep = {"meadow": 4.0, "dirt": 3.0, "concrete": 4.0}[op["chao"]]
        tc = nt.nodes.new("ShaderNodeTexCoord")
        mp = nt.nodes.new("ShaderNodeMapping")
        mp.inputs["Scale"].default_value = (1 / rep,) * 3
        nt.links.new(tc.outputs["Object"], mp.inputs["Vector"])
        base = os.path.join(RAIZ, "assets", "textures", "anyfire", op["chao"])
        for mapa in ("albedo", "normal", "orm"):
            t = nt.nodes.new("ShaderNodeTexImage")
            t.image = bpy.data.images.load(f"{base}_{mapa}.png")
            nt.links.new(mp.outputs["Vector"], t.inputs["Vector"])
            if mapa == "albedo":
                nt.links.new(t.outputs["Color"], b.inputs["Base Color"])
                continue
            t.image.colorspace_settings.name = "Non-Color"
            if mapa == "normal":
                nm = nt.nodes.new("ShaderNodeNormalMap")
                nt.links.new(t.outputs["Color"], nm.inputs["Color"])
                nt.links.new(nm.outputs["Normal"], b.inputs["Normal"])
            else:
                s = nt.nodes.new("ShaderNodeSeparateColor")
                nt.links.new(t.outputs["Color"], s.inputs["Color"])
                nt.links.new(s.outputs["Green"], b.inputs["Roughness"])
    ch.data.materials.append(mc)
    sol = bpy.data.lights.new("sol", "SUN")
    sol.energy = 3.6
    sol.angle = math.radians(2)
    sol.color = (1.0, 0.94, 0.85)
    so = bpy.data.objects.new("sol", sol)
    sc.collection.objects.link(so)
    so.rotation_euler = (math.radians(48), 0, math.radians(op["sol_az"]))
    cam = bpy.data.cameras.new("cam")
    cam.lens = op["lente"]
    co = bpy.data.objects.new("cam", cam)
    sc.collection.objects.link(co)
    sc.camera = co
    tam = hi - lo
    alvo = Vector((op["alvo_x"], op["alvo_y"], op["alvo_z"] if op["alvo_z"] >= 0 else (lo.z + hi.z) / 2))
    if not op["alvo_x"] and not op["alvo_y"]:
        alvo.x, alvo.y = (lo.x + hi.x) / 2, (lo.y + hi.y) / 2
    d = op["dist"] or 1.12 * max(tam.length * 0.80, tam.z * 1.15) / (2 * math.tan(cam.angle / 2))
    az, el = math.radians(op["az"]), math.radians(op["el"])
    co.location = alvo + Vector((math.sin(az) * math.cos(el), -math.cos(az) * math.cos(el), math.sin(el))) * d
    co.rotation_euler = (alvo - co.location).to_track_quat("-Z", "Y").to_euler()
    sc.render.filepath = os.path.abspath(a[1])
    os.makedirs(os.path.dirname(sc.render.filepath), exist_ok=True)
    bpy.ops.render.render(write_still=True)
    print("PREVIA", sc.render.filepath, "dist", round(d, 2))


main()
