"""Finds faces of a model that lie in one plane on top of each other, which flicker in the game, and lifts the smaller ones a little.
  python tools/unstack_faces.py [--write] <model.obj>...
Only positions change, by a millimeter or two. Faces, their order and their texture stay, so that the lightmap can still fit: compare
UV2 before and after with tests/uv2_checks.gd, as the light is baked for the old ones.
"""
import sys

LIFT = 0.0015  # meters
NEAR = 0.0004  # closer than this counts as one plane
LEAST = 0.0001  # square meters of overlap worth the trouble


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


def stacked(points, faces):
    part = parts_of(points, faces)
    flats = []
    for number, face in enumerate(faces):
        poly = [points[i][1] for i in face]
        normal = (0, 0, 0)
        for i in range(1, len(poly) - 1):
            normal = tuple(n + c for n, c in zip(normal, cross(sub(poly[i], poly[0]), sub(poly[i + 1], poly[0]))))
        size = dot(normal, normal) ** 0.5
        if size > 1e-8:
            normal = tuple(n / size for n in normal)
            flats.append((normal, dot(normal, poly[0]), poly, part[number], size / 2))
    flats.sort(key=lambda f: round(f[1], 3))
    found, selves = {}, 0.0
    for i, a in enumerate(flats):
        for b in flats[i + 1:]:
            if b[1] - a[1] > 0.003:
                break
            if dot(a[0], b[0]) < 0.9999 or abs(a[1] - b[1]) > NEAR:
                continue
            shared = overlap(a[2], b[2], a[0])
            if shared < LEAST:
                continue
            if a[3] == b[3]:
                selves += shared
                continue
            key = lambda f: (f[3], tuple(round(n, 2) + 0.0 for n in f[0]), round(f[1], 3))
            found.setdefault((key(a), key(b)), [0.0, a, b])[0] += shared
    return part, flats, found, selves


def main():
    args = sys.argv[1:]
    write = "--write" in args
    for path in [a for a in args if a != "--write"]:
        lines, points, faces = read(path)
        part, flats, found, selves = stacked(points, faces)
        before = sum(f[0] for f in found.values())
        if not found:
            if selves:
                print("%s: %.4f m2 within one piece, left alone" % (path, selves))
            continue
        near, normals, sizes = {}, {}, {}
        for (one, two), (_, a, b) in found.items():
            near.setdefault(one, set()).add(two)
            near.setdefault(two, set()).add(one)
            normals[one], normals[two] = a, b
        for key, flat in normals.items():
            sizes[key] = sum(f[4] for f in flats if f[3] == key[0] and dot(f[0], flat[0]) > 0.9999 and abs(f[1] - flat[1]) < NEAR)
        level = {}
        for key in sorted(near, key=lambda k: (-sizes[k], k)):
            used = {level[other] for other in near[key] if other in level}
            level[key] = next(n for n in range(99) if n not in used)
        moved = {}  # by vertex and piece: where to
        for key, high in level.items():
            if high:
                normal, far = normals[key][:2]
                for number, face in enumerate(faces):
                    for i in face if part[number] == key[0] else []:
                        if abs(dot(normal, points[i][1]) - far) < NEAR:
                            moved.setdefault((i, key[0]), {})[key] = tuple(n * LIFT * high for n in normal)
        users = {}
        for number, face in enumerate(faces):
            for i in face:
                users.setdefault(i, set()).add(part[number])
        last = max(p[0] for p in points)
        fresh, renamed, shifted = [], {}, []
        for (i, piece), shifts in moved.items():
            number, spot, rest = points[i]
            spot = [s + sum(m[k] for m in shifts.values()) for k, s in enumerate(spot)]
            if users[i] == {piece}:
                points[i] = (number, spot, rest)
                shifted.append(i)
            else: # its neighbor keeps the old one
                renamed[i, piece] = len(points)
                points.append((-1, spot, rest))
                fresh.append(len(points) - 1)
        faces = [[renamed.get((i, part[number]), i) for i in face] for number, face in enumerate(faces)]
        left = sum(f[0] for f in stacked(points, faces)[2].values())
        print("%s: %.4f m2 stacked -> %.4f, highest step %d, %d of %d vertices%s" % (path, before, left, max(level.values()), len(moved), len(points), ", and %.4f within one piece" % selves if selves else ""))
        if write:
            text = lambda i: " ".join(["v"] + ["%.6f" % c for c in points[i][1]] + points[i][2])
            end = "\r" if lines[last].endswith("\r") else ""
            for i in shifted:
                lines[points[i][0]] = text(i) + end
            face = 0
            for number, line in enumerate(lines):
                if line.split()[:1] == ["f"]:
                    words = line.split()[1:]
                    lines[number] = " ".join(["f"] + ["/".join([str(i + 1)] + w.split("/")[1:]) for i, w in zip(faces[face], words)]) + end
                    face += 1
            lines[last + 1:last + 1] = [text(i) + end for i in fresh]
            with open(path, "w", encoding="utf-8", newline="") as file:
                file.write("\n".join(lines))


if __name__ == "__main__":
    main()
