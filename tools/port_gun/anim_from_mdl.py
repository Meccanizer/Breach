"""After build_gun.py: puts a Source model's own movements on the game's arms and on the gun's parts.
  python tools/port_gun/anim_from_mdl.py <gun.json> <model without .mdl>     from the project root
Rewrites the clips of <out>.glb. The gun and the hands' places relative to it are copied; the elbows are worked out for the
game's longer arms. Clips the model has none of (walk, sprint and so on) keep the old gun's movement on top of the new hold.
"""
import json
import sys

import numpy as np

import mdl
import mdl_anim
from mdl_anim import quat_matrix

exec(open("tools/port_gun/build_gun.py", encoding="utf-8").read().replace("\nmain()\n", "\n"))

RATE = 60
FINGERS = {"thumb": "0", "index": "1", "middle": "2", "ring": "3", "little": "4"}
PARTS = {"Bolt": "ak_bolt", "Magazine": "MAGAZINE", "Trigger": "TRIGGER", "Selector": "ak_safety"}


def unit(v):
    return v / np.linalg.norm(v)


def to_quat(r):
    w = np.sqrt(max(0, 1 + r[0, 0] + r[1, 1] + r[2, 2])) / 2
    x = np.sqrt(max(0, 1 + r[0, 0] - r[1, 1] - r[2, 2])) / 2
    y = np.sqrt(max(0, 1 - r[0, 0] + r[1, 1] - r[2, 2])) / 2
    z = np.sqrt(max(0, 1 - r[0, 0] - r[1, 1] + r[2, 2])) / 2
    return np.array([np.copysign(x, r[2, 1] - r[1, 2]), np.copysign(y, r[0, 2] - r[2, 0]), np.copysign(z, r[1, 0] - r[0, 1]), w])


def times(a, b):
    ax, ay, az, aw = a
    bx, by, bz, bw = b
    return np.array([aw * bx + ax * bw + ay * bz - az * by, aw * by - ax * bz + ay * bw + az * bx, aw * bz + ax * by - ay * bx + az * bw, aw * bw - ax * bx - ay * by - az * bz])


def arc(a, b):
    """The shortest turn from direction a to direction b."""
    a, b = unit(a), unit(b)
    v, c = np.cross(a, b), a @ b
    k = np.array([[0, -v[2], v[1]], [v[2], 0, -v[0]], [-v[1], v[0], 0]])
    return np.eye(3) + k + k @ k / (1 + c)


def about_y(angle):
    return np.array([[np.cos(angle), 0, np.sin(angle)], [0, 1, 0], [-np.sin(angle), 0, np.cos(angle)]])


def hand_frame(wrist, index, middle, little):
    x = unit(middle - wrist)
    y = index - little
    y = unit(y - x * (x @ y))
    return np.column_stack([x, y, np.cross(x, y)])


gun = json.load(open(sys.argv[1], encoding="utf-8"))
mdl.load(sys.argv[2])
g, old = Glb(gun["out"] + ".glb"), Glb(gun["old"])
bone = {b["name"]: i for i, b in enumerate(mdl.bones)}
bind = mdl_anim.bind()
idle = mdl_anim.pose("idle", 0)
F = bone[gun.get("frame", "ak_frame")]
PARTS = gun.get("parts", PARTS)
# an assembled gun's meshes were placed against the frame bone itself
frame_bind = np.eye(4) if "assembly" in gun else bind[F]
M = np.eye(4)
M[:3, :3] = np.array([[-1, 0, 0], [0, 0, 1], [0, 1, 0]]) * gun["scale"]
M[:3, 3] = gun["move"]
W = M @ frame_bind @ np.linalg.inv(idle[F]) # from the animation's space to the game's
turn = W[:3, :3] / gun["scale"]
names = [n.get("name") for n in g.j["nodes"]]
rest_t = {n["name"]: np.array(n.get("translation", [0, 0, 0]), float) for n in g.j["nodes"]}
rest_q = {n["name"]: np.array(n.get("rotation", [0, 0, 0, 1]), float) for n in g.j["nodes"]}


def old_clips():
    out = {}
    for a in old.j["animations"]:
        tracks = {}
        for c in a["channels"]:
            s = a["samplers"][c["sampler"]]
            tracks[(old.j["nodes"][c["target"]["node"]]["name"], c["target"]["path"])] = (old.read(s["input"])[:, 0].astype(float), old.read(s["output"]).astype(float))
        out[a["name"]] = tracks
    return out


before = old_clips()


def at(track, t):
    times_, values = track
    v = values.copy()
    if v.shape[1] == 4: # neighbours on the same side of the sphere
        for i in range(1, len(v)):
            if v[i] @ v[i - 1] < 0:
                v[i] = -v[i]
    out = np.array([np.interp(t, times_, v[:, k]) for k in range(v.shape[1])])
    return unit(out) if len(out) == 4 else out


def held(clip, node, path, t):
    track = before[clip].get((node, path))
    return at(track, t) if track else (rest_q if path == "rotation" else rest_t)[node]


def pose_of(clip, t):
    """The old clip's own values: {(node, path): value}"""
    return {k: at(v, t) for k, v in before[clip].items()}


def source(clip, f):
    fps, frames = mdl_anim.animations()[clip][:2]
    a = min(int(f), frames - 1)
    b = min(a + 1, frames - 1)
    pa, pb, k = mdl_anim.pose(clip, a), mdl_anim.pose(clip, b), f - int(f)
    out = []
    for x, y in zip(pa, pb):
        m = x * (1 - k) + y * k
        u, _, v = np.linalg.svd(m[:3, :3])
        m[:3, :3] = u @ v
        out.append(m)
    return out


def posed(P, rolls):
    """Every node's local place and turn for one pose of the model. rolls: each forearm's roll a moment ago, and is updated."""
    out = {}
    point = lambda name: (W @ P[bone[name]])[:3, 3]
    way = lambda name: turn @ P[bone[name]][:3, :3]
    G = W @ P[F] @ np.linalg.inv(frame_bind) @ np.linalg.inv(M) # how the gun moved
    out["Gun"] = (G[:3, 3], G[:3, :3])
    for part, name in PARTS.items():
        d = lambda Q: frame_bind @ np.linalg.inv(Q[F]) @ Q[bone[name]] @ np.linalg.inv(bind[bone[name]]) # the part against the gun
        E = M @ d(P) @ np.linalg.inv(d(idle)) @ np.linalg.inv(M)
        out[part] = (E[:3, :3] @ rest_t[part] + E[:3, 3], E[:3, :3])
    for side, S in (("left", "L"), ("right", "R")):
        n = "ValveBiped.Bip01_%s_" % S
        local = {k: rest_t["%s_%s_1" % (side, k)] for k in ("index", "middle", "little")}
        A = hand_frame(point(n + "Hand"), point(n + "Finger1"), point(n + "Finger2"), point(n + "Finger4"))
        R_hand = A @ hand_frame(np.zeros(3), local["index"], local["middle"], local["little"]).T
        palm = (point(n + "Finger1") + point(n + "Finger2") + point(n + "Finger4")) / 3
        wrist = palm - R_hand @ (sum(local.values()) / 3)
        upper, fore, mid = side + "_upper_arm", side + "_forearm", side + "_forearm_twist"
        shoulder = held("idle", upper, "translation", 0)
        l1 = np.linalg.norm(rest_t[fore])
        l2 = np.linalg.norm(rest_t[mid]) + np.linalg.norm(rest_t[side + "_hand"])
        reach = wrist - shoulder
        far = np.linalg.norm(reach)
        if far > (l1 + l2) * 0.995:
            shoulder = wrist - unit(reach) * (l1 + l2) * 0.995
            far = (l1 + l2) * 0.995
        far = max(far, abs(l1 - l2) * 1.05)
        axis = unit(wrist - shoulder)
        # the elbow stays where the old hold has it, which was made for these arms
        R_up0 = quat_matrix(held("idle", upper, "rotation", 0))
        pole = R_up0[:, 1] * l1
        pole = unit(pole - axis * (axis @ pole))
        along = (l1 * l1 - l2 * l2 + far * far) / (2 * far)
        elbow = shoulder + axis * along + pole * np.sqrt(max(0, l1 * l1 - along * along))
        R_up = arc(R_up0[:, 1], elbow - shoulder) @ R_up0
        # the forearm's roll starts from the old hold, and follows the hand without ever jumping round
        R_fore0 = arc(R_up0[:, 1], elbow - shoulder) @ R_up0 @ quat_matrix(held("idle", fore, "rotation", 0))
        R_fore = arc(R_fore0[:, 1], shoulder + axis * far - elbow) @ R_fore0
        q = to_quat(R_fore.T @ R_hand @ quat_matrix(held("idle", side + "_hand", "rotation", 0)).T)
        roll = 2 * np.arctan2(q[1], q[3])
        last = rolls.get(side, 0.0)
        roll = last + (roll - last + np.pi) % (2 * np.pi) - np.pi
        rolls[side] = roll
        # most of it turns the whole forearm, the rest is spread towards the wrist so that the skin doesn't wring
        R_up = R_up @ about_y(roll * 0.25)
        R_fore = R_fore @ about_y(roll * 0.6)
        roll *= 0.4
        out[upper] = (shoulder, R_up)
        out[fore] = (rest_t[fore], R_up.T @ R_fore)
        for name, share in ((side + "_forearm_twist_1", 0.25), (side + "_forearm_twist_2", 0.5), (mid, 0.75)):
            out[name] = (rest_t[name], about_y(roll * share))
        R_mid = R_fore @ about_y(roll * 0.75)
        out[side + "_hand"] = (rest_t[side + "_hand"], R_mid.T @ R_hand)
        for finger, digit in FINGERS.items():
            parent, made_at = R_hand, np.eye(3)
            knuckles = unit(local["index"] - local["little"])
            knuckles_src = unit(bind[bone[n + "Finger1"]][:3, 3] - bind[bone[n + "Finger4"]][:3, 3])
            chain = [n + "Finger" + digit, n + "Finger%s1" % digit, n + "Finger%s2" % digit]
            for j in range(3):
                name = "%s_%s_%d" % (side, finger, j + 1)
                base = parent @ quat_matrix(rest_q[name])
                target = point(chain[j + 1]) - point(chain[j]) if j < 2 else way(chain[j])[:, 0]
                # which way round it is: the line of the knuckles, carried along with this joint, the same on both hands
                made_at = made_at @ quat_matrix(rest_q[name])
                mine = made_at.T @ knuckles
                theirs = turn @ P[bone[chain[j]]][:3, :3] @ bind[bone[chain[j]]][:3, :3].T @ knuckles_src
                ahead = np.array([0.0, 1.0, 0.0])
                R = hand_frame(np.zeros(3), mine, ahead, np.zeros(3))
                R = hand_frame(np.zeros(3), theirs, unit(target), np.zeros(3)) @ R.T
                out[name] = (rest_t[name], parent.T @ R)
                parent = R
    return {k: (t, to_quat(R)) for k, (t, R) in out.items()}


def values(posed_):
    out = {}
    for name, (t, q) in posed_.items():
        out[(name, "translation")] = np.array(t, float)
        out[(name, "rotation")] = q
    return out


hold = {}
stand = values(posed(idle, hold))
# nodes the model does not move keep the old hold
for key, v in pose_of("RESET", 0).items():
    stand.setdefault(key, v)


def rebased(clip, t):
    """The old clip's movement away from the old hold, on top of the new one."""
    out = dict(stand)
    for key, track in before[clip].items():
        v, first = at(track, t), at(before["idle"].get(key, before["RESET"][key]), 0)
        if key[1] == "rotation":
            out[key] = unit(times(times(stand[key], first * [-1, -1, -1, 1]), v))
        else:
            out[key] = stand[key] + v - first
    return out


def whole(key_of, t, clip):
    """A node of an old clip as a 4x4."""
    m = np.eye(4)
    m[:3, :3] = quat_matrix(held(clip, key_of, "rotation", t))
    m[:3, 3] = held(clip, key_of, "translation", t)
    return m


def carried(clip, t):
    """The old clip moves the gun; both arms go with it as one piece, so the hands never leave it."""
    moved = whole("Gun", t, clip) @ np.linalg.inv(whole("Gun", 0, "idle"))
    out = dict(stand)
    for node in ("Gun", "left_upper_arm", "right_upper_arm"):
        m = np.eye(4)
        m[:3, :3] = quat_matrix(stand[(node, "rotation")])
        m[:3, 3] = stand[(node, "translation")]
        m = moved @ m
        out[(node, "translation")], out[(node, "rotation")] = m[:3, 3], to_quat(m[:3, :3])
    return out


clips = {"RESET": [(0.0, stand), (0.1, stand)]}
for name in ("idle", "walk", "sprint", "dry_fire", "push_door"):
    length = max(t[-1] for t, _ in before[name].values())
    frames = []
    for t in np.linspace(0, length, int(round(length * RATE)) + 1):
        p = carried(name, t) if name in ("idle", "walk", "sprint") else rebased(name, t)
        if name == "idle": # the shooting finger lies along the guard, as before
            for key in before[name]:
                if key[0].startswith("right_index"):
                    p[key] = at(before[name][key], t)
        frames.append((t, p))
    clips[name] = frames
for name, how in gun["clips"].items():
    fps, count = mdl_anim.animations()[how["from"]][:2]
    first, last = how.get("frames", [0, count - 1])
    seconds = how.get("seconds", (last - first) / fps)
    frames, rolls = [], dict(hold)
    for t in np.linspace(0, seconds, int(round(seconds * RATE)) + 1):
        p = dict(stand)
        p.update(values(posed(source(how["from"], first + (last - first) * t / seconds), rolls)))
        if name == "fire": # the end settles into the hold
            k = np.clip((t / seconds - 0.75) / 0.25, 0, 1)
            for key in p:
                b = stand[key] if key[1] != "rotation" or stand[key] @ p[key] >= 0 else -stand[key]
                p[key] = p[key] * (1 - k) + b * k
                if key[1] == "rotation":
                    p[key] = unit(p[key])
        frames.append((t, p))
    if "strength" in how: # less of the movement away from the hold; the gun's parts move as far as ever
        for _, p in frames:
            for key in p:
                if key[0] not in PARTS:
                    b = stand[key] if key[1] != "rotation" or stand[key] @ p[key] >= 0 else -stand[key]
                    p[key] = b + (p[key] - b) * how["strength"]
                    if key[1] == "rotation":
                        p[key] = unit(p[key])
    # the model's fingers jump far in a single frame here and there, which looks broken: even that out
    fingers = [k for k in stand if k[1] == "rotation" and len(k[0].split("_")) > 2 and k[0].split("_")[1] in FINGERS]
    for key in fingers:
        series = np.array([p[key] for _, p in frames])
        for i in range(1, len(series)):
            if series[i] @ series[i - 1] < 0:
                series[i] = -series[i]
        padded = np.pad(series, ((6, 6), (0, 0)), "edge")
        weights = np.exp(-0.5 * (np.arange(-6, 7) / 3.0) ** 2)
        for i, (_, p) in enumerate(frames):
            p[key] = unit(weights @ padded[i:i + 13])
    clips[name] = frames
    # when the magazine has left the gun and when the bolt is furthest back, for the .tres
    away = [(t, np.linalg.norm(p[("Magazine", "translation")] - stand[("Magazine", "translation")])) for t, p in frames]
    gone = next((t for t, d in away if d > 0.09), None)
    back = max(frames, key=lambda f: f[1][("Bolt", "translation")][2])[0]
    print("%-13s %.2f s (source %.2f s)  magazine out %s  bolt back %.3f" % (name, seconds, (last - first) / fps, "%.3f" % gone if gone else "-", back))


def add(array, kind):
    while len(g.data) % 4:
        g.data.append(0)
    g.j["bufferViews"].append({"buffer": 0, "byteOffset": len(g.data), "byteLength": array.nbytes})
    g.data += array.tobytes()
    a = {"bufferView": len(g.j["bufferViews"]) - 1, "componentType": 5126, "count": len(array), "type": kind}
    if kind == "SCALAR":
        a["min"], a["max"] = [float(array.min())], [float(array.max())]
    g.j["accessors"].append(a)
    return len(g.j["accessors"]) - 1


animations = []
for name, frames in clips.items():
    when = add(np.array([t for t, _ in frames], np.float32).reshape(-1, 1), "SCALAR")
    channels, samplers = [], []
    for key in stand:
        series = np.array([p[key] for _, p in frames], np.float32)
        if key[1] == "rotation":
            for i in range(1, len(series)):
                if series[i] @ series[i - 1] < 0:
                    series[i] = -series[i]
        samplers.append({"input": when, "output": add(series, "VEC4" if key[1] == "rotation" else "VEC3"), "interpolation": "LINEAR"})
        channels.append({"sampler": len(samplers) - 1, "target": {"node": names.index(key[0]), "path": key[1]}})
    animations.append({"name": name, "channels": channels, "samplers": samplers})
g.j["animations"] = animations
g.write(gun["out"] + ".glb")
