"""Works out what every spot of a gun is made of, and where its edges and corners are, from its model and its color picture.
  python tools/gun_kinds.py <empty directory for the pictures> [gun...]
  godot --headless --path game --script ../tools/gun_kinds.gd -- <that directory>
The second step saves them as game/art/<gun>/<gun>_kinds.res, which needs no import. gun.gdshader reads it. Run both again
whenever a gun's model or color picture changes. Needs numpy and Pillow.
Red: share of plastic, green: share of wood, both: brass, neither: steel. Blue: 128 flat, more on an edge, less in a corner.
Alpha: 0 where it is as the color picture has it. All can be blended, so the shader reads them smoothly at every distance.
"""
import json
import os
import struct
import sys

import numpy as np
from PIL import Image

ART = os.path.join(os.path.dirname(__file__), "..", "game", "art")
STEEL, PLASTIC, WOOD, BRASS = 60, 120, 180, 240
OWN = 1024 # below this row lie patches of older guns: the torch, a cartridge
WIDE = 0.0011 # meters an edge is worn on either side
BROWN = 1.25 # times more red than blue
ALL = (-9, 9)

# Areas seen from the side, in meters in the gun's own space: what, part (or None for all but the bolt), z from/to, y from/to.
# Brown in a magazine is always the rounds. Later ones win. "shapes" are closed lines of z and y, "cells" areas of the picture. "brown" is what brown spots of the color picture are.
GUNS = {
    "ak47": {"brown": WOOD, "areas": [(WOOD, "Rifle", (0.085, 9), ALL), (PLASTIC, "Rifle", (0.015, 0.1), (-9, -0.045))]},
    "rpk": {"brown": WOOD, "areas": [(WOOD, "Rifle", (-0.298, -0.144), (-0.05, 0.025)), (WOOD, "Rifle", (0.085, 9), ALL), (PLASTIC, "Rifle", (0.027, 0.091), (-9, -0.045))]},
    "bizon": {"brown": PLASTIC, "areas": [(PLASTIC, "Magazine", ALL, ALL), (PLASTIC, "Rifle", (-0.27, -0.127), (-9, 0.03)), (PLASTIC, "Rifle", (0.012, 0.085), (-9, -0.049))]},
    "m4a1": {"brown": PLASTIC, "areas": [(PLASTIC, "Rifle", (-0.305, -0.125), (-0.05, 0.035)), (PLASTIC, "Rifle", (0.02, 0.12), (-9, -0.05)), (PLASTIC, "Rifle", (0.142, 9), ALL)]},
    "g36c": {"brown": PLASTIC, "areas": [(PLASTIC, None, (-0.345, 9), ALL)]},
    "glock20": {"brown": PLASTIC, "areas": [(PLASTIC, None, ALL, (-9, -0.031))]},
    "m1911": {"brown": STEEL, "areas": [], "shapes": [(WOOD, "Rifle", [(0.0197, -0.0469), (0.0247, -0.0398), (0.0435, -0.0405), (0.0559, -0.0735), (0.0744, -0.1143), (0.0488, -0.1196), (0.0318, -0.0824)])]},
    "deagle": {"brown": PLASTIC, "areas": [], "shapes": [(PLASTIC, "Rifle", [(0.025, -0.0484), (0.0513, -0.04), (0.0619, -0.04), (0.0682, -0.0641), (0.0733, -0.0747), (0.0865, -0.1172), (0.0377, -0.118)])]},
    "m870": {"brown": STEEL, "areas": [(WOOD, "Bolt", (-0.418, -0.19), ALL), (PLASTIC, "Magazine", ALL, ALL)], "shapes": [(WOOD, "Rifle", [(0.0324, 0.2), (0.0324, -0.002), (0.0321, -0.006), (0.0315, -0.0082), (0.0241, -0.0347), (0.0217, -0.0419), (0.0212, -0.044), (0.03, -0.0456), (0.0302, -0.2), (9, -0.2), (9, 0.2)])]},
    "m79": {"brown": WOOD, "areas": [(WOOD, "Rifle", (-0.008, 0.405), ALL), (STEEL, "Rifle", (-0.02, 0.05), (-9, -0.034)), (STEEL, "Rifle", (-0.02, 0.07), (0.037, 9)), (WOOD, "Rifle", (-0.37, -0.186), (-0.035, -0.002)), (PLASTIC, "Rifle", (0.405, 9), ALL)]},
    "svd": {"brown": WOOD, "areas": [(WOOD, "Rifle", (-0.485, -0.205), (-0.03, 0.05)), (WOOD, "Rifle", (0.06, 9), ALL), (STEEL, "Rifle", (0.05, 0.098), (0.008, 9)), (PLASTIC, "Rifle", (0.145, 0.25), (-0.016, 9))]},
    "m24": {"brown": PLASTIC, "cells": [(PLASTIC, "Rifle", 0, 512, 512, 1024)], "areas": []},
    "mp5": {"brown": PLASTIC, "areas": [(PLASTIC, "Rifle", (-0.283, -0.112), (-0.01, 0.057)), (PLASTIC, "Rifle", (-0.04, 0.115), (-9, 0.011)), (PLASTIC, "Rifle", (0.092, 0.138), ALL), (PLASTIC, "Rifle", (0.3, 9), ALL)]},
    "uzi": {"brown": PLASTIC, "areas": [(PLASTIC, "Rifle", (-0.155, -0.027), (-0.043, 0.006)), (PLASTIC, "Rifle", (0.026, 0.09), (-9, -0.036)), (PLASTIC, "Rifle", (0.335, 9), ALL)]},
    "m249": {"brown": BRASS, "areas": [(PLASTIC, "Rifle", (0.165, 0.465), (-9, 0.05)), (PLASTIC, "Rifle", (0.036, 0.14), (-9, -0.054)), (PLASTIC, "Rifle", (-0.352, -0.145), (-0.053, 0.037)), (PLASTIC, "Magazine", ALL, (-9, -0.035))]},
}


def turn(q):
    x, y, z, w = q
    return np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)], [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
                     [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])


def parts(path):
    """Name, places, picture spots and triangles of every part but the arms."""
    data = open(path, "rb").read()
    long = struct.unpack("<I", data[12:16])[0]
    file, rest = json.loads(data[20:20 + long]), data[28 + long:]

    def read(i):
        a = file["accessors"][i]
        view = file["bufferViews"][a["bufferView"]]
        wide = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[a["type"]]
        sort = {5126: "f4", 5125: "u4", 5123: "u2", 5121: "u1"}[a["componentType"]]
        return np.frombuffer(rest, sort, a["count"] * wide, view.get("byteOffset", 0) + a.get("byteOffset", 0)).reshape(-1, wide)

    found = []

    def walk(i, above):
        node = file["nodes"][i]
        here = np.eye(4)
        here[:3, :3] = turn(node.get("rotation", [0, 0, 0, 1])) * np.array(node.get("scale", [1, 1, 1]))
        here[:3, 3] = node.get("translation", [0, 0, 0])
        here = above @ here
        if "mesh" in node and node["name"] != "Arms":
            for one in file["meshes"][node["mesh"]]["primitives"]:
                at = read(one["attributes"]["POSITION"]) @ here[:3, :3].T + here[:3, 3]
                found.append((node["name"], at, read(one["attributes"]["TEXCOORD_0"]).astype(float), read(one["indices"]).reshape(-1, 3).astype(int)))
        for child in node.get("children", []):
            walk(child, here)

    for i in file["scenes"][0]["nodes"]:
        walk(i, np.eye(4))
    return found


def edges(at, faces):
    """For each side of each triangle: 1 on a sharp edge, -1 in a sharp corner, 0 on a smooth surface."""
    _, same = np.unique(np.round(at, 5), axis=0, return_inverse=True)
    same = same.reshape(-1)
    normal = np.cross(at[faces[:, 1]] - at[faces[:, 0]], at[faces[:, 2]] - at[faces[:, 0]])
    normal /= np.maximum(np.linalg.norm(normal, axis=1, keepdims=True), 1e-12)
    sides = {}
    for f, face in enumerate(faces):
        for k in range(3):
            a, b = same[face[k]], same[face[(k + 1) % 3]]
            if a != b:
                sides.setdefault((min(a, b), max(a, b)), []).append((f, k))
    sharp = np.zeros((len(faces), 3))
    for shared in sides.values():
        if len(shared) != 2:
            continue
        (f, k), (g, m) = shared
        angle = np.degrees(np.arccos(np.clip(normal[f] @ normal[g], -1, 1)))
        if angle > 170: # a sheet with two sides
            continue
        much = np.clip((angle - 22) / 30, 0, 1)
        other = at[faces[g][(m + 2) % 3]] - at[faces[f][k]]
        sharp[f, k] = sharp[g, m] = much if other @ normal[f] < 0 else -much
    return sharp


def within(x, y, line):
    """Which spots lie inside a closed line."""
    odd = np.zeros(x.shape, bool)
    for (x0, y0), (x1, y1) in zip(line, line[1:] + line[:1]):
        if y0 != y1:
            odd ^= ((y0 > y) != (y1 > y)) & (x < (x1 - x0) * (y - y0) / (y1 - y0) + x0)
    return odd


def work_out(gun):
    """The picture, as rows x columns x red, green."""
    rules = GUNS[gun]
    color = np.asarray(Image.open(os.path.join(ART, gun, gun + "_color.png")).convert("RGB")).astype(float)
    high, wide = color.shape[:2]
    brown = color[..., 0] > color[..., 2] * BROWN
    kind = np.zeros((high, wide), np.uint8)
    worn = np.zeros((high, wide))
    deep = np.zeros((high, wide))
    for name, at, spot, faces in parts(os.path.join(ART, gun, gun + ".glb")):
        sharp = edges(at, faces)
        rounds = name.startswith(("Magazine", "Cartridge", "Round", "Belt")) # or holds them
        for face, side in zip(faces, sharp):
            p, t = at[face], spot[face] * [wide, high]
            low = np.maximum(np.floor(t.min(0) - 1), 0).astype(int)
            top = np.minimum(np.ceil(t.max(0) + 1), [wide, high]).astype(int)
            area = (t[1, 0] - t[0, 0]) * (t[2, 1] - t[0, 1]) - (t[2, 0] - t[0, 0]) * (t[1, 1] - t[0, 1])
            if (top <= low).any() or abs(area) < 1e-6 or low[1] >= OWN:
                continue
            x, y = np.meshgrid(np.arange(low[0], top[0]) + 0.5, np.arange(low[1], top[1]) + 0.5)
            b = ((x - t[0, 0]) * (t[2, 1] - t[0, 1]) - (t[2, 0] - t[0, 0]) * (y - t[0, 1])) / area
            c = ((t[1, 0] - t[0, 0]) * (y - t[0, 1]) - (x - t[0, 0]) * (t[1, 1] - t[0, 1])) / area
            shares = np.stack([1 - b - c, b, c])
            # a little over the triangle's sides, so that no seam shows
            over = 0.75 * np.array([np.linalg.norm(t[2] - t[1]), np.linalg.norm(t[0] - t[2]), np.linalg.norm(t[1] - t[0])]) / abs(area)
            inside = (shares >= -over[:, None, None]).all(0)
            if not inside.any():
                continue
            place = np.tensordot(shares, p, (0, 0))
            cut = (slice(low[1], top[1]), slice(low[0], top[0]))
            what = np.where(brown[cut], BRASS if rounds else rules["brown"], STEEL)
            if name != "Bolt" or any(a[1] == "Bolt" for a in rules["areas"]):
                for sort, part, z, h in rules["areas"]:
                    if part == name or part is None and name != "Bolt":
                        what[(place[..., 2] > z[0]) & (place[..., 2] < z[1]) & (place[..., 1] > h[0]) & (place[..., 1] < h[1])] = sort
            for sort, part, line in rules.get("shapes", []):
                if part == name or part is None and name != "Bolt":
                    what[within(place[..., 2], place[..., 1], line)] = sort
            for sort, part, x0, y0, x1, y1 in rules.get("cells", []):
                if part == name:
                    what[(x > x0) & (x < x1) & (y > y0) & (y < y1)] = sort
            if rounds and gun not in ("m870", "m249"): # shells and an ammunition box of plastic, with brown print
                what[brown[cut]] = BRASS
            kind[cut][inside] = what[inside]
            for k in range(3):
                if side[k] == 0:
                    continue
                a, along = p[k], p[(k + 1) % 3] - p[k]
                away = np.linalg.norm(np.cross(place - a, along), axis=2) / max(np.linalg.norm(along), 1e-9)
                texel = np.sqrt(np.linalg.norm(np.cross(p[1] - p[0], p[2] - p[0])) / abs(area))
                reach = max(WIDE, texel * 1.3)
                near = inside & (away < reach)
                much = abs(side[k]) * (1 - away[near] / reach)
                if side[k] > 0:
                    worn[cut][near] = np.maximum(worn[cut][near], much)
                else:
                    deep[cut][near] = np.maximum(deep[cut][near], much)
    kind[OWN:] = 0
    flat = np.clip(128 + 127 * (worn - deep), 0, 255)
    out = np.stack([np.isin(kind, (PLASTIC, BRASS)) * 255.0, np.isin(kind, (WOOD, BRASS)) * 255.0, flat, (kind > 0) * 255.0], 2)
    for _ in range(8): # past the sides of each piece, so that smaller copies do not mix in what is around it
        empty = out[..., 3] == 0
        empty[OWN - 1:] = False
        for step, axis in ((1, 0), (-1, 0), (1, 1), (-1, 1)):
            near = np.roll(out, step, axis)
            take = empty & (near[..., 3] > 0)
            out[take] = near[take]
            empty &= ~take
    return out.astype(np.uint8)


if __name__ == "__main__":
    for gun in sys.argv[2:] or GUNS:
        Image.fromarray(work_out(gun)).save(os.path.join(sys.argv[1], gun + "_kinds.png"), optimize=True)
        print(gun)
