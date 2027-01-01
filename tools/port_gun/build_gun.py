"""Step 2, plain Python with numpy and Pillow: makes the gun's file and its three pictures.
  python tools/port_gun/build_gun.py <gun.json> <folder that step 1 wrote>     from the project root
Takes the old gun's .glb and exchanges only the meshes of its parts. Arms, skeleton, clips and names stay byte for byte the same,
so everything in the game that looks for them keeps working. Small things worth keeping, like the torch, move into a strip
below the new picture.
"""
import json
import struct
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

SIDE = 1024 # pixels of the gun's own picture, like every gun here
STRIP = 256 # and of the strip below it
# From shade to worn edge, taken from the guns already in the game
RAMPS = {
    "steel": [(26, 25, 25), (40, 40, 41), (48, 48, 49), (57, 58, 60), (65, 66, 68), (84, 85, 86), (130, 131, 128)],
    "wood": [(34, 23, 17), (53, 34, 23), (64, 42, 28), (76, 50, 33), (88, 59, 40), (102, 72, 50)],
    "plastic": [(29, 20, 18), (44, 26, 22), (54, 30, 25), (64, 35, 28), (76, 44, 34), (92, 58, 44)],
}
MIDDLE = {"steel": 3, "wood": 3, "plastic": 3} # the color most of it has
KINDS = {5121: np.uint8, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
WIDE = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}


class Glb:
    def __init__(self, path):
        b = open(path, "rb").read()
        n = struct.unpack("<I", b[12:16])[0]
        self.j = json.loads(b[20:20 + n])
        self.data = bytearray(b[20 + n + 8:])

    def read(self, i):
        a = self.j["accessors"][i]
        v = self.j["bufferViews"][a["bufferView"]]
        kind, wide = np.dtype(KINDS[a["componentType"]]), WIDE[a["type"]]
        assert v.get("byteStride", kind.itemsize * wide) == kind.itemsize * wide
        at = v.get("byteOffset", 0) + a.get("byteOffset", 0)
        return np.frombuffer(bytes(self.data[at:at + a["count"] * wide * kind.itemsize]), kind).reshape(a["count"], wide)

    def add(self, values, kind, target):
        while len(self.data) % 4:
            self.data.append(0)
        self.j["bufferViews"].append({"buffer": 0, "byteOffset": len(self.data), "byteLength": values.nbytes, "target": target})
        self.data += values.tobytes()
        a = {"bufferView": len(self.j["bufferViews"]) - 1, "componentType": 5125 if values.dtype == np.uint32 else 5126, "count": len(values), "type": kind}
        if kind == "VEC3":
            a["min"], a["max"] = values.min(0).tolist(), values.max(0).tolist()
        self.j["accessors"].append(a)
        return len(self.j["accessors"]) - 1

    def node(self, name):
        return next(n for n in self.j["nodes"] if n.get("name") == name)

    def mesh(self, name):
        """Place, normal and picture spot of every corner, and the triangles, in the gun's space."""
        n = self.node(name)
        p = self.j["meshes"][n["mesh"]]["primitives"]
        assert len(p) == 1 and "rotation" not in n and "scale" not in n, name
        at = p[0]["attributes"]
        move = np.array(n.get("translation", [0, 0, 0]), np.float32)
        return [self.read(at["POSITION"]) + move, self.read(at["NORMAL"]), self.read(at["TEXCOORD_0"]).copy(), self.read(p[0]["indices"]).reshape(-1, 3).astype(np.uint32)]

    def put(self, name, mesh):
        n = self.node(name)
        move = np.array(n.get("translation", [0, 0, 0]), np.float32)
        p = self.j["meshes"][n["mesh"]]["primitives"][0]
        p["attributes"] = {"POSITION": self.add((mesh[0] - move).astype(np.float32), "VEC3", 34962), "NORMAL": self.add(mesh[1].astype(np.float32), "VEC3", 34962),
                           "TEXCOORD_0": self.add(mesh[2].astype(np.float32), "VEC2", 34962)}
        p["indices"] = self.add(mesh[3].reshape(-1, 1).astype(np.uint32), "SCALAR", 34963)

    def write(self, path):
        """Without the data nobody uses any more."""
        used = sorted({v for p in (p for m in self.j["meshes"] for p in m["primitives"]) for v in [*p["attributes"].values(), p["indices"]]}
                      | {s[k] for a in self.j.get("animations", []) for s in a["samplers"] for k in ("input", "output")}
                      | {s["inverseBindMatrices"] for s in self.j.get("skins", []) if "inverseBindMatrices" in s})
        new, data, views, accessors = {}, bytearray(), [], []
        for i in used:
            a = dict(self.j["accessors"][i])
            v = self.j["bufferViews"][a["bufferView"]]
            at, size = v.get("byteOffset", 0) + a.pop("byteOffset", 0), a["count"] * WIDE.get(a["type"], 16) * np.dtype(KINDS[a["componentType"]]).itemsize
            while len(data) % 4:
                data.append(0)
            views.append({**{k: v[k] for k in ("target",) if k in v}, "buffer": 0, "byteOffset": len(data), "byteLength": size})
            data += self.data[at:at + size]
            a["bufferView"] = len(views) - 1
            accessors.append(a)
            new[i] = len(accessors) - 1
        for m in self.j["meshes"]:
            for p in m["primitives"]:
                p["attributes"] = {k: new[v] for k, v in p["attributes"].items()}
                p["indices"] = new[p["indices"]]
        for a in self.j.get("animations", []):
            for s in a["samplers"]:
                s["input"], s["output"] = new[s["input"]], new[s["output"]]
        for s in self.j.get("skins", []):
            if "inverseBindMatrices" in s:
                s["inverseBindMatrices"] = new[s["inverseBindMatrices"]]
        while len(data) % 4:
            data.append(0)
        self.j.update(bufferViews=views, accessors=accessors, buffers=[{"byteLength": len(data)}])
        text = json.dumps(self.j, separators=(",", ":"), ensure_ascii=False).encode()
        text += b" " * (-len(text) % 4)
        with open(path, "wb") as f:
            f.write(struct.pack("<4sII", b"glTF", 2, 28 + len(text) + len(data)) + struct.pack("<I4s", len(text), b"JSON") + text + struct.pack("<I4s", len(data), b"BIN\0") + data)


def groups(mesh, same):
    """Triangles that hang together, where corners with the same value in `same` are one."""
    _, corner = np.unique(np.round(same, 5), axis=0, return_inverse=True)
    corner = corner.reshape(-1)
    of = np.arange(corner.max() + 1)
    def top(a):
        while of[a] != a:
            of[a] = of[of[a]]
            a = of[a]
        return a
    for a, b, c in corner[mesh[3]]:
        of[top(b)] = top(a)
        of[top(c)] = top(a)
    roots = np.array([top(a) for a in corner[mesh[3][:, 0]]])
    return [np.flatnonzero(roots == r) for r in np.unique(roots)]


def only(mesh, faces):
    corners, index = np.unique(mesh[3][faces], return_inverse=True)
    return [mesh[0][corners], mesh[1][corners], mesh[2][corners], index.reshape(-1, 3).astype(np.uint32)]


def joined(meshes):
    at, faces = 0, []
    for m in meshes:
        faces.append(m[3] + at)
        at += len(m[0])
    return [np.concatenate([m[k] for m in meshes]) for k in range(3)] + [np.concatenate(faces)]


def box(low, high, spot):
    p, n, f = [], [], []
    for axis in range(3):
        for side in (0, 1):
            a, b = (axis + 1) % 3, (axis + 2) % 3
            for u, v in ((0, 0), (1, 0), (1, 1), (0, 1)) if side else ((0, 0), (0, 1), (1, 1), (1, 0)):
                c = [0.0] * 3
                c[axis], c[a], c[b] = (low, high)[side][axis], (low, high)[u][a], (low, high)[v][b]
                p.append(c)
                n.append([(1.0 if side else -1.0) * (k == axis) for k in range(3)])
            k = len(p) - 4
            f += [[k, k + 1, k + 2], [k, k + 2, k + 3]]
    return [np.array(p, np.float32), np.array(n, np.float32), np.tile(np.array(spot, np.float32), (len(p), 1)), np.array(f, np.uint32)]


def covered(mesh, grow=0):
    """Where the picture of a mesh is, as a mask."""
    m = Image.new("L", (SIDE, SIDE))
    d = ImageDraw.Draw(m)
    for t in mesh[2][mesh[3]] * SIDE:
        d.polygon([tuple(c) for c in t], fill=255, outline=255)
    if grow:
        m = m.filter(ImageFilter.MaxFilter(grow * 2 + 1))
    return np.array(m) > 0


def retro(folder, maps, plastic, inside):
    """4K photo-like maps to the game's look: few flat colors with hard edges, worn edges painted on."""
    small = lambda key, mode: np.asarray(Image.open("%s/%s" % (folder, maps[key])).convert(mode).resize((SIDE, SIDE), Image.BOX), np.float32)
    color, open_, rough, metal = small("color", "RGB"), small("open", "L") / 255, small("roughness", "L") / 255, small("metal", "L") / 255
    way = small("normal", "RGB") / 127.5 - 1
    way /= np.linalg.norm(way, axis=2, keepdims=True) + 1e-6
    kind = np.where(metal > 0.5, "steel", "wood").astype("U16")
    kind[plastic & (metal <= 0.5)] = "plastic"
    light = color @ np.array([0.3, 0.59, 0.11], np.float32)
    flat = np.asarray(Image.fromarray(light.clip(0, 255).astype(np.uint8)).filter(ImageFilter.MedianFilter(5)), np.float32)
    # bulges outward: an edge that wears. The green of the map points up, rows go down
    bulge = np.gradient(way[..., 0], axis=1) - np.gradient(way[..., 1], axis=0)
    bulge = np.where(inside, bulge, 0)
    bulge = sum(np.roll(bulge, (a, b), (0, 1)) for a in (-1, 0, 1) for b in (-1, 0, 1)) / 9 # lines, not specks
    out, surface = np.zeros((SIDE, SIDE, 3), np.uint8), np.zeros((SIDE, SIDE, 3), np.uint8)
    for name, ramp in RAMPS.items():
        here = kind == name
        if not (here & inside).any():
            continue
        v = flat if name == "steel" else light * 0.6 + flat * 0.4
        middle, spread = np.median(v[here & inside]), max(4.0, np.percentile(v[here & inside], 90) - np.percentile(v[here & inside], 10))
        step = MIDDLE[name] + np.clip((v - middle) / spread * (1.2 if name == "steel" else 2.4), -1.4, 1.4)
        step -= np.clip((0.82 - open_) * 3.2, 0, 2.4)
        step = np.round(step)
        step = np.where(bulge > 0.07, step + 1, step)
        step = np.where(bulge > 0.15, step + 2, step)
        step = np.where(bulge < -0.10, step - 1, step)
        step = np.clip(step, 0, len(ramp) - 1).astype(int)
        out[here] = np.array(ramp, np.uint8)[step[here]]
        worn = step >= len(ramp) - 2
        r = {"steel": 0.53, "wood": 0.72, "plastic": 0.62}[name] + np.round((rough - np.median(rough[here & inside])) * 4) / 4 * 0.3
        surface[..., 1][here] = (np.clip(np.where(worn, r - 0.1, r), 0.3, 0.9) * 255)[here]
        surface[..., 2][here] = 102 if name == "steel" else 0
    surface[..., 0] = np.round(np.clip(open_ * 1.1, 0.25, 1) * 7) / 7 * 255
    return out, ((way * 0.5 + 0.5) * 255).round().astype(np.uint8), surface


def main():
    gun, folder = json.load(open(sys.argv[1], encoding="utf-8")), sys.argv[2]
    old, new = Glb(gun["old"]), Glb(folder + "/parts.glb")
    parts = {n["name"]: new.mesh(n["name"]) for n in new.j["nodes"] if "mesh" in n}
    high = SIDE + STRIP
    pictures = [np.zeros((high, SIDE, 3), np.uint8) for _ in range(3)]
    everything = joined(list(parts.values()))
    plastic = covered(parts["Magazine"], 10) if gun.get("plastic_magazine", True) else np.zeros((SIDE, SIDE), bool)
    for whole, picture in zip(pictures, retro(folder, gun["maps"], plastic, covered(everything, 1))):
        whole[:SIDE] = picture
    for m in parts.values():
        m[2][:, 1] *= SIDE / high

    # What stays of the old gun: each patch of its picture is copied into the strip
    before = [np.asarray(Image.open("%s_%s.png" % (gun["old_pictures"], k)).convert("RGB")) for k in ("color", "normal", "orm")]
    kept = {name: old.mesh(name) for name in gun["keep"]}
    body = old.mesh("Rifle")
    pieces = []
    if "keep_pieces" in gun:
        low, top = np.array(gun["keep_pieces"]["box"], np.float32)
        pieces = [f for f in groups(body, body[0]) if (body[0][body[3][f]] >= low).all() and (body[0][body[3][f]] <= top).all()]
    if pieces:
        kept["Rifle"] = only(body, np.concatenate(pieces))
    patches = []
    for m in kept.values():
        for f in groups(m, m[2]):
            corners = np.unique(m[3][f])
            px = m[2][corners] * SIDE
            a, b = np.floor(px.min(0)).astype(int) - 1, np.ceil(px.max(0)).astype(int) + 1
            patches.append((m, corners, np.maximum(a, 0), np.minimum(b, SIDE)))
    patches.sort(key=lambda p: -(p[3] - p[2])[1])
    pictures[0][SIDE:SIDE + 12, :12], pictures[1][SIDE:SIDE + 12, :12], pictures[2][SIDE:SIDE + 12, :12] = RAMPS["steel"][2], (128, 128, 255), (255, 136, 102) # plain steel
    x, y, row, done = 14, SIDE, 12, {}
    for m, corners, a, b in patches:
        w, h = b - a
        if (*a, *b) not in done:
            if x + w > SIDE:
                x, y, row = 0, y + row, 0
            assert y + h <= high, "the strip is full: make STRIP larger"
            for whole, picture in zip(pictures, before):
                whole[y:y + h, x:x + w] = picture[a[1]:b[1], a[0]:b[0]]
            done[(*a, *b)] = (x, y)
            x, row = x + w, max(row, h)
        m[2][corners] = (m[2][corners] * SIDE - a + done[(*a, *b)]) / (SIDE, high)
    if "Rifle" in kept:
        parts["Rifle"] = joined([parts["Rifle"], kept.pop("Rifle")] + [box(*b, (6 / SIDE, (SIDE + 6) / high)) for b in gun.get("boxes", [])])
    for name, m in {**parts, **kept}.items():
        if name not in [n.get("name") for n in old.j["nodes"]]: # a part the old gun has none of, such as a belt: beside the magazine
            beside = next(i for i, n in enumerate(old.j["nodes"]) if n.get("name") == "Magazine")
            old.j["meshes"].append({"name": name, "primitives": [{}]})
            old.j["nodes"].append({"name": name, "mesh": len(old.j["meshes"]) - 1})
            next(n for n in old.j["nodes"] if beside in n.get("children", []))["children"].append(len(old.j["nodes"]) - 1)
        old.put(name, m)
        print(name, len(m[3]), "triangles")
    # a part this gun doesn't have keeps its node, which clips and code look for, but not the old gun's shape
    for n in old.j["nodes"]:
        if "mesh" in n and n["name"] != "Arms" and n["name"] not in parts and n["name"] not in gun["keep"]:
            del n["mesh"]
    for name, where in gun.get("nodes", {}).items():
        old.node(name)["translation"] = where
    # clips may hold these still at their old place
    for a in old.j["animations"]:
        a["channels"] = [c for c in a["channels"] if old.j["nodes"][c["target"]["node"]]["name"] not in gun.get("nodes", {})]
    old.write(gun["out"] + ".glb")
    for picture, name in zip(pictures, ("color", "normal", "orm")):
        Image.fromarray(picture).save("%s_%s.png" % (gun["out"], name), optimize=True)
    print("colors", len(np.unique(pictures[0][:SIDE].reshape(-1, 3), axis=0)))


main()
