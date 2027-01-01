"""Step 3: cuts a gun's sounds out of field recordings, in the lengths and levels the game's other guns have.
  python tools/port_gun/cut_sounds.py <gun.json> <folder with the recordings>     from the project root
"sounds" in the json: for each name a list of [file, second the shot starts at], one for each numbered file. "body": the same,
for takes from further off that are laid under the shots.
"""
import json
import sys
import wave

import numpy as np

RATE = 44100
OUT = "game/art/sounds/%s_%s_%d.wav"
#          seconds, fade in, loudness in dB, highest frequency, most it may reach
LOOKS = {
    "shot": (0.33, 0.0005, -18.7, 16000, 0.87),
    "tail_in": (0.42, 0.001, -23.8, 9000, 0.64), # the shot in a small hard room
    "tail_out": (1.80, 0.060, -29.5, 7000, 0.40), # what comes back from outside, without the shot itself
    "far": (1.45, 0.002, -25.2, 1800, 0.63),
}

# Share of the sound below 200 Hz and above 2000 Hz, as the game's own guns have it. Field recordings are thin down there
TONE = {"shot": (0.27, 0.27), "tail_in": (0.17, 0.08), "tail_out": (0.11, 0.02), "far": (0.34, 0.01)}
MOST_LIFT = 8.0 # times, so that wind and hiss stay down


def record(path):
    with wave.open(path) as w:
        n, channels, rate, width = w.getnframes(), w.getnchannels(), w.getframerate(), w.getsampwidth()
        raw = np.frombuffer(w.readframes(n), np.uint8).reshape(-1, width)
    wide = np.zeros((len(raw), 4), np.uint8)
    wide[:, 4 - width:] = raw
    return (wide.view("<i4")[:, 0] / 2 ** 31).reshape(-1, channels).mean(1), rate


def at_rate(x, rate):
    """Another sampling rate, by cutting the spectrum."""
    n = int(len(x) * RATE / rate)
    return np.fft.irfft(np.fft.rfft(x)[:n // 2 + 1], n) * n / len(x)


def below(x, top, low=35):
    f = np.fft.rfftfreq(len(x) * 2, 1 / RATE)
    return np.fft.irfft(np.fft.rfft(x, len(x) * 2) / np.sqrt(1 + (f / top) ** 6) * (f / (f + low)), len(x) * 2)[:len(x)]


def toned(x, deep, bright):
    n = len(x) * 2
    s, f = np.fft.rfft(x, n), np.fft.rfftfreq(n, 1 / RATE)
    bands = [1 / (1 + (f / 200) ** 4), None, 1 - 1 / (1 + (f / 2000) ** 4)]
    bands[1] = 1 - bands[0] - bands[2]
    power = [(np.abs(s * b) ** 2).sum() for b in bands]
    want = [deep / (1 - deep - bright), 1, bright / (1 - deep - bright)]
    gain = [min(MOST_LIFT, np.sqrt(w * power[1] / (p + 1e-12))) for w, p in zip(want, power)]
    return np.fft.irfft(s * sum(b * g for b, g in zip(bands, gain)), n)[:len(x)]


def room(x, dice):
    """Early echoes of walls 1 to 4 m away and a short hiss after them."""
    t = np.arange(int(0.34 * RATE)) / RATE
    echo = dice.normal(size=len(t)) * np.exp(-t / 0.055) * 0.05
    for _ in range(9):
        echo[int(dice.uniform(0.005, 0.030) * RATE)] += dice.choice([-1, 1]) * dice.uniform(0.25, 0.6)
    n = len(x) + len(echo)
    return np.fft.irfft(np.fft.rfft(x, n) * np.fft.rfft(echo, n), n)


def main():
    gun, folder = json.load(open(sys.argv[1], encoding="utf-8")), sys.argv[2]
    for kind, takes in gun["sounds"].items():
        seconds, rise, loud, top, most = LOOKS[kind]
        for i, (name, start) in enumerate(takes):
            x, rate = record("%s/%s" % (folder, name))
            x = at_rate(x[int((start - 0.05) * rate):int((start + seconds + 0.3) * rate)], rate)
            head = x[:int(0.12 * RATE)]
            x = x[max(0, int(np.argmax(np.abs(head) > 0.2 * np.abs(head).max())) - int(0.001 * RATE)):] # right at the bang
            if kind == "shot" and "body" in gun: # the same gun from further off gives the crack its weight
                more, other = record("%s/%s" % (folder, gun["body"][i % len(gun["body"])][0]))
                at = gun["body"][i % len(gun["body"])][1]
                more = at_rate(more[int((at - 0.004) * other):int((at + seconds + 0.3) * other)], other)
                more = below(more, 2200)[:len(x)]
                x = x / np.abs(x).max()
                x[:len(more)] += more / np.abs(more).max() * 0.5
            if kind == "tail_in":
                x = room(x[:int(0.15 * RATE)], np.random.default_rng(i + 1))
            elif kind == "tail_out":
                x = x[int(0.03 * RATE):]
            x = toned(below(x, top)[:int(seconds * RATE)], *TONE[kind])
            t = np.arange(len(x)) / RATE
            x = x * np.minimum(1, t / rise) * np.minimum(1, (t[-1] - t) / (seconds * 0.25))
            low, high = 0.01, 1000.0
            for _ in range(40): # as loud as its neighbors: the peaks are rounded off just as much as that takes
                drive = (low * high) ** 0.5
                y = np.tanh(x / np.abs(x).max() * drive)
                y *= most / np.abs(y).max()
                low, high = (drive, high) if 20 * np.log10(np.sqrt((y ** 2).mean())) < loud else (low, drive)
            x = y
            path = OUT % (kind, gun["sound_name"], i + 1)
            with wave.open(path, "wb") as w:
                w.setnchannels(1)
                w.setsampwidth(2)
                w.setframerate(RATE)
                w.writeframes((x * 32767).round().astype("<i2").tobytes())
            print(path, "%.2f s" % (len(x) / RATE), "peak %.2f" % np.abs(x).max(), "%.1f dB" % (20 * np.log10(np.sqrt((x ** 2).mean()))))


main()
