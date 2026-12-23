"""Procura faces viradas e buracos: atira raios de fora contra cada GLB e conta quantos batem primeiro no verso de uma
face opaca (com cull de verso, o Godot mostraria um buraco ali).

    blender -b --python verso.py -- a.glb b.glb ...
"""

import math
import sys
from collections import Counter

import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree


def main():
    for arq in sys.argv[sys.argv.index("--") + 1:]:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        bpy.ops.import_scene.gltf(filepath=arq)
        vs, fs, dono = [], [], []
        for o in (o for o in bpy.context.scene.objects if o.type == "MESH"):
            alfa = [any(n.type == "MATH" for n in m.node_tree.nodes) for m in o.data.materials]
            b = len(vs)
            vs.extend(o.matrix_world @ v.co for v in o.data.vertices)
            for p in o.data.polygons:
                if not alfa[p.material_index]:
                    fs.append(tuple(b + i for i in p.vertices))
                    dono.append(o.name)
        bvh = BVHTree.FromPolygons(vs, fs)
        lo = Vector([min(v[i] for v in vs) for i in range(3)])
        hi = Vector([max(v[i] for v in vs) for i in range(3)])
        c, r = (lo + hi) / 2, (hi - lo).length / 2
        tot, ruim, onde = 0, 0, Counter()
        for k in range(40):
            z = 0.02 + 0.95 * (k + 0.5) / 40             # do horizonte até quase o zênite (as bases são abertas embaixo)
            a = k * 2.399963
            q = math.sqrt(max(0, 1 - z * z))
            d = -Vector((q * math.cos(a), q * math.sin(a), z))
            u = d.orthogonal().normalized()
            w = d.cross(u)
            for i in range(70):
                for j in range(70):
                    o = c - d * r * 3 + u * (r * (i / 34.5 - 1)) + w * (r * (j / 34.5 - 1))
                    h = bvh.ray_cast(o, d)
                    if h[0] is None:
                        continue
                    tot += 1
                    if h[1].dot(d) > 0:
                        ruim += 1
                        onde[(dono[h[2]], *(round(x * 4) / 4 for x in h[0]))] += 1
        print(f"VERSO {arq.replace(chr(92), '/').split('/')[-1]}: {ruim} de {tot} raios ({100 * ruim / max(tot, 1):.3f}%)", onde.most_common(8))


main()
