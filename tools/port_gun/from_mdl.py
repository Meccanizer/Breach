"""Steps 1 and 2 for a gun that comes as a compiled Source model: no Blender needed.
  python tools/port_gun/from_mdl.py <gun.json> <model without .mdl> <materials folder with .vtf> <out folder>
Writes what build_gun.py reads: parts.glb, split by the model's bones, and its pictures.
"""
import json
import struct
import sys

import numpy as np
from PIL import Image

import mdl
import mdl_anim

gun = json.load(open(sys.argv[1], encoding="utf-8"))
base, materials, out = sys.argv[2:5]
mdl.load(base)
TILE = 1024
scale, move = gun["scale"], np.array(gun["move"])
turn = np.array([[-1, 0, 0], [0, 0, 1], [0, 1, 0]], float) # Source: barrel -Y, up Z. Godot: right, up, back


def vtf(name):
    b = open("%s/%s.vtf" % (materials, name), "rb").read()
    w, h = struct.unpack_from("<HH", b, 16)
    assert struct.unpack_from("<i", b, 52)[0] == 15, "only DXT5: " + name
    return Image.frombytes("RGBA", (w, h), b[-w * h:], "bcn", 3).convert("RGB") # the largest size comes last


names = gun["textures"] # name -> true for steel
tiles = {n: (i % 2, i // 2) for i, n in enumerate(names)}
color, metal = Image.new("RGB", (TILE * 2, TILE * 2)), Image.new("L", (TILE * 2, TILE * 2))
for n, (a, b) in tiles.items():
    picture = vtf(n)
    color.paste(picture, (a * TILE, b * TILE))
    metal.paste(255 if names[n] else 0, (a * TILE, b * TILE, a * TILE + picture.width, b * TILE + picture.height))
color.save(out + "/color.png")
metal.save(out + "/metal.png")
for name, value in (("normal", (128, 128, 255)), ("rough", (150, 150, 150)), ("open", (255, 255, 255))):
    Image.new("RGB", color.size, value).save("%s/%s.png" % (out, name))

# Every part where the model's standing clip has it: the file's own pose may differ, as the magazine does here
bind = mdl_anim.bind()
idle = mdl_anim.pose("idle", 0)
frame = next(i for i, b in enumerate(mdl.bones) if b["name"] == "ak_frame")
stand = [bind[frame] @ np.linalg.inv(idle[frame]) @ idle[i] @ np.linalg.inv(bind[i]) for i in range(len(bind))]

found = {}
for group, models in mdl.parts():
    for texture, faces in models[gun.get("choose", {}).get(group, 0)][1]:
        bone = mdl.V["b"][faces[:, 0], 0]
        for k in np.unique(bone):
            part = gun["bones"].get(mdl.bones[k]["name"], "Rifle")
            if part:
                found.setdefault(part, []).append((texture, faces[bone == k], stand[k]))

chunks, views, accessors, meshes, nodes = bytearray(), [], [], [], []


def add(values, kind, component, target):
    views.append({"buffer": 0, "byteOffset": len(chunks), "byteLength": values.nbytes, "target": target})
    chunks.extend(values.tobytes())
    accessors.append({"bufferView": len(views) - 1, "componentType": component, "count": len(values), "type": kind})
    if kind == "VEC3":
        accessors[-1].update(min=values.min(0).tolist(), max=values.max(0).tolist())
    return len(accessors) - 1


for part, pieces in found.items():
    place, normal, spot, index, at = [], [], [], [], 0
    for texture, faces, d in pieces:
        corners, local = np.unique(faces, return_inverse=True)
        v = mdl.V[corners]
        place.append((v["pos"] @ d[:3, :3].T + d[:3, 3]) @ turn.T * scale + move)
        normal.append(v["nor"] @ d[:3, :3].T @ turn.T)
        spot.append((np.clip(v["uv"], 0, 1) + tiles[texture]) / 2)
        index.append(local.reshape(-1, 3)[:, ::-1] + at) # Source winds the other way round
        at += len(corners)
    place, normal, spot = (np.concatenate(a).astype(np.float32) for a in (place, normal, spot))
    index = np.concatenate(index).astype(np.uint32).reshape(-1, 1)
    print(part, len(index) // 3, place.min(0).round(3), place.max(0).round(3))
    meshes.append({"primitives": [{"attributes": {"POSITION": add(place, "VEC3", 5126, 34962), "NORMAL": add(normal, "VEC3", 5126, 34962),
                                                  "TEXCOORD_0": add(spot, "VEC2", 5126, 34962)}, "indices": add(index, "SCALAR", 5125, 34963)}]})
    nodes.append({"name": part, "mesh": len(meshes) - 1})

j = {"asset": {"version": "2.0"}, "scene": 0, "scenes": [{"nodes": list(range(len(nodes)))}], "nodes": nodes, "meshes": meshes,
     "accessors": accessors, "bufferViews": views, "buffers": [{"byteLength": len(chunks)}]}
text = json.dumps(j).encode()
text += b" " * (-len(text) % 4)
with open(out + "/parts.glb", "wb") as f:
    f.write(struct.pack("<4sII", b"glTF", 2, 28 + len(text) + len(chunks)) + struct.pack("<I4s", len(text), b"JSON") + text + struct.pack("<I4s", len(chunks), b"BIN\0") + chunks)
