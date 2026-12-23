"""Confere os GLBs prontos sem Blender nem Godot (Python do sistema + numpy): formato, nomes, texturas,
triângulos, normais unitárias, UV dentro de 0..1, triângulos degenerados e a caixa em coordenadas do
Godot. `python tools/modelos/anyfire/conferir_glb.py [glb...]`"""
import glob
import json
import os
import struct
import sys

import numpy as np

AQUI = os.path.dirname(os.path.abspath(__file__))
PROPS = os.path.join(AQUI, "..", "..", "..", "addons", "anyfire", "props")
TIPO = {5121: np.uint8, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
N = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}


def abrir(p):
    d = open(p, "rb").read()
    assert d[:4] == b"glTF"
    n = struct.unpack("<I", d[12:16])[0]
    j = json.loads(d[20:20 + n])
    return j, d[20 + n + 8:], len(d)


def ler(j, b, i):
    a = j["accessors"][i]
    v = j["bufferViews"][a["bufferView"]]
    o = v.get("byteOffset", 0) + a.get("byteOffset", 0)
    n = N[a["type"]]
    return np.frombuffer(b, TIPO[a["componentType"]], a["count"] * n, o).reshape(-1, n)


ruim = 0
for p in sys.argv[1:] or sorted(glob.glob(os.path.join(PROPS, "*", "*.glb"))):
    j, b, tam = abrir(p)
    total = 0
    print("%s  %d KB  gerador: %s" % (os.path.basename(p), tam // 1024, j["asset"].get("generator", "?")))
    for im in j.get("images", []):
        print("   imagem %-8s %s %d KB" % (im.get("name"), im["mimeType"], j["bufferViews"][im["bufferView"]]["byteLength"] // 1024))
    for m in j.get("materials", []):
        pbr = m["pbrMetallicRoughness"]
        falta = [k for k, ok in (("albedo", "baseColorTexture" in pbr), ("orm", "metallicRoughnessTexture" in pbr), ("normal", "normalTexture" in m), ("ao", "occlusionTexture" in m)) if not ok]
        print("   material %-13s dupla face: %s%s" % (m["name"], m.get("doubleSided", False), "  FALTA " + ",".join(falta) if falta else ""))
        ruim += bool(falta)
    for no in j["nodes"]:
        if "mesh" not in no:
            continue
        t = np.array(no.get("translation", [0, 0, 0]))
        tris, prob, mn, mx = 0, [], np.full(3, 9e9), np.full(3, -9e9)
        for pr in j["meshes"][no["mesh"]]["primitives"]:
            at = pr["attributes"]
            pos, nor, uv = ler(j, b, at["POSITION"]), ler(j, b, at["NORMAL"]), ler(j, b, at["TEXCOORD_0"])
            ix = ler(j, b, pr["indices"]).reshape(-1, 3)
            tris += len(ix)
            mn, mx = np.minimum(mn, pos.min(0)), np.maximum(mx, pos.max(0))
            if np.abs(np.linalg.norm(nor, axis=1) - 1).max() > 0.01:
                prob.append("normais")
            if uv.min() < -1e-4 or uv.max() > 1.0001 or not np.isfinite(uv).all():
                prob.append("uv")
            if "TANGENT" not in at:
                prob.append("sem tangente")
            ar = np.linalg.norm(np.cross(pos[ix[:, 1]] - pos[ix[:, 0]], pos[ix[:, 2]] - pos[ix[:, 0]]), axis=1) / 2
            fl = np.cross(pos[ix[:, 1]] - pos[ix[:, 0]], pos[ix[:, 2]] - pos[ix[:, 0]])
            vira = (np.einsum("ij,ij->i", fl, nor[ix].sum(1)) < 0) & (ar > 1e-8)
            if (ar < 1e-10).sum():
                prob.append("%d degenerados" % (ar < 1e-10).sum())
            if vira.sum():
                prob.append("%d com normal contrária à face" % vira.sum())
        total += tris
        print("   nó %-14s %5d tris  %d superf.  origem %s  caixa %s .. %s  %s" % (
            no["name"], tris, len(j["meshes"][no["mesh"]]["primitives"]), np.round(t, 3).tolist(), np.round(mn + t, 3).tolist(), np.round(mx + t, 3).tolist(), "; ".join(prob) or "ok"))
        if "rotation" in no or "scale" in no:
            print("      ATENÇÃO: nó com rotação ou escala", no.get("rotation"), no.get("scale"))
            ruim += 1
    print("   total %d tris" % total)
    ruim += tam > 3 * 1024 * 1024 or total > 12000
print("PROBLEMAS:", ruim)
