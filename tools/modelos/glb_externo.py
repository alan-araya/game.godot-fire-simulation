"""Tira as texturas de dentro dos GLB e deixa cada uma num arquivo só.

O Blender grava as imagens dentro do GLB e o Godot as extrai de novo ao lado dele: cada textura
ficava duas vezes no repositório. Aqui o GLB passa a apontar para o arquivo (`uri`), com o mesmo
nome que o Godot dava. Textura igual em mais de um modelo vai para a pasta comum.

    python tools/modelos/glb_externo.py addons/anyfire/props
    python tools/modelos/glb_externo.py assets/models/anyfire --comum texturas

Pode rodar de novo: GLB sem imagem dentro não muda.
"""
import argparse
import hashlib
import json
import os
import struct
from collections import defaultdict

EXT = {"image/jpeg": ".jpg", "image/png": ".png"}


def read(path):
    b = open(path, "rb").read()
    assert b[:4] == b"glTF", path
    n = struct.unpack("<I", b[12:16])[0]
    doc = json.loads(b[20:20 + n])
    rest = b[20 + n:]
    size = struct.unpack("<I", rest[:4])[0] if rest else 0
    return doc, rest[8:8 + size]


def write(path, doc, blob):
    text = json.dumps(doc, separators=(",", ":"), ensure_ascii=False).encode()
    text += b" " * (-len(text) % 4)
    blob += b"\0" * (-len(blob) % 4)
    doc_size = 12 + 8 + len(text) + 8 + len(blob)
    with open(path, "wb") as f:
        f.write(struct.pack("<4sII", b"glTF", 2, doc_size))
        f.write(struct.pack("<I4s", len(text), b"JSON") + text)
        f.write(struct.pack("<I4s", len(blob), b"BIN\0") + blob)


def image_bytes(doc, blob, image):
    v = doc["bufferViews"][image["bufferView"]]
    at = v.get("byteOffset", 0)
    return blob[at:at + v["byteLength"]]


def strip(doc, blob, gone):
    """Refaz o buffer sem as imagens e renumera os bufferViews."""
    views, new_blob, index = [], b"", {}
    for i, v in enumerate(doc["bufferViews"]):
        if i in gone:
            continue
        at = v.get("byteOffset", 0)
        new_blob += b"\0" * (-len(new_blob) % 4)
        index[i] = len(views)
        views.append({**v, "byteOffset": len(new_blob)})
        new_blob += blob[at:at + v["byteLength"]]
    for a in doc.get("accessors", []):
        if "bufferView" in a:
            a["bufferView"] = index[a["bufferView"]]
        for part in a.get("sparse", {}).values():
            if isinstance(part, dict):
                part["bufferView"] = index[part["bufferView"]]
    doc["bufferViews"] = views
    doc["buffers"] = [{"byteLength": len(new_blob)}]
    return new_blob


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("pasta")
    p.add_argument("--comum", default="", help="subpasta das texturas usadas por mais de um modelo")
    args = p.parse_args()

    models = [os.path.join(b, f) for b, _, fs in os.walk(args.pasta) for f in fs if f.endswith(".glb")]
    docs = {m: read(m) for m in sorted(models)}
    users = defaultdict(set)
    for m, (doc, blob) in docs.items():
        assert not doc.get("extensionsUsed"), f"{m}: extensões não tratadas {doc['extensionsUsed']}"
        for im in doc.get("images", []):
            if "bufferView" in im:
                users[hashlib.md5(image_bytes(doc, blob, im)).hexdigest()].add(m)
    shared = {}
    for m, (doc, blob) in docs.items():
        here = os.path.dirname(m)
        stem = os.path.splitext(os.path.basename(m))[0]
        gone, before = set(), os.path.getsize(m)
        for im in doc.get("images", []):
            if "bufferView" not in im:
                continue
            data = image_bytes(doc, blob, im)
            key = hashlib.md5(data).hexdigest()
            own = os.path.join(here, f"{stem}_{im['name']}{EXT[im['mimeType']]}")
            target = own
            if args.comum and len(users[key]) > 1:
                if key not in shared:
                    name, n = im["name"], 1
                    while f"{name}{EXT[im['mimeType']]}" in shared.values():
                        n += 1
                        name = f"{im['name']}_{n}"
                    shared[key] = f"{name}{EXT[im['mimeType']]}"
                target = os.path.join(args.pasta, args.comum, shared[key])
                for old in (own, own + ".import"):
                    if os.path.exists(old):
                        os.remove(old)
            os.makedirs(os.path.dirname(target), exist_ok=True)
            if os.path.exists(target):
                assert open(target, "rb").read() == data, f"{target} é diferente da imagem dentro de {m}"
            else:
                open(target, "wb").write(data)
            gone.add(im.pop("bufferView"))
            im.pop("mimeType")
            im["uri"] = os.path.relpath(target, here).replace(os.sep, "/")
        if gone:
            write(m, doc, strip(doc, blob, gone))
            print(f"{m}: {before // 1024} -> {os.path.getsize(m) // 1024} KB")


if __name__ == "__main__":
    main()
