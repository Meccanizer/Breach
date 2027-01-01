"""After build_gun.py: puts a Source model's own movements on the game's arms and on the gun's parts.
  python tools/port_gun/anim_from_mdl.py <gun.json> <model without .mdl>     from the project root
Rewrites the clips of <out>.glb. The gun and the hands' places relative to it are copied; the elbows are worked out for the
game's longer arms. A part in "rest" (see from_mdl.py) stays there; a clip moves it only if its "moves" names it:
{part: [from, to]} in seconds, and a third value true hides it until then. Clips the model has none of (walk, sprint and so on) keep the old gun's movement on top of the new hold.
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
idle = mdl_anim.pose(gun.get("idle", "idle"), 0)
F = bone[gun.get("frame", "ak_frame")]
PARTS = gun.get("parts", PARTS)
# an assembled gun's meshes were placed against the frame bone itself
frame_bind = np.eye(4) if "assembly" in gun else mdl_anim.yawed(bind[F], gun.get("yaw", 0))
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


RESTS = {part: mdl_anim.pose(*where) for part, where in gun.get("rest", {}).items()}
LEAP = 4.0 # units between two frames: the model swaps the part for another there, so it must not be seen on the way


def source(clip, f):
    fps, frames = mdl_anim.animations()[clip][:2]
    a = min(int(f), frames - 1)
    b = min(a + 1, frames - 1)
    pa, pb, k = mdl_anim.pose(clip, a), mdl_anim.pose(clip, b), f - int(f)
    out = []
    swapped = {bone[name] for name in PARTS.values() if np.linalg.norm((np.linalg.inv(pa[F]) @ pa[bone[name]] - np.linalg.inv(pb[F]) @ pb[bone[name]])[:3, 3]) > LEAP}
    for x, y in zip(pa, pb):
        m = x * (1 - k) + y * k
        u, _, v = np.linalg.svd(m[:3, :3])
        m[:3, :3] = u @ v
        out.append(m)
    near = pa if k < 0.5 else pb
    for i in swapped: # where the nearer frame has it, against the gun as it is now
        out[i] = out[F] @ np.linalg.inv(near[F]) @ near[i]
    return out


def easy_arm(side, shoulder, elbow, wrist, palm, R_hand, theirs, l1, l2):
    """An arm for "easy_wrists": where the hand would be bent too far back, the forearm comes from where the model's own does, and
    the shoulder, which is out of sight, gives way. The forearm turns with the hand, so the wrist is never wrung."""
    upper, fore, mid, hand = side + "_upper_arm", side + "_forearm", side + "_forearm_twist", side + "_hand"
    mine, theirs = unit(wrist - elbow), unit(theirs)
    bent = np.degrees(np.arccos(np.clip(palm @ mine, -1, 1)))
    k = np.clip((bent - 45) / 25, 0, 1)
    k = k * k * (3 - 2 * k)
    way = unit(mine * (1 - k) + theirs * k)
    elbow = wrist - way * l2
    R_up = quat_matrix(held("idle", upper, "rotation", 0))
    along = unit(elbow - shoulder + R_up[:, 1]) # as if from a meter further back, so that it can't swing round when the elbow comes close
    R_up = arc(R_up[:, 1], along) @ R_up
    first = quat_matrix(held("idle", hand, "rotation", 0))
    R_fore = R_hand @ first.T
    R_fore = arc(R_fore[:, 1], way) @ R_fore
    out = {upper: (elbow - along * l1, R_up), fore: (rest_t[fore], R_up.T @ R_fore), hand: (rest_t[hand], R_fore.T @ R_hand)}
    for name in (side + "_forearm_twist_1", side + "_forearm_twist_2", mid):
        out[name] = (rest_t[name], np.eye(3))
    return out


GRIP = gun.get("grip", 0) # how far the game's longer fingers close onto the gun where a hand holds it: 1 as near as the model's own


def holds(P, n):
    """GRIP when this hand of the model is where it holds the gun or the pump in its standing clip, 0 from 3 cm away."""
    hand = bone[n + "Hand"]
    off = min(np.linalg.norm((np.linalg.inv(P[k]) @ P[hand] - np.linalg.inv(idle[k]) @ idle[hand])[:3, 3]) for k in (F, bone[PARTS["Bolt"]]))
    k = np.clip(1 - off * gun["scale"] / 0.03, 0, 1)
    return GRIP * k * k * (3 - 2 * k)


def closed(joints, tip, l1, l2, share):
    """Directions of a finger's three bones: its third joint is drawn to where the model has it, the second bends outward for that."""
    first, second = unit(joints[1] - joints[0]), unit(joints[2] - joints[1])
    to = first * l1 + second * l2
    to = to + (joints[2] - joints[0] - to) * share
    d = np.clip(np.linalg.norm(to), abs(l1 - l2) * 1.2, (l1 + l2) * 0.999)
    line = unit(to)
    outward = -(tip - line * (line @ tip))
    if np.linalg.norm(outward) < 0.15: # straight: nothing says which way it bends
        return first, second, tip
    x = (l1 * l1 - l2 * l2 + d * d) / (2 * d)
    joint = line * x + unit(outward) * np.sqrt(max(0, l1 * l1 - x * x))
    now = unit(line * d - joint)
    return unit(joint), now, arc(second, now) @ tip


def fingers_of(side, n, R_hand, local, P, point, way):
    out = {}
    grip = holds(P, n) if GRIP else 0
    for finger, digit in FINGERS.items():
        parent, made_at = R_hand, np.eye(3)
        knuckles = unit(local["index"] - local["little"])
        knuckles_src = unit(bind[bone[n + "Finger1"]][:3, 3] - bind[bone[n + "Finger4"]][:3, 3])
        chain = [n + "Finger" + digit, n + "Finger%s1" % digit, n + "Finger%s2" % digit]
        ways = None
        if grip and finger != "thumb" and (side, finger) != ("right", "index"):
            l1, l2 = (np.linalg.norm(rest_t["%s_%s_%d" % (side, finger, j)]) for j in (2, 3))
            ways = closed([point(c) for c in chain], unit(way(chain[2])[:, 0]), l1, l2, grip)
        for j in range(3):
            name = "%s_%s_%d" % (side, finger, j + 1)
            base = parent @ quat_matrix(rest_q[name])
            target = ways[j] if ways else point(chain[j + 1]) - point(chain[j]) if j < 2 else way(chain[j])[:, 0]
            # which way round it is: the line of the knuckles, carried along with this joint, the same on both hands
            made_at = made_at @ quat_matrix(rest_q[name])
            mine = made_at.T @ knuckles
            theirs = turn @ P[bone[chain[j]]][:3, :3] @ bind[bone[chain[j]]][:3, :3].T @ knuckles_src
            ahead = np.array([0.0, 1.0, 0.0])
            R = hand_frame(np.zeros(3), mine, ahead, np.zeros(3))
            R = hand_frame(np.zeros(3), theirs, unit(target), np.zeros(3)) @ R.T
            out[name] = (rest_t[name], parent.T @ R)
            parent = R
    return out


def dipped(P, how, t):
    """"dip" of a clip: {"times": [starts, is down, still down, is back], "depth": meters, "magazine_from": seconds}. The left hand
    and the magazine sink out of view meanwhile: the model changes one magazine for the other there, within a frame."""
    if "dip" not in how:
        return P
    a, b, c, d = how["dip"]["times"]
    k = np.clip(min((t - a) / (b - a), (d - t) / (d - c)), 0, 1)
    down = np.eye(4)
    down[:3, 3] = np.linalg.inv(turn) @ np.array([0, -how["dip"]["depth"] * k * k * (3 - 2 * k), 0]) / gun["scale"]
    moved = {bone[name] for name in bone if name.startswith("ValveBiped.Bip01_L_")}
    if t >= how["dip"].get("magazine_from", 0):
        moved.add(bone[PARTS["Magazine"]])
    return [down @ m if i in moved else m for i, m in enumerate(P)]


def posed(P, rolls):
    """Every node's local place and turn for one pose of the model. rolls: each forearm's roll a moment ago, and is updated."""
    out = {}
    point = lambda name: (W @ P[bone[name]])[:3, 3]
    way = lambda name: turn @ P[bone[name]][:3, :3]
    G = W @ P[F] @ np.linalg.inv(frame_bind) @ np.linalg.inv(M) # how the gun moved
    out["Gun"] = (G[:3, 3], G[:3, :3])
    for part, name in PARTS.items():
        d = lambda Q: frame_bind @ np.linalg.inv(Q[F]) @ Q[bone[name]] @ np.linalg.inv(bind[bone[name]]) # the part against the gun
        E = M @ d(P) @ np.linalg.inv(d(RESTS.get(part, idle))) @ np.linalg.inv(M)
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
        if gun.get("easy_wrists"):
            out.update(easy_arm(side, shoulder, elbow, wrist, unit(palm - wrist), R_hand, turn @ (P[bone[n + "Hand"]] - P[bone[n + "Forearm"]])[:3, 3], l1, l2))
            out.update(fingers_of(side, n, R_hand, local, P, point, way))
            continue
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
        out.update(fingers_of(side, n, R_hand, local, P, point, way))
    return {k: (t, to_quat(R)) for k, (t, R) in out.items()}


def values(posed_):
    out = {}
    for name, (t, q) in posed_.items():
        out[(name, "translation")] = np.array(t, float)
        out[(name, "rotation")] = q
    return out


hold = {}
stand = values(posed(idle, hold))
# clips may hide the magazine for a while with "gone": [from, to] in seconds: after the old one is thrown, until the new one is in the hand
if any("gone" in how for how in gun["clips"].values()):
    stand[("Magazine", "scale")] = np.ones(3)
for part in RESTS:
    stand.update({(part, "translation"): rest_t[part], (part, "rotation"): rest_q[part], (part, "scale"): np.ones(3)})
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


def shoved(p, t, length):
    """"shove" of a gun, [x, y, z] like "held" in its .tres: the left arm pushes the door exactly as it was made (shove.json), from and back
    to this gun's hold. Without it the arm only repeats the turns on top of its own hold, and the hand ends up anywhere."""
    if "shove" not in gun:
        return p
    made = json.load(open("tools/port_gun/shove.json", encoding="utf-8"))
    k = np.clip(min(t / 0.12, (length - t) / 0.2), 0, 1)
    k = k * k * (3 - 2 * k)
    for name, rows in made.items():
        key = tuple(name.split(" "))
        if name == "times" or key not in p:
            continue
        v = at((np.array(made["times"]), np.array(rows)), t) if len(rows) > 1 else np.array(rows[0])
        if key == ("left_upper_arm", "translation"):
            v = v - gun["shove"]
        if key[1] == "rotation":
            p[key] = unit(p[key] * (1 - k) + (v if v @ p[key] >= 0 else -v) * k)
        else:
            p[key] = p[key] * (1 - k) + v * k
    return p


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
        if name == "push_door":
            p = shoved(p, t, length)
        if name == "idle": # the shooting finger lies along the guard, as before
            for key in before[name]:
                if key[0].startswith("right_index"):
                    p[key] = at(before[name][key], t)
        frames.append((t, p))
    clips[name] = frames
for name, how in gun["clips"].items():
    fps, count = mdl_anim.animations()[how["from"]][:2]
    first, last = how.get("frames", [0, count - 1])
    if how.get("still"): # one pose, such as the slide held back: the source's last, or the last of "frames"
        posed_ = dict(stand)
        posed_.update(values(posed(source(how["from"], last), dict(hold))))
        clips[name] = [(0.0, posed_), (0.1, posed_)]
        continue
    seconds = how.get("seconds", (last - first) / fps)
    frames, rolls = [], dict(hold)
    for t in np.linspace(0, seconds, int(round(seconds * RATE)) + 1):
        p = dict(stand)
        p.update(values(posed(dipped(source(how["from"], first + (last - first) * t / seconds), how, t), rolls)))
        for part in RESTS:
            begin, end, hidden = (*how.get("moves", {}).get(part, [1, 0]), False)[:3]
            if not begin <= t <= end:
                p.update({key: stand[key] for key in stand if key[0] == part})
                if hidden and t < begin:
                    p[(part, "scale")] = np.full(3, 0.001)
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
    if "gone" in how:
        for t, p in frames:
            if how["gone"][0] <= t < how["gone"][1]:
                p[("Magazine", "scale")] = np.full(3, 0.001)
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
