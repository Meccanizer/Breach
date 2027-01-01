"""Finds faces of a model that lie in one plane on top of each other, which flicker in the game, and lifts the smaller ones a little.
  python tools/unstack_faces.py [--write] <model.obj>...
  python tools/unstack_faces.py [--write] --parts <model.obj>...     its parts instead, against each other and, where they move, against the model
Faces back to back are left alone: the shader keeps the one that looks away behind the other, see pixel_lit.gdshaderinc.
Only positions change, by a millimeter or two. Faces, their order and their texture stay, so that the lightmap can still fit: compare
UV2 before and after with tests/uv2_checks.gd, as the light is baked for the old ones.
"""
import glob
import json
import os
import sys

LIFT = 0.0015  # meters
NEAR = 0.00095  # closer than this counts as one plane, as in tests/overlap_checks.gd
SAME = 0.0001  # and closer than this nobody meant one to lie on the other
LEAST = 0.00002  # square meters of overlap worth the trouble


def sub(a, b): return (a[0] - b[0], a[1] - b[1], a[2] - b[2])
def dot(a, b): return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
def cross(a, b): return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


def read(path):
    with open(path, encoding="utf-8", newline="") as file:
        lines = file.read().split("\n")
    points, faces = [], []
    for number, line in enumerate(lines):
        words = line.split()
        if words[:1] == ["v"]:
            points.append((number, [float(w) for w in words[1:4]], words[4:]))
        elif words[:1] == ["f"]:
            faces.append([int(w.split("/")[0]) - 1 for w in words[1:]])
    return lines, points, faces


def parts_of(points, faces):
    """Which piece each face belongs to: what hangs together by edges between just two faces. Boxes put against each other may share
    corners and edges, but there more than two meet."""
    edges = {}
    spot = lambda i: tuple(round(c, 5) for c in points[i][1])
    for number, face in enumerate(faces):
        for i in range(len(face)):
            edges.setdefault(tuple(sorted((spot(face[i]), spot(face[(i + 1) % len(face)])))), []).append(number)
    up = list(range(len(faces)))

    def top(i):
        while up[i] != i:
            up[i] = up[up[i]]
            i = up[i]
        return i
    for users in edges.values():
        if len(users) == 2:
            up[top(users[1])] = top(users[0])
    return [top(i) for i in range(len(faces))]


def overlap(a, b, normal):
    """Shared area of two convex polygons in one plane."""
    drop = max(range(3), key=lambda k: abs(normal[k]))
    keep = [k for k in range(3) if k != drop]
    flat = lambda poly: [(p[keep[0]], p[keep[1]]) for p in poly]
    area = lambda p: sum(p[i][0] * p[(i + 1) % len(p)][1] - p[(i + 1) % len(p)][0] * p[i][1] for i in range(len(p))) / 2
    one, two = flat(a), flat(b)
    if area(two) < 0:
        two.reverse()
    for i in range(len(two)):
        p, q = two[i], two[(i + 1) % len(two)]
        side = lambda s: (q[0] - p[0]) * (s[1] - p[1]) - (q[1] - p[1]) * (s[0] - p[0])
        cut = []
        for j in range(len(one)):
            s, t = one[j], one[(j + 1) % len(one)]
            ds, dt = side(s), side(t)
            if ds >= 0:
                cut.append(s)
            if ds * dt < 0:
                f = ds / (ds - dt)
                cut.append((s[0] + (t[0] - s[0]) * f, s[1] + (t[1] - s[1]) * f))
        one = cut
        if len(one) < 3:
            return 0.0
    return abs(area(one)) / abs(normal[drop])


def patches_of(points, faces, piece):
    """Faces of a piece that hang together in one plane: {number of its first face: [normal, distance, polygons, area, faces]}, and which
    one each face belongs to."""
    flats, edges = {}, {}
    for number, face in enumerate(faces):
        poly = [points[i][1] for i in face]
        normal = (0, 0, 0)
        for i in range(1, len(poly) - 1):
            normal = tuple(n + c for n, c in zip(normal, cross(sub(poly[i], poly[0]), sub(poly[i + 1], poly[0]))))
        size = dot(normal, normal) ** 0.5
        if size > 1e-9:
            normal = tuple(n / size for n in normal)
            flats[number] = (normal, dot(normal, poly[0]), poly, size / 2)
            for i in range(len(face)):
                ends = [tuple(round(c, 5) for c in points[k][1]) for k in (face[i], face[(i + 1) % len(face)])]
                edges.setdefault((piece[number], *sorted(ends)), []).append((number, ends[0] < ends[1]))
    up = {number: number for number in flats}

    def top(i):
        while up[i] != i:
            i = up[i]
        return i
    for users in edges.values():
        for other, way in users[1:]: # two that go along it the same way lie on each other instead
            if way != users[0][1] and dot(flats[users[0][0]][0], flats[other][0]) > 0.99999:
                up[top(other)] = top(users[0][0])
    patches = {}
    for number, (normal, far, poly, size) in flats.items():
        one = patches.setdefault(top(number), [normal, far, [], 0.0, []])
        one[2].append((normal, far, poly))
        one[3] += size
        one[4].append(number)
    return patches


def find(patches, meets):
    """Pairs of patches that share some area in one plane and look the same way: {(one, two): area}. meets(one, two): do they count?"""
    flats = sorted(((far, normal, poly, key) for key, patch in patches.items() for normal, far, poly in patch[2]), key=lambda f: f[0])
    found = {}
    for i, (far, normal, poly, key) in enumerate(flats):
        for other in flats[i + 1:]:
            if other[0] - far > 0.0025:
                break
            if other[3] == key or dot(normal, other[1]) < 0.9998 or not meets(key, other[3]):
                continue
            shared = overlap(poly, other[2], normal)
            if shared > 0.000004 and abs(dot(normal, other[2][0]) - far) < NEAR:
                pair = tuple(sorted((key, other[3])))
                found[pair] = found.get(pair, 0.0) + shared
    return {pair: area for pair, area in found.items() if area > LEAST}


class Model:
    def __init__(self, path, fixed=False, moves=False):
        self.path, self.fixed, self.moves = path, fixed, moves
        self.lines, self.points, self.faces = read(path)
        self.pieces = parts_of(self.points, self.faces)
        self.changed = False

    def lift(self, patch, way, stays):
        """Moves these faces, and whatever else of their piece has the same corners. Other pieces and the faces in stays keep theirs."""
        piece = self.pieces[patch[4][0]]
        spots = {tuple(self.points[i][1]) for number in patch[4] for i in self.faces[number]}
        users = {}
        for number, face in enumerate(self.faces):
            for i in face:
                users.setdefault(i, set()).add(-1 if number in stays else self.pieces[number])
        fresh = {}
        for number, face in enumerate(self.faces):
            if self.pieces[number] != piece or number in stays:
                continue
            for k, i in enumerate(face):
                if tuple(self.points[i][1]) in spots and i not in fresh:
                    spot = [c + w for c, w in zip(self.points[i][1], way)]
                    if users[i] == {piece}:
                        fresh[i] = (i, spot)
                    else:  # its neighbor keeps the old one
                        fresh[i] = (len(self.points), spot)
                        self.points.append((-1, self.points[i][1], self.points[i][2]))
                if i in fresh:
                    face[k] = fresh[i][0]
        for i, spot in fresh.values():
            self.points[i] = (self.points[i][0], spot, self.points[i][2])
        self.changed = True

    def write(self):
        text = lambda i: " ".join(["v"] + ["%.6f" % c for c in self.points[i][1]] + self.points[i][2])
        last = max(p[0] for p in self.points)
        end = "\r" if self.lines[last].endswith("\r") else ""
        _, old, _ = read(self.path)
        for i, (number, spot, _) in enumerate(self.points):
            if number >= 0 and spot != old[i][1]:
                self.lines[number] = text(i) + end
        face = 0
        for number, line in enumerate(self.lines):
            if line.split()[:1] == ["f"]:
                words = line.split()[1:]
                self.lines[number] = " ".join(["f"] + ["/".join([str(i + 1)] + w.split("/")[1:]) for i, w in zip(self.faces[face], words)]) + end
                face += 1
        self.lines[last + 1:last + 1] = [text(i) + end for i, p in enumerate(self.points) if p[0] < 0]
        with open(self.path, "w", encoding="utf-8", newline="") as file:
            file.write("\n".join(self.lines))


def spread(models):
    """Lifts faces until none of these models share a plane. Returns the shared area before and after, and the highest step."""
    def look():
        patches = {(m, key): patch for m, model in enumerate(models) for key, patch in patches_of(model.points, model.faces, model.pieces).items()}
        def meets(one, two):
            a, b = models[one[0]], models[two[0]]
            return not (a.fixed and b.fixed) and (not (a.fixed or b.fixed) or a.moves or b.moves)
        return patches, find(patches, meets)
    patches, found = look()
    before, highest = sum(found.values()), 0.0
    for _ in range(4):
        if not found:
            break
        near, least = {}, {}
        for one, two in found:
            near.setdefault(one, set()).add(two)
            near.setdefault(two, set()).add(one)
        # from the inside out, and in one plane the largest first
        order = sorted(near, key=lambda k: (not models[k[0]].fixed, round(patches[k][1] / SAME / 3), -round(patches[k][3], 6), k))
        for key in order:
            normal, far = patches[key][:2]
            step, tries = 0.0, True
            while tries and not models[key[0]].fixed:
                tries = False
                for other in near[key]:
                    if other in least:
                        below = far - dot(normal, patches[other][2][0][2][0]) # how far outside the other it lay, and has to lie
                        gap = below + step - least[other]
                        if abs(gap) < LIFT * 0.99 or below > SAME and gap < 0:
                            step += LIFT - gap
                            tries = True
            least[key] = step
            highest = max(highest, step)
        for key, step in least.items():
            if step:
                normal, far = patches[key][:2]
                # whatever else lies in this plane stays there, such as the other side of a sheet
                stays = {number for other, patch in patches.items() if other[0] == key[0] and other != key and abs(dot(normal, patch[0])) > 0.9998
                         and abs(dot(normal, patch[2][0][2][0]) - far) < NEAR for number in patch[4]}
                models[key[0]].lift(patches[key], tuple(n * step for n in normal), stays)
        patches, found = look()
    return before, sum(found.values()), highest


def main():
    args = sys.argv[1:]
    for path in [a for a in args if not a.startswith("--")]:
        models = [Model(path)]
        if "--parts" in args:
            folder, kind = os.path.split(path[:-4])
            facts = {}
            for file in [*glob.glob(os.path.join(folder, "*.json")), os.path.join(folder, "../../data/house_things.json")]:
                with open(file, encoding="utf-8") as text:
                    facts.update(json.load(text))
            models[0].fixed = True
            for part in facts[kind].get("parts", []):
                file = "%s/parts/%s.%s.obj" % (folder, kind, part["name"])
                if os.path.exists(file) and not part.get("node"):
                    models.append(Model(file, moves="moves" in part))
        before, after, highest = spread(models)
        changed = [model for model in models if model.changed]
        if before:
            print("%s: %.4f m2 stacked -> %.4f, highest step %.1f mm, %d files" % (path, before, after, highest * 1000, len(changed)))
        if "--write" in args:
            for model in changed:
                model.write()


if __name__ == "__main__":
    main()
