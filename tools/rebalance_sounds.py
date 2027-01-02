"""Evens out the game's sounds. Run it again after sound files are replaced, then let Godot import.
  python tools/rebalance_sounds.py     from the project root (needs numpy)
1. A gun whose numbered shot files are all copies of the first gets takes that differ from it (also for "far").
2. A gun whose room and yard tails are silent gets tails made from its own shot.
3. The decibels in ABOUT of game/scripts/sounds.gd are set from the measured files, so that each kind plays as loud as
   TARGETS says. Footsteps and the sounds not named there are left alone.
Only files that are copies, silent, or were written by this script before are written (tools/rebalance_made.json keeps
their checksums), so real recordings put in their place are never overwritten.
"""
import glob
import hashlib
import json
import os
import re
import wave
import zlib

import numpy as np

RATE = 44100
SOUNDS = "game/art/sounds/"
CODE = "game/scripts/sounds.gd"
MADE = "tools/rebalance_made.json"
GUNFIRE, LIFT = 3.0, 5.0 # what sounds.gd adds on top of ABOUT; keep equal to the constants there
TAIL_FILE = -16.0 # loudness the tails are written at

# Loudness at close range, dB below full scale, of the loudest 50 ms. Louder is nearer to 0.
GUNS = {"pistol": -12.5, "glock": -12.5, "deagle": -10.5, "smg": -12.0, "mp5": -12.0, "bizon": -12.0, "rifle": -10.0,
        "g36c": -10.0, "mg": -9.5, "lmg": -9.5, "rpk": -9.5, "dmr": -9.0, "sniper": -8.0, "shotgun": -8.5, "launcher": -11.0}
FAR, TAIL_IN, TAIL_OUT = -2.5, -8.0, -10.0 # against the gun's own shot
BLASTS = {"blast_charge": -6.5, "blast_strip": -8.0, "far_charge": -9.0, "far_strip": -11.0}
TARGETS = [ # the first pattern that matches a name
    (r"mag_in_", -19.0), (r"mag_out_", -21.0), (r"rack_", -18.0), (r"bolt_", -19.5), (r"pump", -17.0), (r"shell_", -22.0),
    (r"load_", -22.0), (r"lid_close", -18.0), (r"lid_open", -21.0), (r"belt_", -22.0), (r"dry$", -22.0),
    (r"gore$", -14.0), (r"hit_body", -13.0), (r"hit_helmet", -12.0), (r"die$", -14.0), (r"hurt$", -18.0),
    (r"land_hard", -14.0), (r"land_soft", -19.0), (r"door_burst", -9.0), (r"door_close", -16.0),
    (r"bump_(wood|metal)_heavy", -12.0), (r"blow_butt", -13.0), (r"blow_fist", -15.0), (r"hammer", -12.0),
    (r"break_(glass|brick)", -11.0), (r"break_(plaster|wood)", -12.0),
]


def read(path):
    with wave.open(path) as w:
        assert w.getsampwidth() == 2, "only 16 bit: " + path
        x = np.frombuffer(w.readframes(w.getnframes()), "<i2").reshape(-1, w.getnchannels()).mean(1) / 32768
        return x, w.getframerate()


def write(path, x, rate, made):
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(rate)
        w.writeframes((np.clip(x, -1, 1) * 32767).round().astype("<i2").tobytes())
    made[os.path.basename(path)] = checksum(path)


def checksum(path):
    with open(path, "rb") as f:
        return hashlib.md5(f.read()).hexdigest()


def loudness(x, rate):
    """The loudest 50 ms, in dB."""
    size = int(rate * 0.05)
    power = np.concatenate([[0], np.cumsum(np.pad(x, (0, max(0, size - len(x)))) ** 2)])
    return 10 * np.log10((power[size:] - power[:-size]).max() / size + 1e-12)


def shaped(x, rate, curve):
    """x with its spectrum multiplied by curve(hertz)."""
    n = len(x) * 2
    return np.fft.irfft(np.fft.rfft(x, n) * curve(np.fft.rfftfreq(n, 1 / rate)), n)[:len(x)]


def below(x, rate, top, low=80.0):
    return shaped(x, rate, lambda f: f / (f + low) / np.sqrt(1 + (f / top) ** 4))


def convolved(x, ir):
    n = len(x) + len(ir)
    return np.fft.irfft(np.fft.rfft(x, n) * np.fft.rfft(ir, n), n)


def fitted(x, length):
    return np.pad(x, (0, max(0, length - len(x))))[:length]


def head_of(x, rate, seconds):
    part = x[:int(seconds * rate)]
    return part * np.minimum(1, (len(part) - np.arange(len(part))) / (len(part) * 0.4))


def finished(x, rate, loud):
    x = x * np.minimum(1, (len(x) - np.arange(len(x))) / (len(x) * 0.3))
    x = x * 10 ** ((loud - loudness(x, rate)) / 20)
    return x * min(1.0, 0.9 / np.abs(x).max())


def another_take(x, rate, dice, much):
    """The same shot as it might have come out the next time: pitch, tone, ground echo and decay a little different."""
    speed = 1 + dice.choice([-1, 1]) * dice.uniform(0.012, 0.028) * much
    y = fitted(np.interp(np.arange(0, len(x) - 1, speed), np.arange(len(x)), x), len(x))
    gains = [dice.uniform(-2.5, 2.5) * much for _ in range(3)]
    y = shaped(y, rate, lambda f: 10 ** ((gains[0] / (1 + (f / 250) ** 2)
                                          + gains[1] * np.exp(-np.log2(np.maximum(f, 1) / 1500) ** 2)
                                          + gains[2] * (1 - 1 / (1 + (f / 3500) ** 2))) / 20))
    late = int(dice.uniform(0.003, 0.012) * rate) # off the ground or a wall close by
    echo = np.concatenate([np.zeros(late), y[:-late]])
    y = y + dice.choice([-1, 1]) * dice.uniform(0.12, 0.25) * much * below(echo, rate, 3000)
    y = y * np.exp(-np.arange(len(y)) / rate * dice.uniform(-0.4, 1.2) * much)
    y = y * 10 ** ((loudness(x, rate) - loudness(y, rate)) / 20)
    return y * min(1.0, 0.98 / np.abs(y).max())


def room_tail(x, rate, dice):
    """What walls a few meters away send back: many early echoes and a short dense decay, without the shot itself."""
    t = np.arange(int(0.5 * rate)) / rate
    ir = dice.normal(size=len(t)) * np.exp(-t / 0.07) * 0.07 * np.clip((t - 0.012) / 0.01, 0, 1)
    for _ in range(14):
        at = dice.uniform(0.005, 0.040)
        ir[int(at * rate)] += dice.choice([-1, 1]) * np.exp(-at / 0.04) * dice.uniform(0.5, 1.0)
    y = fitted(convolved(head_of(x, rate, 0.12), ir), int(0.55 * rate))
    return finished(below(y, rate, 5500, 90), rate, TAIL_FILE)


def yard_tail(x, rate, dice):
    """Slap-back off walls and houses across a yard: a few separate echoes, each later, weaker and duller."""
    part = head_of(x, rate, 0.18)
    out = np.zeros(int(1.1 * rate))
    for at, amp, top in [(0.085, 1.0, 3200), (0.17, 0.65, 2200), (0.29, 0.45, 1500), (0.47, 0.3, 1000)]:
        start = int(at * dice.uniform(0.86, 1.14) * rate)
        t = np.arange(int(0.05 * rate)) / rate
        smear = dice.normal(size=len(t)) * np.exp(-t / 0.012) * 0.12 # no wall is flat
        smear[0] += 1.0
        echo = below(fitted(convolved(part, smear), len(out) - start), rate, top, 120)
        out[start:] += amp * echo
    return finished(out, rate, TAIL_FILE)


def takes_and_tails(made):
    for gun in GUNS:
        for kind, count, much in [("shot", 4, 1.0), ("far", 2, 1.4)]:
            first = "%s%s_%s_1.wav" % (SOUNDS, kind, gun)
            if not os.path.exists(first):
                continue
            x, rate = read(first)
            for i in range(2, count + 1):
                path = "%s%s_%s_%d.wav" % (SOUNDS, kind, gun, i)
                if os.path.exists(path) and (checksum(path) == checksum(first) or made.get(os.path.basename(path)) == checksum(path)):
                    dice = np.random.default_rng(zlib.crc32(os.path.basename(path).encode()))
                    write(path, another_take(x, rate, dice, much), rate, made)
        source = "%sshot_%s_1.wav" % (SOUNDS, gun)
        if not os.path.exists(source):
            continue
        x, rate = read(source)
        for kind, make in [("tail_in", room_tail), ("tail_out", yard_tail)]:
            for i in (1, 2):
                path = "%s%s_%s_%d.wav" % (SOUNDS, kind, gun, i)
                if not os.path.exists(path) or not np.any(read(path)[0]) or made.get(os.path.basename(path)) == checksum(path):
                    dice = np.random.default_rng(zlib.crc32(os.path.basename(path).encode()))
                    write(path, make(x, rate, dice), rate, made)


def measured(name):
    """Mean loudness and highest peak over the files of a name."""
    paths = [p for p in glob.glob(SOUNDS + name + "*.wav") if re.fullmatch(re.escape(name) + r"(_\d+)?\.wav", os.path.basename(p))]
    if not paths:
        return None
    loud, peak = [], []
    for path in paths:
        x, rate = read(path)
        loud.append(loudness(x, rate))
        peak.append(20 * np.log10(np.abs(x).max() + 1e-9))
    return np.mean(loud), max(peak)


def wanted(name):
    """(loudness, what the code adds, highest the peak may reach) or None."""
    gun = re.fullmatch(r"(shot|far|tail_in|tail_out)_(\w+)", name)
    if gun and gun.group(2) in GUNS:
        kind = gun.group(1)
        return GUNS[gun.group(2)] + {"shot": 0.0, "far": FAR, "tail_in": TAIL_IN, "tail_out": TAIL_OUT}[kind], 0.0 if kind == "far" else GUNFIRE, 0.0
    if name in BLASTS:
        return BLASTS[name], 0.0, 6.0 # the limiter holds these
    for pattern, loud in TARGETS:
        if re.match(pattern, name):
            return loud, LIFT, -0.5
    return None


def levels():
    with open(CODE, encoding="utf-8", newline="") as f:
        code = f.read()
    start = code.index("const ABOUT")
    end = code.index("\n}", start)
    changed = 0

    def set_one(found):
        nonlocal changed
        want, have = wanted(found.group(1)), measured(found.group(1))
        if not want or not have:
            return found.group(0)
        loud, adds, most = want
        value = round(min(loud - have[0] - adds, most - have[1] - adds), 1)
        changed += value != float(found.group(3))
        return '"%s": [%s, %.1f,' % (found.group(1), found.group(2), value)

    table = re.sub(r'"(\w+)": \[(\d+), (-?[\d.]+),', set_one, code[start:end])
    with open(CODE, "w", encoding="utf-8", newline="") as f:
        f.write(code[:start] + table + code[end:])
    print("levels changed in %s: %d" % (CODE, changed))


def main():
    made = json.load(open(MADE)) if os.path.exists(MADE) else {}
    before = dict(made)
    takes_and_tails(made)
    json.dump(made, open(MADE, "w"), indent=0, sort_keys=True)
    print("sound files written: %d" % sum(before.get(k) != v for k, v in made.items()))
    levels()


main()
