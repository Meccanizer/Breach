"""Animations of a Source model (version 49, data inside the .mdl): each bone's place in the model's space over time."""
import struct

import numpy as np

import mdl


def quat_matrix(q):
    x, y, z, w = q / np.linalg.norm(q)
    return np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
                     [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
                     [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])


def euler_matrix(a):
    (sx, sy, sz), (cx, cy, cz) = np.sin(a), np.cos(a)
    return np.array([[cz, -sz, 0], [sz, cz, 0], [0, 0, 1]]) @ np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]]) @ np.array([[1, 0, 0], [0, cx, -sx], [0, sx, cx]])


def animations():
    """name: (frames per second, number of frames, flags, where its description is)"""
    m, found = mdl.m, {}
    count, at = struct.unpack_from("<2i", m, 180)
    for i in range(count):
        o = at + i * 100
        name = mdl.S(o + mdl.I(m, o + 4)).lstrip("@")
        found[name] = (struct.unpack_from("<f", m, o + 8)[0], mdl.I(m, o + 16), mdl.I(m, o + 12), o)
    return found


def bind():
    """4x4 of every bone where the meshes were made."""
    out = []
    for bone in mdl.bones:
        t = np.eye(4)
        t[:3] = bone["p2b"]
        out.append(np.linalg.inv(t))
    return out


def yawed(frame, degrees):
    """A bone's place turned about the vertical, for a model whose barrel does not point straight ahead."""
    t = np.eye(4)
    t[:3, :3] = euler_matrix(np.radians([0, 0, degrees]))
    return t @ frame


def _value(at, frame, scale):
    m = mdl.m
    while True:
        valid, total = m[at], m[at + 1]
        assert total, "broken animation data"
        if frame < total:
            break
        frame -= total
        at += 2 * (valid + 1)
    return struct.unpack_from("<h", m, at + 2 * (min(frame, valid - 1) + 1))[0] * scale


def pose(name, frame):
    """4x4 of every bone in the model's space."""
    m = mdl.m
    fps, frames, flags, o = animations()[name]
    block, index = mdl.I(m, o + 52), mdl.I(m, o + 56)
    section, per = mdl.I(m, o + 80), mdl.I(m, o + 84)
    if per:
        k = frame // per
        if frames > per and frame == frames - 1:
            k, frame = (frames // per) + 1, 0
        else:
            frame -= k * per
        block, index = struct.unpack_from("<2i", m, o + section + k * 8)
    assert block == 0, "animation is in an .ani file"
    bo = mdl.I(m, 160)
    moved = {}
    at = o + index
    while True:
        bone, f, step = m[at], m[at + 1], struct.unpack_from("<h", m, at + 2)[0]
        if bone != 255:
            b = bo + bone * 216
            turn = place = None
            data = at + 4
            if f & 0x02: # Quaternion48
                x, y, z = struct.unpack_from("<3H", m, data)
                q = np.array([(x - 32768) / 32768, (y - 32768) / 32768, ((z & 0x7fff) - 16384) / 16384])
                q = np.append(q, np.sqrt(max(0, 1 - q @ q)) * (-1 if z >> 15 else 1))
                turn, data = quat_matrix(q), data + 6
            if f & 0x20: # Quaternion64
                v = struct.unpack_from("<Q", m, data)[0]
                q = np.array([((v >> s & 0x1fffff) - 1048576) / 1048576.5 for s in (0, 21, 42)])
                q = np.append(q, np.sqrt(max(0, 1 - q @ q)) * (-1 if v >> 63 else 1))
                turn, data = quat_matrix(q), data + 8
            if f & 0x01:
                place = np.frombuffer(m, "<f2", 3, data).astype(float)
            pointers = at + 4
            for kind, mask in (("turn", 0x08), ("place", 0x04)):
                if not f & mask:
                    continue
                offsets = struct.unpack_from("<3h", m, pointers)
                scale = struct.unpack_from("<3f", m, b + (84 if kind == "turn" else 72))
                base = struct.unpack_from("<3f", m, b + (60 if kind == "turn" else 32))
                v = np.array([(_value(pointers + offsets[k], frame, scale[k]) if offsets[k] else 0) + (0 if f & 0x10 else base[k]) for k in range(3)])
                if kind == "turn":
                    turn = euler_matrix(v)
                else:
                    place = v
                pointers += 6
            moved[bone] = (turn, place)
        if not step:
            break
        at += step
    world = []
    for i, bone in enumerate(mdl.bones):
        b = bo + i * 216
        turn, place = moved.get(i, (None, None))
        t = np.eye(4)
        t[:3, :3] = turn if turn is not None else quat_matrix(np.array(struct.unpack_from("<4f", m, b + 44)))
        t[:3, 3] = place if place is not None else struct.unpack_from("<3f", m, b + 32)
        world.append(t if bone["parent"] < 0 else world[bone["parent"]] @ t)
    return world
