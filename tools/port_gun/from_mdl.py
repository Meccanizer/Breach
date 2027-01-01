"""Steps 1 and 2 for a gun that comes as a compiled Source model: no Blender needed.
  python tools/port_gun/from_mdl.py <gun.json> <model without .mdl> <materials folder with .vtf> <out folder>
Writes what build_gun.py reads: parts.glb, split by the model's bones, and its pictures.
A gun put together from several models (the json has "assembly") takes the animation model as <model> and the folder that
holds models/ and materials/ as the second path. Each entry of "assembly" is {"model", "at", "part"}: "at" is its place
against the frame bone; without one the model shares the animation model's bones and stands as its idle clip has it.
"""
import json
import os
import re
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
    path = "%s/%s.vtf" % (materials, name) if "/" not in name else "%s/materials/%s.vtf" % (materials, name)
    b = open(path, "rb").read()
    w, h = struct.unpack_from("<HH", b, 16)
    assert struct.unpack_from("<i", b, 52)[0] == 15, "only DXT5: " + name
    return Image.frombytes("RGBA", (w, h), b[-w * h:], "bcn", 3).convert("RGB") # the largest size comes last


def picture_of(texture):
    """The .vtf that the model's material names, for a model whose pictures lie in several folders."""
    count, at = struct.unpack_from("<2i", mdl.m, 212)
    for i in range(count):
        vmt = "%s/materials/%s%s.vmt" % (materials, mdl.S(mdl.I(mdl.m, at + 4 * i)).replace("\\", "/"), texture)
        if os.path.exists(vmt):
            return re.search(r'\$basetexture"?\s+"([^"]+)"', open(vmt, encoding="latin1").read(), re.I)[1].replace("\\", "/")
    raise SystemExit("no material for " + texture)


names = gun["textures"] # name -> true for steel
across = int(np.ceil(np.sqrt(len(names))))
tiles = {n: (i % across, i // across) for i, n in enumerate(names)}
pictures = {}

found = {}


def collect(stand, part, offset):
    """Sorts the loaded model's triangles by the game's part. stand: where each bone's vertices go."""
    for group, models in mdl.parts():
        if group in gun.get("skip", []):
            continue
        for texture, faces in models[gun.get("choose", {}).get(group, 0)][1]:
            pictures.setdefault(texture, picture_of(texture) if "assembly" in gun else texture)
            bone = mdl.V["b"][faces[:, 0], 0]
            for k in np.unique(bone):
                name = part or gun["bones"].get(mdl.bones[k]["name"], "Rifle")
                if name:
                    d = stand[k].copy()
                    d[:3, 3] += offset
                    found.setdefault(name, []).append((texture, faces[bone == k], d, mdl.V[faces[bone == k]]))


# Every part where the model's standing clip has it: the file's own pose may differ, as the magazine does here
bind = mdl_anim.bind()
idle = mdl_anim.pose("idle", 0)
names_of = [b["name"] for b in mdl.bones]
frame = names_of.index(gun.get("frame", "ak_frame"))
if "assembly" in gun:
    held = {n: np.linalg.inv(idle[frame]) @ idle[i] for i, n in enumerate(names_of)}
    for piece in gun["assembly"]:
        mdl.load("%s/%s" % (materials, piece["model"]))
        if "at" in piece:
            collect([np.eye(4)] * len(mdl.bones), piece.get("part", "Rifle"), np.array(piece["at"], float))
        else:
            rest = mdl_anim.bind()
            collect([held.get(b["name"], np.eye(4)) @ np.linalg.inv(rest[i]) for i, b in enumerate(mdl.bones)], None, 0)
else:
    collect([bind[frame] @ np.linalg.inv(idle[frame]) @ idle[i] @ np.linalg.inv(bind[i]) for i in range(len(bind))], None, 0)

missing = set(pictures) - set(names)
assert not missing, "textures not in the json: %s" % sorted(missing)
side = TILE * across
color, metal = Image.new("RGB", (side, side)), Image.new("L", (side, side))
for n, (a, b) in tiles.items():
    picture = vtf(pictures[n]).resize((TILE, TILE), Image.LANCZOS) # a wide picture keeps its corners' spots this way
    color.paste(picture, (a * TILE, b * TILE))
    metal.paste(255 if names[n] else 0, (a * TILE, b * TILE, (a + 1) * TILE, (b + 1) * TILE))
color.save(out + "/color.png")
metal.save(out + "/metal.png")
for name, value in (("normal", (128, 128, 255)), ("rough", (150, 150, 150)), ("open", (255, 255, 255))):
    Image.new("RGB", color.size, value).save("%s/%s.png" % (out, name))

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
    for texture, faces, d, corners_of in pieces:
        v = corners_of.reshape(-1) # their own model's corners: another may be loaded by now
        # A picture that repeats: each triangle is moved back onto it as a whole. Corners are shared where that agrees.
        turns = np.repeat(np.floor(corners_of["uv"].mean(1)), 3, 0)
        _, first, local = np.unique(np.column_stack([faces.reshape(-1), turns]), axis=0, return_index=True, return_inverse=True)
        v, uv = v[first], v["uv"][first] - turns[first]
        place.append((v["pos"] @ d[:3, :3].T + d[:3, 3]) @ turn.T * scale + move)
        normal.append(v["nor"] @ d[:3, :3].T @ turn.T)
        spot.append((np.clip(uv, 0, 1) + tiles[texture]) / across)
        index.append(local.reshape(-1, 3)[:, ::-1] + at) # Source winds the other way round
        at += len(first)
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
