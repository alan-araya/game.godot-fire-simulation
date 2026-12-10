"""Funções comuns aos scripts de modelagem (Blender 5.2, sem janela).

Uso: os scripts `tora.py` e `escudo.py` fazem `sys.path.insert(0, pasta_deste_arquivo)`
e importam daqui a limpeza da cena, o remesh, a relaxação, a checagem da malha e a exportação.

Regras da malha (a simulação de calor por vértice depende delas):
- um objeto só, fechado, 2-manifold, normais para fora;
- densidade uniforme (arestas de 2 a 4 cm), 10 a 30 mil vértices depois de soldar;
- UV, transformações aplicadas, exportação triangulada em glTF binário com +Y para cima.
"""

import math

import bmesh
import bpy
from mathutils import Vector


def limpar_cena():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def objeto_de_bmesh(bm, nome):
    me = bpy.data.meshes.new(nome)
    bm.to_mesh(me)
    ob = bpy.data.objects.new(nome, me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def ativar(ob):
    for o in bpy.context.scene.objects:
        o.select_set(False)
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob


def aplicar_modificadores(ob):
    ativar(ob)
    for m in list(ob.modifiers):
        bpy.ops.object.modifier_apply(modifier=m.name)


def juntar(objs, nome):
    """Junta vários objetos num só (sem união booleana: o remesh por voxel faz a união)."""
    for o in bpy.context.scene.objects:
        o.select_set(False)
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    ob = bpy.context.view_layer.objects.active
    ob.name = nome
    ob.data.name = nome
    return ob


def remesh_voxel(ob, tamanho):
    """Remesh por voxel (OpenVDB): une volumes sobrepostos e devolve quads de lado ~`tamanho`."""
    mod = ob.modifiers.new("remesh", "REMESH")
    mod.mode = "VOXEL"
    mod.voxel_size = tamanho
    mod.adaptivity = 0.0
    mod.use_smooth_shade = True
    aplicar_modificadores(ob)


def relaxar_tangencial(ob, iteracoes=4, fator=0.5):
    """Leva cada vértice para a média dos vizinhos só no plano tangente: iguala o tamanho
    das arestas sem encolher nem alisar a forma."""
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bm.verts.ensure_lookup_table()
    for _ in range(iteracoes):
        bm.normal_update()
        novos = []
        for v in bm.verts:
            if not v.link_edges:
                novos.append(v.co.copy())
                continue
            media = Vector((0.0, 0.0, 0.0))
            for e in v.link_edges:
                media += e.other_vert(v).co
            media /= len(v.link_edges)
            d = media - v.co
            n = v.normal
            d -= n * d.dot(n)
            novos.append(v.co + d * fator)
        for v, c in zip(bm.verts, novos):
            v.co = c
    bm.to_mesh(ob.data)
    bm.free()


def triangular(ob):
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bmesh.ops.triangulate(bm, faces=bm.faces[:], quad_method="BEAUTY", ngon_method="BEAUTY")
    bm.to_mesh(ob.data)
    bm.free()


def assentar_no_chao(ob):
    """Centro da base em x = y = 0 (centro da caixa) e ponto mais baixo em z = 0."""
    me = ob.data
    xs = [v.co.x for v in me.vertices]
    ys = [v.co.y for v in me.vertices]
    zs = [v.co.z for v in me.vertices]
    desloc = Vector((-(min(xs) + max(xs)) / 2, -(min(ys) + max(ys)) / 2, -min(zs)))
    for v in me.vertices:
        v.co += desloc
    return desloc


def desembrulhar(ob, angulo=66.0, margem=0.004):
    ativar(ob)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(angulo), island_margin=margem,
                             area_weight=0.0, correct_aspect=True, scale_to_bounds=False)
    bpy.ops.object.mode_set(mode="OBJECT")


def material_simples(ob, nome, cor):
    mat = bpy.data.materials.new(nome)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (*cor, 1.0)
        bsdf.inputs["Roughness"].default_value = 0.8
    ob.data.materials.clear()
    ob.data.materials.append(mat)


def checar(ob):
    """Números da malha para o relatório: manifold, normais, densidade, caixa."""
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bm.normal_update()
    borda = sum(1 for e in bm.edges if e.is_boundary)
    nao_manifold_arestas = sum(1 for e in bm.edges if not e.is_manifold)
    nao_manifold_verts = sum(1 for v in bm.verts if not v.is_manifold)
    soltos = sum(1 for v in bm.verts if not v.link_edges)
    # normais coerentes: recalcular não deve virar nenhuma face
    antes = [f.normal.copy() for f in bm.faces]
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    viradas = sum(1 for f, n in zip(bm.faces, antes) if f.normal.dot(n) < 0)
    volume = bm.calc_volume(signed=True)
    comp = [e.calc_length() for e in bm.edges]
    comp.sort()
    tris = sum(len(f.verts) - 2 for f in bm.faces)
    # pedaços desconexos
    vistos = set()
    pedacos = 0
    for v0 in bm.verts:
        if v0.index in vistos:
            continue
        pedacos += 1
        pilha = [v0]
        vistos.add(v0.index)
        while pilha:
            v = pilha.pop()
            for e in v.link_edges:
                o = e.other_vert(v)
                if o.index not in vistos:
                    vistos.add(o.index)
                    pilha.append(o)
    xs = [v.co.x for v in bm.verts]
    ys = [v.co.y for v in bm.verts]
    zs = [v.co.z for v in bm.verts]
    n = len(comp)
    r = {
        "vertices": len(bm.verts),
        "triangulos": tris,
        "arestas_de_borda": borda,
        "arestas_nao_manifold": nao_manifold_arestas,
        "vertices_nao_manifold": nao_manifold_verts,
        "vertices_soltos": soltos,
        "faces_viradas_ao_recalcular": viradas,
        "volume_m3": round(volume, 4),
        "pedacos": pedacos,
        "aresta_media_cm": round(100 * sum(comp) / n, 2),
        "aresta_p05_cm": round(100 * comp[int(n * 0.05)], 2),
        "aresta_p95_cm": round(100 * comp[int(n * 0.95)], 2),
        "aresta_min_cm": round(100 * comp[0], 2),
        "aresta_max_cm": round(100 * comp[-1], 2),
        # caixa em coordenadas do Godot (Y para cima): x = x, y = z, z = -y do Blender
        "caixa_godot_min": [round(min(xs), 3), round(min(zs), 3), round(-max(ys), 3)],
        "caixa_godot_max": [round(max(xs), 3), round(max(zs), 3), round(-min(ys), 3)],
    }
    bm.free()
    return r


def exportar(ob, caminho_glb, caminho_blend):
    bpy.context.preferences.filepaths.save_version = 0  # sem .blend1
    ativar(ob)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    bpy.ops.wm.save_as_mainfile(filepath=caminho_blend)
    bpy.ops.export_scene.gltf(
        filepath=caminho_glb,
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_apply=True,
        export_texcoords=True,
        export_normals=True,
        export_materials="EXPORT",
        export_image_format="NONE",
    )


def checar_glb(caminho_glb):
    """Reimporta o GLB, solda por posição e conta de novo (o que o Godot vai ver)."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=caminho_glb)
    obs = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    ob = obs[0]
    v_bruto = len(ob.data.vertices)
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-5)
    bm.to_mesh(ob.data)
    bm.free()
    ob.data.update()
    ativar(ob)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    r = checar(ob)
    r["objetos_no_glb"] = len(obs)
    r["vertices_no_glb_sem_soldar"] = v_bruto
    r["tem_uv"] = len(ob.data.uv_layers) > 0
    return r
