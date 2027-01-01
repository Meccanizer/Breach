"""Models the two armour vests and paints their picture.

  python game/builders/vests.py
then let Godot import: <godot> --headless --editor --path game --import

Writes to game/art/items:
  vest_light.obj, vest_heavy.obj  lying flat, for the dropped thing and the inventory picture
  vest_worn.json                  fitted to each soldier (light0 = light vest on team 0), with a bone for every corner
  vest_color.png, vest_orm.png    the picture all of them share

The worn ones are shaped around the clothes of the two soldiers, read out of their .glb (which is not changed), and every
corner moves with the same bones as the cloth under it, so the vest bends with the body instead of cutting into it.
Space here is the model's own: y up, the soldier looks towards -z. "depth" is the distance in front of or behind the middle.
"""
import json
import math
import struct
from pathlib import Path

import numpy as np
from PIL import Image

GAME = Path(__file__).resolve().parent.parent
OUT = GAME / "art" / "items"
TEAMS = ["attacker", "defender"]
PPM = 150.0  # texture pixels per meter
ATLAS = 512

LIGHT = {"cloth": (86, 93, 61), "web": (68, 73, 47), "edge": (38, 42, 26), "stitch": (112, 119, 82),
         "dark": (30, 30, 25), "mag": (42, 39, 35)}
HEAVY = {"cloth": (47, 51, 61), "web": (33, 36, 45), "edge": (15, 16, 20), "stitch": (74, 81, 96),
         "dark": (11, 12, 15), "mag": (34, 34, 37)}
# the unit's name across an attacker's back, as on the carrier his clothes have
LETTERS = {"O": ["01110", "10001", "10001", "10001", "10001", "10001", "01110"],
           "C": ["01110", "10001", "10000", "10000", "10000", "10001", "01110"],
           "T": ["11111", "00100", "00100", "00100", "00100", "00100", "00100"]}


# --- the soldiers ---

def read_glb(path):
    data = path.read_bytes()
    size = struct.unpack("<I", data[12:16])[0]
    doc = json.loads(data[20:20 + size])
    blob = data[20 + size + 8:]

    def array(index):
        acc = doc["accessors"][index]
        view = doc["bufferViews"][acc["bufferView"]]
        kind = {5121: np.uint8, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}[acc["componentType"]]
        wide = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[acc["type"]]
        start = view.get("byteOffset", 0) + acc.get("byteOffset", 0)
        step = view.get("byteStride", 0) or wide * np.dtype(kind).itemsize
        raw = b"".join(blob[start + i * step:start + i * step + wide * np.dtype(kind).itemsize] for i in range(acc["count"]))
        found = np.frombuffer(raw, kind).reshape(acc["count"], wide)
        return found / np.iinfo(kind).max if acc.get("normalized") else found

    pieces = {}
    for node in doc["nodes"]:
        if not node.get("name", "").startswith("Piece_"):
            continue
        names = [doc["nodes"][j]["name"] for j in doc["skins"][node["skin"]]["joints"]]
        corners, weights = [], []
        for prim in doc["meshes"][node["mesh"]]["primitives"]:
            at = array(prim["attributes"]["POSITION"]).astype(float)
            joints = array(prim["attributes"]["JOINTS_0"]).astype(int)
            share = array(prim["attributes"]["WEIGHTS_0"]).astype(float)
            for i in array(prim["indices"]).reshape(-1):
                corners.append(at[i])
                weights.append({names[j]: w for j, w in zip(joints[i], share[i]) if w > 0.001})
        pieces[node["name"][6:]] = (np.array(corners).reshape(-1, 3, 3), weights)
    return pieces


class Skin:
    """Triangles with bones: can be hit by a ray and asked which bones move a spot on them."""

    def __init__(self, pieces, names, without=()):
        tris = np.concatenate([pieces[n][0] for n in names])
        weights = sum((pieces[n][1] for n in names), [])
        keep = [k for k in range(len(tris)) if sum(w.get(n, 0.0) for w in weights[k * 3:k * 3 + 3] for n in without) < 1.5]
        self.tris = tris[keep]
        self.weights = [w for k in keep for w in weights[k * 3:k * 3 + 3]]

    def ray(self, origin, way, far=10.0):
        """Distance to the outermost surface along the way, 0 if none."""
        a = self.tris[:, 0]
        e1 = self.tris[:, 1] - a
        e2 = self.tris[:, 2] - a
        pv = np.cross(way, e2)
        det = (e1 * pv).sum(1)
        inv = np.divide(1.0, det, out=np.zeros_like(det), where=np.abs(det) > 1e-12)
        tv = origin - a
        u = (tv * pv).sum(1) * inv
        qv = np.cross(tv, e1)
        v = (qv @ way) * inv
        t = (e2 * qv).sum(1) * inv
        hit = (np.abs(det) > 1e-12) & (u >= -1e-6) & (v >= -1e-6) & (u + v <= 1 + 1e-6) & (t > 0) & (t < far)
        return float(t[hit].max()) if hit.any() else 0.0

    def bones_at(self, p):
        a, b, c = self.tris[:, 0], self.tris[:, 1], self.tris[:, 2]
        n = np.cross(b - a, c - a)
        long = np.maximum((n * n).sum(1), 1e-20)
        # inside the triangle: the foot of the perpendicular; else the nearest spot on one of the sides
        gamma = (np.cross(b - a, p - a) * n).sum(1) / long
        beta = (np.cross(p - a, c - a) * n).sum(1) / long
        bary = np.stack([1 - beta - gamma, beta, gamma], 1)
        spot = a + (b - a) * beta[:, None] + (c - a) * gamma[:, None]
        best = np.where((bary >= 0).all(1), ((p - spot) ** 2).sum(1), np.inf)
        for i, j in ((0, 1), (1, 2), (2, 0)):
            s, e = self.tris[:, i], self.tris[:, j]
            along = np.clip(((p - s) * (e - s)).sum(1) / np.maximum(((e - s) ** 2).sum(1), 1e-20), 0, 1)
            far = ((p - s - (e - s) * along[:, None]) ** 2).sum(1)
            nearer = far < best
            best = np.where(nearer, far, best)
            mix = np.zeros((len(a), 3))
            mix[:, i] = 1 - along
            mix[:, j] = along
            bary[nearer] = mix[nearer]
        k = int(best.argmin())
        found = {}
        for corner in range(3):
            for name, w in self.weights[k * 3 + corner].items():
                found[name] = found.get(name, 0.0) + w * max(bary[k, corner], 0.0)
        return found


class Soldier:
    def __init__(self, who):
        pieces = read_glb(GAME / "art" / "characters" / (who + ".glb"))
        self.trunk = Skin(pieces, ["Torso", "Pelvis"])
        self.shoulders = Skin(pieces, ["Torso"], without=("Neck", "Head"))
        self.arms = {s: Skin(pieces, [s + "UpperArm", "Torso"]) for s in ("Left", "Right")}
        self.xs = np.arange(-0.18, 0.181, 0.01)
        self.ys = np.arange(0.90, 1.501, 0.01)
        self.depths = {}
        for side, z in (("front", -1.0), ("back", 1.0)):
            self.depths[side] = np.array([[self.trunk.ray(np.array([x, y, 0.0]), np.array([0, 0, z]), 0.4) for x in self.xs] for y in self.ys])

    def depth(self, side, x, y):
        i = int(np.clip(round((y - self.ys[0]) / 0.01), 0, len(self.ys) - 1))
        j = int(np.clip(round((x - self.xs[0]) / 0.01), 0, len(self.xs) - 1))
        return float(self.depths[side][i, j])


# --- the picture ---

class Picture:
    def __init__(self):
        self.image = np.zeros((ATLAS, ATLAS, 3), np.uint8)
        self.x = self.y = self.row = 0
        self.made = {}
        self.dice = np.random.default_rng(7)

    def rect(self, style, colors, wide, high):
        """A painted patch of this many meters: where it lies, in pixels."""
        w = max(int(round(wide * PPM)), 3)
        h = max(int(round(high * PPM)), 3)
        key = (style, colors["cloth"], w, h)
        if key not in self.made:
            if self.x + w + 2 > ATLAS:
                self.x, self.y, self.row = 0, self.y + self.row, 0
            if self.y + h + 2 > ATLAS:
                raise RuntimeError("the picture is full")
            patch = self.paint(style, colors, w, h)
            self.image[self.y:self.y + h + 2, self.x:self.x + w + 2] = np.pad(patch, ((1, 1), (1, 1), (0, 0)), "edge")
            self.made[key] = (self.x + 1, self.y + 1, w, h)
            self.x += w + 2
            self.row = max(self.row, h + 2)
        return self.made[key]

    def paint(self, style, c, w, h):
        base = {"web": "web", "strap": "web", "rim": "edge", "side": "web", "mag": "mag", "buckle": "dark", "pad": "web"}.get(style, "cloth")
        p = np.zeros((h, w, 3), float) + c[base]
        # woven cloth: a little unevenness, in blocks of two pixels as it is lit
        grain = self.dice.uniform(0.9, 1.08, ((h + 1) // 2, (w + 1) // 2))
        p *= np.repeat(np.repeat(grain, 2, 0), 2, 1)[:h, :w, None]

        def box(x0, y0, x1, y1, color):
            p[max(y0, 0):max(y1, 0), max(x0, 0):max(x1, 0)] = c[color]

        def frame(inset, color, dash=0):
            for y in (inset, h - 1 - inset):
                for x in range(inset, w - inset):
                    if not dash or (x // dash) % 2 == 0:
                        p[y, x] = c[color]
            for x in (inset, w - 1 - inset):
                for y in range(inset, h - inset):
                    if not dash or (y // dash) % 2 == 0:
                        p[y, x] = c[color]

        def rows(first, last):
            """Webbing sewn on in rows, for hanging pouches on."""
            y = first
            while y + 3 <= last:
                box(2, y, w - 2, y + 3, "web")
                box(2, y, w - 2, y + 1, "stitch")
                box(2, y + 3, w - 2, y + 4, "edge")
                for x in range(6, w - 3, 6):
                    box(x, y, x + 1, y + 3, "edge")
                y += 7

        if style == "plate":
            rows(5, h - 3)
            frame(0, "edge")
            frame(1, "stitch", 2)
        elif style == "panel":
            frame(0, "edge")
            frame(2, "stitch", 2)
        elif style == "web":
            rows(1, h - 1)
            box(0, 0, w, 1, "edge")
            box(0, h - 1, w, h, "edge")
        elif style == "strap":  # runs along y
            box(0, 0, 1, h, "edge")
            box(w - 1, 0, w, h, "edge")
            for y in range(0, h, 3):
                box(2, y, 3, y + 2, "stitch")
                box(w - 3, y, w - 2, y + 2, "stitch")
        elif style == "pad":
            frame(0, "edge")
            frame(1, "stitch", 2)
            for y in range(4, h - 2, 5):
                box(2, y, w - 2, y + 2, "edge")
        elif style == "pouch":
            frame(0, "edge")
            box(1, 1, w - 1, 2, "stitch")
            box(2, h // 3, w - 2, h // 3 + 1, "edge")
            box(2, h // 3 + 1, w - 2, h // 3 + 2, "stitch")
        elif style == "label":
            frame(0, "edge")
            left, top = (w - 23) // 2, (h - 7) // 2
            for i, letter in enumerate("OCOT"):
                for y, line in enumerate(LETTERS[letter]):
                    for x, dot in enumerate(line):
                        if dot == "1" and 0 <= left + i * 6 + x < w and 0 <= top + y < h:
                            p[top + y, left + i * 6 + x] = (196, 196, 180)
        elif style == "flap":
            frame(0, "edge")
            box(1, 1, w - 1, 2, "stitch")
            box(1, h - 2, w - 1, h - 1, "web")
            box(w // 2 - 1, 2, w // 2 + 2, h, "dark")  # the strap that holds it shut
            box(w // 2, h - 3, w // 2 + 1, h - 2, "stitch")
        elif style == "side":
            frame(0, "edge")
        elif style == "rim":
            box(0, 0, w, 1, "web")
        elif style == "mag":
            box(0, 0, w, 1, "dark")
            for x in range(1, w, 3):
                box(x, 0, x + 1, h, "dark")
        return np.clip(p, 0, 255).astype(np.uint8)


# --- putting it together ---

def unit(v):
    return v / max(np.linalg.norm(v), 1e-12)


class Vest:
    def __init__(self, soldier, picture, colors, team=1):
        self.team = team
        self.soldier = soldier
        self.picture = picture
        self.colors = colors
        self.corners = []  # (worn place, flat place, uv, bones, normal)

    def bones(self, p, skin=None, keep_arm=False):
        found = (skin or self.soldier.trunk).bones_at(p)
        if not keep_arm:  # a stiff carrier follows the arms only half as far as the jacket does
            for name in [n for n in found if "UpperArm" in n]:
                half = found[name] / 2
                found[name] = half
                found["Chest"] = found.get("Chest", 0.0) + half
        best = sorted(found.items(), key=lambda kv: -kv[1])[:4]
        total = sum(w for _, w in best)
        return [(n, w / total) for n, w in best]

    def quad(self, points, flats, spots, bones, patch, out):
        """Four corners going around, their places in the patch from 0 to 1, and roughly which way is out."""
        x, y, w, h = patch
        for ids in ((0, 1, 2), (0, 2, 3)):
            a, b, c = (points[i] for i in ids)
            normal = np.cross(b - a, c - a)
            if np.linalg.norm(normal) < 1e-9:
                continue
            if normal @ out < 0:
                ids = (ids[0], ids[2], ids[1])
                normal = -normal
            for i in ids:
                uv = ((x + spots[i][0] * w) / ATLAS, (y + spots[i][1] * h) / ATLAS)
                self.corners.append((points[i], flats[i], uv, bones[i], unit(normal)))

    def sheet(self, grid, flat, bones, style, out, turned=False):
        """A surface through rows of points, with one patch of the picture stretched over all of it."""
        rows, cols = len(grid), len(grid[0])
        wide = max(sum(np.linalg.norm(r[j + 1] - r[j]) for j in range(cols - 1)) for r in grid)
        high = max(sum(np.linalg.norm(grid[i + 1][j] - grid[i][j]) for i in range(rows - 1)) for j in range(cols))
        patch = self.picture.rect(style, self.colors, high, wide) if turned else self.picture.rect(style, self.colors, wide, high)
        for i in range(rows - 1):
            for j in range(cols - 1):
                at = ((i, j), (i, j + 1), (i + 1, j + 1), (i + 1, j))
                spots = [(a / (rows - 1), b / (cols - 1)) if turned else (b / (cols - 1), a / (rows - 1)) for a, b in at]
                self.quad([grid[a][b] for a, b in at], [flat[a][b] for a, b in at], spots, [bones[a][b] for a, b in at], patch, out(i, j))

    def wall(self, edge, edge_flat, bones, under, under_flat, out, style="rim"):
        """The side of something thick: from an edge down to the line under it."""
        for i in range(len(edge) - 1):
            wide = np.linalg.norm(edge[i + 1] - edge[i])
            high = max(np.linalg.norm(edge[i] - under[i]), 0.008)
            patch = self.picture.rect(style, self.colors, wide, high)
            self.quad([edge[i], edge[i + 1], under[i + 1], under[i]], [edge_flat[i], edge_flat[i + 1], under_flat[i + 1], under_flat[i]],
                      [(0, 0), (1, 0), (1, 1), (0, 1)], [bones[i], bones[i + 1], bones[i + 1], bones[i]], patch, out(i))


class Plate:
    """The front or the back of a carrier: a stiff, slightly round board that clears everything under it."""

    def __init__(self, vest, side, outline, gap, curve=0.9):
        self.vest = vest
        self.side = side
        self.z = -1.0 if side == "front" else 1.0
        self.outline = outline  # (height, half width), bottom first
        self.curve = curve
        soldier = vest.soldier
        ys = []
        for (y0, _), (y1, _) in zip(outline, outline[1:]):
            steps = max(int(math.ceil((y1 - y0) / 0.045)), 1)
            ys += [y0 + (y1 - y0) * k / steps for k in range(steps)]
        self.ys = np.array(ys + [outline[-1][0]])
        deep = []
        for i, y in enumerate(self.ys):
            # halfway to the next row and a bit: the board between two rows is straight
            low = y - (y - self.ys[max(i - 1, 0)]) * 0.7
            high = y + (self.ys[min(i + 1, len(self.ys) - 1)] - y) * 0.7
            most = 0.08
            for sy in soldier.ys[(soldier.ys >= low - 0.005) & (soldier.ys <= high + 0.005)]:
                for x in soldier.xs[np.abs(soldier.xs) <= self.half(sy) + 0.005]:
                    most = max(most, soldier.depth(side, x, sy) + curve * x * x)
            deep.append(most + gap)
        deep = np.array(deep)
        for _ in range(2):  # no sharp dents
            deep[1:-1] = np.maximum(deep[1:-1], (deep[:-2] + deep[2:]) / 2)
        self.deep = deep

    def half(self, y):
        return float(np.interp(y, [o[0] for o in self.outline], [o[1] for o in self.outline]))

    def depth(self, x, y):
        return float(np.interp(y, self.ys, self.deep)) - self.curve * x * x

    def point(self, x, y, lift):
        return np.array([x, y, self.z * (self.depth(x, y) + lift)])

    def flat(self, x, y, lift):
        """The same spot on the vest laid on the floor: front and back pressed together."""
        return np.array([x, y, self.z * (FLAT_HALF + lift)])

    def out(self):
        return np.array([0.0, 0.0, self.z])

    def build(self, style="panel"):
        vest = self.vest
        us = [-1.0, -0.72, -0.3, 0.3, 0.72, 1.0]
        at = [[(u * self.half(y), y) for u in us] for y in self.ys]
        grid = [[self.point(x, y, 0.0) for x, y in row] for row in at]
        flat = [[self.flat(x, y, 0.0) for x, y in row] for row in at]
        bones = [[vest.bones(p) for p in row] for row in grid]
        vest.sheet(grid, flat, bones, style, lambda i, j: self.out())
        # its sides reach down to the clothes, so one never looks in behind it
        rows, cols = len(at), len(us)
        for ids, out in (([(i, 0) for i in range(rows)], np.array([-1.0, 0, 0])), ([(i, cols - 1) for i in range(rows)], np.array([1.0, 0, 0])),
                         ([(0, j) for j in range(cols)], np.array([0, -1.0, 0])), ([(rows - 1, j) for j in range(cols)], np.array([0, 1.0, 0]))):
            edge = [grid[i][j] for i, j in ids]
            under, under_flat = [], []
            for i, j in ids:
                x, y = at[i][j]
                body = vest.soldier.depth(self.side, x, y) - 0.005
                sink = self.depth(x, y) - float(np.clip(body, self.depth(x, y) - 0.045, self.depth(x, y) - 0.018))
                under.append(self.point(x, y, -sink))
                under_flat.append(self.flat(x, y, -0.018))
            vest.wall(edge, [flat[i][j] for i, j in ids], [bones[i][j] for i, j in ids], under, under_flat, lambda k: out)

    def block(self, x, y0, y1, half, thick, lift=0.0, taper=0.007, front="pouch", side="side", top="side", cuts=1):
        """A pouch or a raised field on the plate: a box that lies on its curve, narrower towards the front."""
        vest = self.vest
        ys = np.linspace(y0, y1, cuts + 1)
        front_ys = np.linspace(y0 + taper, y1 - taper, cuts + 1)
        xs = [x - half, x, x + half]
        front_xs = [x - half + taper, x, x + half - taper]

        def line(pairs, high):
            return ([self.point(px, py, lift + high) for px, py in pairs], [self.flat(px, py, lift + high) for px, py in pairs],
                    [vest.bones(self.point(px, py, lift)) for px, py in pairs])

        face = [line([(px, py) for px in front_xs], thick) for py in front_ys[::-1]]  # top first: the picture stands upright
        vest.sheet([f[0] for f in face], [f[1] for f in face], [f[2] for f in face], front, lambda i, j: self.out())
        rims = (([(xs[0], py) for py in ys], [(front_xs[0], py) for py in front_ys], np.array([-1.0, 0, 0]), side),
                ([(xs[2], py) for py in ys], [(front_xs[2], py) for py in front_ys], np.array([1.0, 0, 0]), side),
                ([(px, y0) for px in xs], [(px, front_ys[0]) for px in front_xs], np.array([0, -1.0, 0]), side),
                ([(px, y1) for px in xs], [(px, front_ys[-1]) for px in front_xs], np.array([0, 1.0, 0]), top))
        for base_at, edge_at, out, style in rims:
            edge, edge_flat, bones = line(edge_at, thick)
            under, under_flat, _ = line(base_at, -0.003)
            vest.wall(edge, edge_flat, bones, under, under_flat, lambda k: out + self.out() * 0.3, style)


def straps(vest, front, back, x_at, half, thick, sides=(-1.0, 1.0), gap=0.002):
    """Over the shoulders from the front plate to the back one."""
    soldier = vest.soldier
    middle = 1.36
    for side in sides:
        x = side * x_at
        xs = [x - half, x, x + half]
        ends = []
        for plate, angle_of in ((front, lambda a: a), (back, lambda a: math.pi - a)):
            y = plate.ys[-1] - 0.02
            deep = plate.depth(x, y)
            ends.append((angle_of(math.atan2(y - middle, deep)), math.hypot(deep - 0.004, y - middle)))
        angles = np.linspace(ends[0][0], ends[1][0], 15)
        reach = []
        for k, angle in enumerate(angles):
            most = 0.0
            for a in (angle - 0.04, angle, angle + 0.04):
                way = np.array([0.0, math.sin(a), -math.cos(a)])
                for sx in (x - half, x - half / 2, x, x + half / 2, x + half):
                    most = max(most, soldier.shoulders.ray(np.array([sx, middle, 0.0]), way, 0.25))
            reach.append(max(most, 0.11) + gap + thick)
        reach = np.array(reach)
        reach[1:-1] = np.maximum(reach[1:-1], (reach[:-2] + reach[2:]) / 2)
        reach[0], reach[-1] = ends[0][1], ends[1][1]

        def at(k, px, sink):
            a = angles[k]
            r = reach[k] - sink
            worn = np.array([px, middle + r * math.sin(a), -r * math.cos(a)])
            low = np.array([px, middle + r * math.sin(a), np.clip(-r * math.cos(a) * FLAT_HALF / 0.15, -FLAT_HALF, FLAT_HALF) - (sink - thick) * math.cos(a)])
            return worn, low

        top = [[at(k, px, 0.0) for px in xs] for k in range(len(angles))]
        grid = [[p[0] for p in row] for row in top]
        flat = [[p[1] for p in row] for row in top]
        bones = [[vest.bones(p) for p in row] for row in grid]

        def outwards(k, *_):
            a = (angles[k] + angles[min(k + 1, len(angles) - 1)]) / 2
            return np.array([0.0, math.sin(a), -math.cos(a)])

        vest.sheet(grid, flat, bones, "strap", outwards, turned=True)
        for j, out in ((0, -1.0), (2, 1.0)):
            under = [at(k, xs[j], thick) for k in range(len(angles))]
            vest.wall([row[j] for row in grid], [row[j] for row in flat], [row[j] for row in bones], [u[0] for u in under],
                      [u[1] for u in under], lambda k: np.array([out, 0.0, 0.0]))


def band(vest, front, back, y0, y1, gap, thick):
    """The cummerbund: around the sides from under the front plate to under the back one. It lies close, the arms hang there."""
    soldier = vest.soldier
    angles = np.radians([28, 48, 68, 90, 112, 132, 152])
    heights = np.linspace(y0, y1, 4 if y1 - y0 > 0.1 else 3)
    step = heights[1] - heights[0]
    for side in (-1.0, 1.0):
        def ray(y, a):
            return soldier.trunk.ray(np.array([0.0, y, 0.0]), np.array([side * math.sin(a), 0.0, -math.cos(a)]), 0.3)

        reach = np.array([[max(ray(y + dy, a + da) for dy in (-step * 0.6, 0.0, step * 0.6) for da in (-0.17, -0.08, 0.0, 0.08, 0.17)) + gap
                           for a in angles] for y in heights])

        def at(i, k, sink):
            a = angles[k]
            r = reach[i][k] - sink
            worn = np.array([side * r * math.sin(a), heights[i], -r * math.cos(a)])
            low = np.array([worn[0], heights[i], -math.cos(a) * FLAT_HALF * 0.8 - (sink) * 0.2])
            return worn, low

        outer = [[at(i, k, 0.0) for k in range(len(angles))] for i in range(len(heights))]
        grid = [[p[0] for p in row] for row in outer]
        flat = [[p[1] for p in row] for row in outer]
        bones = [[vest.bones(p) for p in row] for row in grid]

        def outwards(i, k):
            a = (angles[k] + angles[k + 1]) / 2
            return np.array([side * math.sin(a), 0.0, -math.cos(a)])

        vest.sheet(grid, flat, bones, "web", outwards)
        for i, up in ((0, -1.0), (len(heights) - 1, 1.0)):
            under = [at(i, k, thick) for k in range(len(angles))]
            vest.wall(grid[i], flat[i], bones[i], [u[0] for u in under], [u[1] for u in under], lambda k: np.array([0.0, up, 0.0]))


def collar(vest, flat_only=False):
    """A standing collar around the back and sides of the neck, open in front."""
    soldier = vest.soldier
    angles = np.radians(np.linspace(46, 314, 13))  # from the front around the back
    center = 0.012

    def ring(k, radius, y):
        a = angles[k]
        worn = np.array([math.sin(a) * radius, y, center - math.cos(a) * radius * 0.95])
        low = np.array([math.sin(a) * radius * 1.15, 1.43 + (y - 1.47) * 0.5 + 0.02, FLAT_HALF * (0.2 - 0.8 * math.cos(a))])
        return worn, low

    feet = []
    for k, a in enumerate(angles):
        x, z = math.sin(a) * 0.105, center - math.cos(a) * 0.1
        top = soldier.trunk.ray(np.array([x, 1.35, z]), np.array([0.0, 1.0, 0.0]), 0.21) + 1.35
        feet.append(float(np.clip(top + 0.004, 1.47, 1.545)))
    back = np.maximum(0.0, -np.cos(angles))  # higher behind
    heights = [max(feet[k] + 0.055, 1.578 + 0.02 * back[k]) for k in range(len(angles))]
    rows = [[ring(k, 0.118, feet[k] - 0.012) for k in range(len(angles))],
            [ring(k, 0.099, feet[k] + 0.026) for k in range(len(angles))],
            [ring(k, 0.089, heights[k]) for k in range(len(angles))]]
    inner = [ring(k, 0.074, heights[k] - 0.004) for k in range(len(angles))]
    neck = [("Chest", 0.8), ("Neck", 0.2)]
    grid = [[p[0] for p in row] for row in rows]
    flat = [[p[1] for p in row] for row in rows]
    bones = [[neck] * len(angles) for _ in rows]

    def outwards(i, k):
        a = (angles[k] + angles[k + 1]) / 2
        return np.array([math.sin(a), 0.4, -math.cos(a)])

    vest.sheet(grid, flat, bones, "pad", outwards)
    vest.wall(grid[2], flat[2], bones[2], [p[0] for p in inner], [p[1] for p in inner], lambda k: np.array([0.0, 1.0, 0.0]), "rim")
    for k, turn in ((0, 1.0), (len(angles) - 1, -1.0)):  # the two ends in front
        edge = [rows[i][k] for i in range(3)]
        under = [ring(k, 0.074, edge[i][0][1]) for i in range(3)]
        vest.wall([p[0] for p in edge], [p[1] for p in edge], [neck] * 3, [p[0] for p in under], [p[1] for p in under], lambda i: np.array([0.0, 0.0, -1.0]))


def shoulder_pads(vest):
    """Caps over the shoulders and the top of the upper arms, ending above the armband."""
    for name, side in (("Left", -1.0), ("Right", 1.0)):
        skin = vest.soldier.arms[name]
        start = np.array([side * 0.18, 1.43, 0.012])
        along = unit(np.array([side * 0.215, -0.198, 0.01]))
        up = unit(np.array([0.0, 1.0, 0.0]) - along * along[1])
        front = unit(np.cross(along, up)) * (-side)
        if front[2] > 0:
            front = -front
        turns = np.radians([-100, -68, -34, 0, 34, 68, 100])
        steps = [-0.072, -0.025, 0.03, 0.085]
        reach = np.zeros((len(steps), len(turns)))
        for i, t in enumerate(steps):
            for k, a in enumerate(turns):
                most = 0.05
                for dt in (-0.018, 0.0, 0.018):
                    for da in (-0.25, 0.0, 0.25):
                        way = up * math.cos(a + da) + front * math.sin(a + da)
                        most = max(most, min(skin.ray(start + along * (t + dt), way, 0.1), 0.095))
                reach[i, k] = most + (0.009 if i < 3 else 0.014)  # the lower edge stands off a little
        reach[0] = np.minimum(reach[0], reach[1])  # it runs in under the strap

        def at(i, k, sink):
            way = up * math.cos(turns[k]) + front * math.sin(turns[k])
            worn = start + along * steps[i] + way * (reach[i, k] - sink)
            return worn, worn

        outer = [[at(i, k, 0.0) for k in range(len(turns))] for i in range(len(steps))]
        grid = [[p[0] for p in row] for row in outer]
        bones = [[vest.bones(p, skin, keep_arm=True) for p in row] for row in grid]

        def outwards(i, k):
            a = (turns[k] + turns[k + 1]) / 2
            return up * math.cos(a) + front * math.sin(a)

        nothing = [[None] * len(turns) for _ in steps]  # lying on the floor they are tucked away
        vest.sheet(grid, nothing, bones, "pad", outwards)
        last = len(steps) - 1
        for edge_i, out in ((last, along), (0, -along)):
            under = [at(edge_i, k, 0.014)[0] for k in range(len(turns))]
            vest.wall(grid[edge_i], nothing[edge_i], bones[edge_i], under, nothing[edge_i], lambda k: out)
        for k, out in ((0, -front), (len(turns) - 1, front)):
            under = [at(i, k, 0.014)[0] for i in range(len(steps))]
            edge = [grid[i][k] for i in range(len(steps))]
            vest.wall(edge, [None] * len(steps), [bones[i][k] for i in range(len(steps))], under, [None] * len(steps), lambda i: out)


def flap(vest, outline, gap, thick):
    """The guard below the heavy vest."""
    soldier = vest.soldier
    ys = [o[0] for o in outline]
    us = [-1.0, -0.5, 0.0, 0.5, 1.0]
    deep = []
    for i, (y, half) in enumerate(outline):
        near = [soldier.depth("front", x, sy) for sy in soldier.ys[(soldier.ys >= ys[max(i - 1, 0)] - 0.005) & (soldier.ys <= ys[min(i + 1, len(ys) - 1)] + 0.005)]
                for x in soldier.xs[np.abs(soldier.xs) <= half]]
        deep.append(max(near) + gap)

    def at(i, j, sink):
        y, half = outline[i]
        x = us[j] * half
        d = deep[i] - 1.2 * x * x - sink
        return np.array([x, y, -d]), np.array([x, y, -(FLAT_HALF - 0.004 - sink)])

    outer = [[at(i, j, 0.0) for j in range(len(us))] for i in range(len(ys))]
    grid = [[p[0] for p in row] for row in outer]
    flat = [[p[1] for p in row] for row in outer]
    bones = [[vest.bones(p) for p in row] for row in grid]
    vest.sheet(grid, flat, bones, "plate", lambda i, j: np.array([0.0, 0.0, -1.0]))
    rows, cols = len(ys), len(us)
    for ids, out in (([(i, 0) for i in range(rows)], [-1.0, 0, 0]), ([(i, cols - 1) for i in range(rows)], [1.0, 0, 0]),
                     ([(0, j) for j in range(cols)], [0, -1.0, 0]), ([(rows - 1, j) for j in range(cols)], [0, 1.0, 0])):
        under = [at(i, j, thick) for i, j in ids]
        vest.wall([grid[i][j] for i, j in ids], [flat[i][j] for i, j in ids], [bones[i][j] for i, j in ids],
                  [u[0] for u in under], [u[1] for u in under], lambda k: np.array(out, float))


FLAT_HALF = 0.018  # half the room between front and back when the vest lies flat


def light_vest(vest):
    """A slim green plate carrier: open magazine pouches, narrow straps and band, the shoulders and the neck left free."""
    front = Plate(vest, "front", [(1.125, 0.105), (1.15, 0.132), (1.29, 0.132), (1.34, 0.118), (1.405, 0.095)], gap=0.008)
    back = Plate(vest, "back", [(1.14, 0.105), (1.165, 0.128), (1.31, 0.128), (1.37, 0.115), (1.415, 0.092)], gap=0.004, curve=0.6)
    front.build()
    back.build()
    straps(vest, front, back, 0.083, 0.023, 0.009)
    band(vest, front, back, 1.15, 1.22, 0.007, 0.012)
    # three magazines, their tops showing
    for x in (-0.076, 0.0, 0.076):
        front.block(x, 1.205, 1.268, 0.019, 0.022, lift=0.004, taper=0.003, front="mag", side="mag", top="mag")
        front.block(x, 1.132, 1.232, 0.033, 0.036, cuts=2)
        front.block(x, 1.2, 1.216, 0.024, 0.004, lift=0.036, taper=0.001, front="side")
    front.block(0.0, 1.292, 1.366, 0.078, 0.016, front="flap", top="side")  # a flat pocket on the chest
    for x in (-0.083, 0.083):  # buckles on the straps
        front.block(x, 1.378, 1.408, 0.02, 0.012, lift=0.002, taper=0.002, front="buckle", side="buckle", top="buckle")
    named = vest.team == 0
    back.block(0.0, 1.17 if named else 1.19, 1.283 if named else 1.35, 0.098, 0.014, taper=0.01, front="plate", cuts=2 if named else 3)
    if named:
        back.block(0.0, 1.296, 1.366, 0.087, 0.008, taper=0.002, front="label", cuts=1)


def heavy_vest(vest):
    """Dark and bulky: tall plates down to the belt, wide band, closed pouches, collar, shoulder and groin guards."""
    front = Plate(vest, "front", [(1.085, 0.118), (1.115, 0.15), (1.29, 0.152), (1.35, 0.132), (1.43, 0.112)], gap=0.015)
    back = Plate(vest, "back", [(1.085, 0.125), (1.115, 0.158), (1.31, 0.16), (1.38, 0.14), (1.455, 0.108)], gap=0.015)
    front.build()
    back.build()
    straps(vest, front, back, 0.094, 0.036, 0.018, gap=0.004)
    band(vest, front, back, 1.09, 1.27, 0.011, 0.018)
    collar(vest)
    shoulder_pads(vest)
    flap(vest, [(0.925, 0.05), (0.965, 0.078), (1.03, 0.09), (1.105, 0.095)], 0.016, 0.022)
    for x in (-0.09, 0.0, 0.09):
        front.block(x, 1.105, 1.225, 0.04, 0.046, cuts=2)
        front.block(x, 1.188, 1.238, 0.043, 0.008, lift=0.044, taper=0.003, front="flap", top="side")
    front.block(0.0, 1.262, 1.368, 0.108, 0.018, taper=0.012, front="plate", cuts=2)  # the upper plate pocket
    front.block(-0.062, 1.272, 1.352, 0.027, 0.03, lift=0.016, front="pouch")  # a radio
    front.block(-0.074, 1.352, 1.412, 0.005, 0.012, lift=0.018, taper=0.001, front="buckle", side="buckle", top="buckle")  # its aerial
    front.block(0.048, 1.3, 1.342, 0.042, 0.007, lift=0.017, taper=0.003, front="flap", top="side")
    named = vest.team == 0
    back.block(0.0, 1.12, 1.283 if named else 1.35, 0.118, 0.022, taper=0.016, front="plate", cuts=3 if named else 4)
    if named:
        back.block(0.0, 1.298, 1.372, 0.09, 0.012, taper=0.002, front="label", cuts=1)
    back.block(0.0, 1.395, 1.43, 0.052, 0.018, taper=0.006, front="strap", side="buckle", top="buckle")  # a handle to drag him by


# --- writing ---

def worn(vest):
    names = []
    out = {"bones": names, "position": [], "normal": [], "uv": [], "bone": [], "weight": []}
    corners = vest.corners
    for t in range(0, len(corners), 3):
        tri = [corners[t], corners[t + 2], corners[t + 1]]  # Godot's front faces go clockwise
        for point, _, at, bones, normal in tri:
            out["position"] += [round(float(v), 4) for v in point]
            out["normal"] += [round(float(v), 3) for v in normal]
            out["uv"] += [round(float(v), 4) for v in at]
            filled = list(bones) + [(bones[0][0], 0.0)] * (4 - len(bones))
            for name, weight in filled:
                if name not in names:
                    names.append(name)
                out["bone"].append(names.index(name))
                out["weight"].append(round(float(weight), 3))
    return out


def lying(name, vest, most_wide, most_long):
    """The vest on its back on the floor, collar towards -z, wider than it is long as Loot wants things."""
    shown = [c for c in vest.corners if c[1] is not None]
    points = np.array([[-c[1][0], -c[1][2], -c[1][1]] for c in shown])
    # what sticks out above and below the plates is folded in, or the whole vest would have to be tiny
    height = -points[:, 2]
    height = np.where(height < 1.12, 1.12 - (1.12 - height) * 0.35, height)
    points[:, 2] = -np.where(height > 1.41, 1.41 + (height - 1.41) * 0.35, height)
    low, high = points.min(0), points.max(0)
    points -= [(low[0] + high[0]) / 2, low[1], (low[2] + high[2]) / 2]
    wider = min(1.0, most_wide / (high[0] - low[0]))
    points[:, 0] *= wider
    points[:, 2] *= min(wider, most_long / (high[2] - low[2]))
    lines = ["# made by builders/vests.py", "o " + name]
    lines += ["v %.5f %.5f %.5f" % tuple(p) for p in points]
    lines += ["vt %.5f %.5f" % (c[2][0], 1.0 - c[2][1]) for c in shown]
    for t in range(0, len(points), 3):
        n = unit(np.cross(points[t + 1] - points[t], points[t + 2] - points[t]))
        lines.append("vn %.4f %.4f %.4f" % tuple(n))
    lines += ["f " + " ".join("%d/%d/%d" % (t * 3 + k + 1, t * 3 + k + 1, t + 1) for k in range(3)) for t in range(len(points) // 3)]
    (OUT / (name + ".obj")).write_text("\n".join(lines) + "\n", newline="\n")
    size = points.max(0) - points.min(0)
    print(name, "lying", size.round(3), "triangles", len(points) // 3)


def main():
    picture = Picture()
    soldiers = [Soldier(who) for who in TEAMS]
    fitted = {}
    for kind, make, colors, wide, long in (("light", light_vest, LIGHT, 0.33, 0.28), ("heavy", heavy_vest, HEAVY, 0.355, 0.30)):
        for team, soldier in enumerate(soldiers):
            vest = Vest(soldier, picture, colors, team)
            make(vest)
            fitted["%s%d" % (kind, team)] = worn(vest)
            print(kind, TEAMS[team], "triangles", len(vest.corners) // 3)
            if team == 1:  # the slimmer one, for lying on the floor
                lying("vest_" + kind, vest, wide, long)
    (OUT / "vest_worn.json").write_text(json.dumps(fitted, separators=(",", ":")), newline="\n")
    used = picture.y + picture.row
    print("picture rows used", used, "of", ATLAS)
    Image.fromarray(picture.image).save(OUT / "vest_color.png")
    Image.new("RGB", (4, 4), (255, 217, 0)).save(OUT / "vest_orm.png")  # open to light, dull, not metal
    material = OUT / "vest.tres"
    if not material.exists():
        material.write_text("""[gd_resource type="ShaderMaterial" format=3]

[ext_resource type="Shader" path="res://shaders/weapon.gdshader" id="1"]
[ext_resource type="Texture2D" path="res://art/items/vest_color.png" id="2"]
[ext_resource type="Texture2D" path="res://art/items/vest_orm.png" id="3"]

[resource]
shader = ExtResource("1")
shader_parameter/picture = ExtResource("2")
shader_parameter/surface = ExtResource("3")
shader_parameter/bump_strength = 0.0
shader_parameter/shine = 0.2
""", newline="\n")


if __name__ == "__main__":
    main()
