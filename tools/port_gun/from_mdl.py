"""Steps 1 and 2 for a gun that comes as a compiled Source model: no Blender needed.
  python tools/port_gun/from_mdl.py <gun.json> <model without .mdl> <materials folder with .vtf> <out folder>
Writes what build_gun.py reads: parts.glb, split by the model's bones, and its pictures.
A gun put together from several models (the json has "assembly") takes the animation model as <model> and the folder that
holds models/ and materials/ as the second path. With "vmt" a single model does the same. Without "textures" every picture
the model uses is taken, and "wood_by_color" tells wood from steel pixel by pixel. Each entry of "assembly" is {"model", "at", "part"}: "at" is its place
against the frame bone; without one the model shares the animation model's bones and stands as its idle clip has it.
"rest": {part: [clip, frame]} places a part as that clip has it instead, such as shells inside the gun. "yaw" turns the whole model.
"fold" turns what reaches above a height about a hinge, such as a sight leaf that is in the way: {"part", "above", "near": [z, z], "hinge": [y, z], "angle"}.
"cut": a bone; the triangles between it and other bones are left out.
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
    kind = struct.unpack_from("<i", b, 52)[0] # the largest size comes last
    if kind == 15:
        return Image.frombytes("RGBA", (w, h), b[-w * h:], "bcn", 3).convert("RGB")
    if kind in (13, 20): # DXT1
        return Image.frombytes("RGBA", (w, h), b[-w * h // 2:], "bcn", 1).convert("RGB")
    size, raw = {3: (3, "BGR"), 12: (4, "BGRA"), 16: (4, "BGRX"), 2: (3, "RGB"), 0: (4, "RGBA")}[kind]
    return Image.frombytes("RGB" if size == 3 else "RGBA", (w, h), b[-w * h * size:], "raw", raw).convert("RGB")


def picture_of(texture):
    """The .vtf that the model's material names, for a model whose pictures lie in several folders."""
    count, at = struct.unpack_from("<2i", mdl.m, 212)
    for i in range(count):
        where = mdl.S(mdl.I(mdl.m, at + 4 * i)).replace("\\", "/")
        for folder in (where, where.replace("arc9_fas", "fas")): # some packs were renamed after compiling
            vmt = "%s/materials/%s%s.vmt" % (materials, folder, texture)
            if os.path.exists(vmt):
                name = re.search(r'\$basetexture"?\s+"?([^"\s]+)', open(vmt, encoding="latin1").read(), re.I)[1].replace("\\", "/").removesuffix(".vtf")
                if not os.path.exists("%s/materials/%s.vtf" % (materials, name)):
                    name = name.replace("arc9_fas", "fas")
                return name
    raise SystemExit("no material for " + texture)


pictures = {}

found = {}


def part_of(bone):
    """The game's part a bone belongs to; a key ending in * stands for every bone that starts so."""
    if bone in gun["bones"]:
        return gun["bones"][bone]
    return next((part for key, part in gun["bones"].items() if key.endswith("*") and bone.startswith(key[:-1])), "Rifle")


def collect(stand, part, offset):
    """Sorts the loaded model's triangles by the game's part. stand: where each bone's vertices go."""
    for group, models in mdl.parts():
        if group in gun.get("skip", []):
            continue
        for texture, faces in models[gun.get("choose", {}).get(group, 0)][1]:
            if texture in gun.get("skip_textures", []):
                continue
            pictures.setdefault(texture, picture_of(texture) if "assembly" in gun or gun.get("vmt") else texture)
            if "cut" in gun: # the skin between this bone and its neighbors, which come apart in the model, would stand out as teeth
                own = np.array([b["name"] == gun["cut"] for b in mdl.bones])[mdl.V["b"][faces, 0]]
                faces = faces[(own == own[:, :1]).all(1)]
            bone = mdl.V["b"][faces[:, 0], 0]
            for k in np.unique(bone):
                name = part or part_of(mdl.bones[k]["name"])
                if name:
                    d = stand[k].copy()
                    d[:3, 3] += offset
                    found.setdefault(name, []).append((texture, faces[bone == k], d, mdl.V[faces[bone == k]]))


# Every part where the model's standing clip has it: the file's own pose may differ, as the magazine does here
bind = mdl_anim.bind()
idle = mdl_anim.pose(gun.get("idle", "idle"), 0)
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
    straight = mdl_anim.yawed(bind[frame], gun.get("yaw", 0))
    stands = {part: mdl_anim.pose(*where) for part, where in gun.get("rest", {}).items()}
    at = [stands.get(part_of(n), idle) for n in names_of]
    collect([straight @ np.linalg.inv(q[frame]) @ q[i] @ np.linalg.inv(bind[i]) for i, q in enumerate(at)], None, 0)

# name -> true for steel
names = gun.get("textures") or {n: True for n in sorted({piece[0] for pieces in found.values() for piece in pieces})}
across = int(np.ceil(np.sqrt(len(names))))
tiles = {n: (i % across, i // across) for i, n in enumerate(names)}
missing = {piece[0] for pieces in found.values() for piece in pieces} - set(names)
assert not missing, "textures not in the json: %s" % sorted(missing)
side = TILE * across
color, metal = Image.new("RGB", (side, side)), Image.new("L", (side, side))
for n, (a, b) in tiles.items():
    picture = vtf(pictures[n]).resize((TILE, TILE), Image.LANCZOS) # a wide picture keeps its corners' spots this way
    color.paste(picture, (a * TILE, b * TILE))
    where = (a * TILE, b * TILE, (a + 1) * TILE, (b + 1) * TILE)
    if gun.get("wood_by_color"): # warm brown is wood, the rest of the picture steel
        r, g, blue = np.moveaxis(np.asarray(picture, np.int16), 2, 0)
        woody = (r - blue > 24) & (r >= g) & (g >= blue - 4) & (r > 40)
        metal.paste(Image.fromarray(np.where(woody, 0, 255).astype(np.uint8)), where)
    else:
        metal.paste(255 if names[n] else 0, where)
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
    fold = gun.get("fold", {})
    if fold.get("part") == part:
        kit = {}
        exec(open("tools/port_gun/build_gun.py", encoding="utf-8").read().replace("\nmain()\n", "\n"), kit)
        faces = index.reshape(-1, 3)
        for piece in kit["groups"]([place, normal, spot, faces], place):
            own = np.unique(faces[piece])
            if place[own, 1].max() > fold["above"] and fold["near"][0] < place[own, 2].mean() < fold["near"][1]:
                s, c = np.sin(np.radians(fold["angle"])), np.cos(np.radians(fold["angle"]))
                about = np.array([0, *fold["hinge"]])
                round_x = np.array([[1, 0, 0], [0, c, -s], [0, s, c]])
                place[own] = (place[own] - about) @ round_x.T + about
                normal[own] = normal[own] @ round_x.T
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
