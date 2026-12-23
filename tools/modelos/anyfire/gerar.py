"""Gera os props do AnyFire: modela, texturiza, exporta o GLB, confere e renderiza a prévia.

    "D:\\Program Files\\Blender_5_2\\client\\blender.exe" -b --python-exit-code 1 \
        --python tools/modelos/anyfire/gerar.py -- hand_torch campfire ...

Sem nomes, gera todos. Opções: `--rapido` (textura de 512 e poucas amostras, para olhar a forma),
`--so-previa` (só confere e renderiza o GLB que já existe).

Saídas: addons/anyfire/props/<prop>/<prop>.glb, tools/modelos/anyfire/blend/<prop>.blend (as malhas
com os materiais procedurais, antes do bake), tools/modelos/anyfire/previews/<prop>.png e o
relatório em tools/modelos/anyfire/relatorio.json (triângulos, tamanho, caixas e âncoras).
"""

import importlib
import json
import math
import os
import sys
import time

import bpy
from mathutils import Vector

AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, AQUI)
sys.dont_write_bytecode = True
import oficina as of  # noqa: E402

# prop → (módulo, resolução do atlas)
PROPS = {
    "hand_torch": ("hand_torch", 1024),
    "campfire": ("campfire", 1024),
    "brazier": ("brazier", 1024),
    "candles": ("candles", 1024),
    "explosive_barrel": ("explosive_barrel", 1024),
    "barrel_debris": ("barrel_debris", 1024),
    "fire_barrel": ("fire_barrel", 1024),
    "crystal_brazier": ("crystal_brazier", 1024),
    "flamethrower": ("flamethrower", 1024),
    "rocket_nozzle": ("rocket_nozzle", 1024),
    "gas_burner": ("gas_burner", 1024),
}
PASTA = {"barrel_debris": "explosive_barrel"}
RELATORIO = os.path.join(AQUI, "relatorio.json")


def caminho_glb(prop):
    return os.path.join(of.SAIDA, PASTA.get(prop, prop), prop + ".glb")


def gerar(prop, rapido):
    modulo, res = PROPS[prop]
    t0 = time.time()
    of.limpar()
    sc = bpy.context.scene
    d = importlib.import_module(modulo).construir()
    pecas = d["pecas"]
    nomes = [m.nome for m in pecas]
    slots = [list(m.mats) for m in pecas]
    ao_dist = d.get("ao", 0.10)
    passes, mats = {}, {}
    for nome, fn in d["mats"].items():
        mats[nome], passes[nome] = of.montar_material(nome, fn, ao_dist)
    obs = []
    for m, sl in zip(pecas, slots):
        ob = m.objeto(d.get("angulo", 40.0))
        for s in sl:
            ob.data.materials.append(mats[s])
        obs.append(ob)
    ob = of.juntar(obs, prop)
    uv = of.desdobrar(ob, margem=d.get("margem", 0.003))
    of.pesar_normais(ob)
    print("MALHA", prop, "tris", len(ob.data.polygons), "uv", uv, "%.0fs" % (time.time() - t0))
    os.makedirs(os.path.join(AQUI, "blend"), exist_ok=True)
    if not rapido:
        arq = os.path.join(AQUI, "blend", prop + ".blend")
        bpy.ops.wm.save_as_mainfile(filepath=arq, compress=True, relative_remap=True)
    tex = of.assar(ob, prop, passes, 512 if rapido else res, 4 if rapido else 32)
    print("BAKE", prop, "%.0fs" % (time.time() - t0))
    finais = {}
    for i, slot in enumerate(ob.material_slots):
        nome = slot.material.name
        slot.material.name = nome + "_proc"
        finais[nome] = of.material_final(nome, tex)
        slot.material = finais[nome]
    obs = of.separar(ob, nomes, d.get("origens", {}))
    of.exportar(obs, caminho_glb(prop))
    print("GLB", prop, "%.0fs" % (time.time() - t0))
    return d.get("ancoras", {}), d.get("camera", {})


def conferir(prop, ancoras):
    """Reimporta o GLB e mede: objetos, materiais, triângulos, caixas (em coordenadas do Godot)."""
    of.limpar()
    glb = caminho_glb(prop)
    bpy.ops.import_scene.gltf(filepath=glb)
    r = {"arquivo": os.path.relpath(glb, of.RAIZ).replace("\\", "/"), "KB": round(os.path.getsize(glb) / 1024),
         "objetos": {}, "triangulos": 0,
         "texturas": sorted("%s %dx%d %s" % (i.name, i.size[0], i.size[1], i.file_format) for i in bpy.data.images if i.size[0])}
    for o in sorted(bpy.context.scene.objects, key=lambda o: o.name):
        if o.type != "MESH":
            continue
        ps = [o.matrix_world @ v.co for v in o.data.vertices]
        tris = sum(len(f.vertices) - 2 for f in o.data.polygons)
        r["triangulos"] += tris
        r["objetos"][o.name] = {
            "tris": tris, "vertices": len(ps), "materiais": [s.material.name for s in o.material_slots],
            "origem": of.godot(o.matrix_world.translation), "tem_uv": bool(o.data.uv_layers),
            "min": [round(min(p.x for p in ps), 3), round(min(p.z for p in ps), 3), round(-max(p.y for p in ps), 3)],
            "max": [round(max(p.x for p in ps), 3), round(max(p.z for p in ps), 3), round(-min(p.y for p in ps), 3)]}
    r["ancoras_godot"] = ancoras
    return r


def previa(prop, cam_cfg):
    """Três pontos de luz, chão neutro, câmera enquadrada pela caixa. Duas vistas se pedir `perto`."""
    sc = bpy.context.scene
    obs = [o for o in sc.objects if o.type == "MESH"]
    ps = [o.matrix_world @ v.co for o in obs for v in o.data.vertices]
    mn = Vector((min(p.x for p in ps), min(p.y for p in ps), min(p.z for p in ps)))
    mx = Vector((max(p.x for p in ps), max(p.y for p in ps), max(p.z for p in ps)))
    c, raio = (mn + mx) / 2, (mx - mn).length / 2
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.render.threads_mode = "FIXED"
    sc.render.threads = 18
    sc.cycles.samples = 64
    sc.cycles.use_denoising = True
    sc.render.resolution_x = sc.render.resolution_y = 800
    sc.view_settings.view_transform = "AgX"
    sc.view_settings.look = "AgX - Medium High Contrast"
    w = bpy.data.worlds.new("mundo")
    w.use_nodes = True
    w.node_tree.nodes["Background"].inputs["Color"].default_value = (0.55, 0.6, 0.68, 1)
    w.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.30
    sc.world = w
    bpy.ops.mesh.primitive_plane_add(size=raio * 60, location=(c.x, c.y, mn.z - 0.0005))
    ch = bpy.data.materials.new("chao")
    ch.use_nodes = True
    ch.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.11, 0.107, 0.104, 1)
    ch.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 0.85
    bpy.context.active_object.data.materials.append(ch)

    def luz(azim, elev, dist, tam, pot, cor):
        l = bpy.data.lights.new("luz", "AREA")
        l.size = tam * raio
        l.energy = pot * raio * raio
        l.color = cor
        o = bpy.data.objects.new("luz", l)
        a, e = math.radians(azim), math.radians(elev)
        o.location = c + Vector((math.cos(a) * math.cos(e), math.sin(a) * math.cos(e), math.sin(e))) * dist * raio
        o.rotation_euler = (c - o.location).to_track_quat("-Z", "Y").to_euler()
        sc.collection.objects.link(o)

    az = cam_cfg.get("azim", -60.0)
    luz(az - 45, 48, 4.0, 1.6, 230.0, (1.0, 0.95, 0.88))   # principal
    luz(az + 60, 18, 4.5, 3.0, 60.0, (0.80, 0.88, 1.0))    # preenchimento
    luz(az + 175, 40, 4.0, 1.5, 230.0, (1.0, 0.97, 0.92))  # contorno
    cam = bpy.data.cameras.new("cam")
    cam.lens = 60
    co = bpy.data.objects.new("cam", cam)
    sc.collection.objects.link(co)
    sc.camera = co
    vistas = [("", az, cam_cfg.get("elev", 18.0), c, cam_cfg.get("dist", 3.7) * raio)]
    if "perto" in cam_cfg:
        p = cam_cfg["perto"]
        vistas.append(("_perto", p.get("azim", az), p.get("elev", 25.0), Vector(p["alvo"]), p["dist"]))
    for suf, azim, elev, alvo, dist in vistas:
        a, e = math.radians(azim), math.radians(elev)
        co.location = alvo + Vector((math.cos(a) * math.cos(e), math.sin(a) * math.cos(e), math.sin(e))) * dist
        co.rotation_euler = (alvo - co.location).to_track_quat("-Z", "Y").to_euler()
        cam.clip_start = 0.01
        sc.render.filepath = os.path.join(AQUI, "previews", prop + suf + ".png")
        sc.render.image_settings.file_format = "PNG"
        bpy.ops.render.render(write_still=True)


def main():
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    rapido = "--rapido" in args
    so_previa = "--so-previa" in args
    nomes = [a for a in args if not a.startswith("--")] or list(PROPS)
    rel = json.load(open(RELATORIO, encoding="utf-8")) if os.path.exists(RELATORIO) else {}
    for prop in nomes:
        if so_previa:
            of.limpar()
            d = importlib.import_module(PROPS[prop][0]).construir()
            anc, cam = d.get("ancoras", {}), d.get("camera", {})
        else:
            anc, cam = gerar(prop, rapido)
        rel[prop] = conferir(prop, anc)
        print("CONFERIDO", prop, json.dumps(rel[prop], ensure_ascii=False))
        previa(prop, cam)
        json.dump(rel, open(RELATORIO, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
        print("PREVIA", prop)


main()
