"""A gun's sounds from single recordings of it (16 bit .wav), instead of cut_sounds.py.
  python tools/port_gun/gun_sounds.py <gun.json> <folder with the recordings>     from the project root
"gun_sounds" in the json: game file -> [recording, seconds to keep, loudness of the first third of a second in dB or null].
A recording of null writes silence, for layers the shot's own recording already has.
"""
import json
import sys
import wave

import numpy as np

gun, folder = json.load(open(sys.argv[1], encoding="utf-8")), sys.argv[2]
for out, (name, seconds, loud) in gun["gun_sounds"].items():
    if name is None:
        x, rate = np.zeros(int(seconds * 44100)), 44100
    else:
        with wave.open("%s/%s" % (folder, name)) as w:
            rate = w.getframerate()
            assert w.getsampwidth() == 2, "only 16 bit: " + name
            x = np.frombuffer(w.readframes(w.getnframes()), "<i2").reshape(-1, w.getnchannels()).mean(1) / 32768
        x = x[:int(seconds * rate)]
        if loud is not None:
            x = x * 10 ** (loud / 20) / np.sqrt((x[:int(0.33 * rate)] ** 2).mean())
        x = x * np.minimum(1, (len(x) - np.arange(len(x))) / (0.25 * len(x))) # no click where it is cut off
    with wave.open("game/art/sounds/%s.wav" % out, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(rate)
        w.writeframes((np.clip(x, -1, 1) * 32767).round().astype("<i2").tobytes())
    print(out, "%.2f s" % (len(x) / rate), "peak %.2f" % np.abs(x).max())
