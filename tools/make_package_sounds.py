"""The beeps of the packages: one where it lies, and a sharper double one while somebody carries it.
  python tools/make_package_sounds.py     from the project root
Writes game/art/sounds/package_beep.wav and package_alarm.wav (mono, 16 bit); sounds.gd says how loud and how far.
"""
import math
import struct
import wave

RATE = 44100


def tone(seconds, pitches, peak):
    """pitches: [hertz, share]. A lower part gets through walls, which take the high ones."""
    total = sum(share for _, share in pitches)
    out = []
    for i in range(int(seconds * RATE)):
        edge = min(1.0, i / (0.004 * RATE), (seconds * RATE - i) / (0.012 * RATE)) # no click
        out.append(peak * edge * sum(share * math.sin(math.tau * hertz * i / RATE) for hertz, share in pitches) / total)
    return out


def save(name, samples):
    with wave.open("game/art/sounds/%s.wav" % name, "wb") as out:
        out.setnchannels(1)
        out.setsampwidth(2)
        out.setframerate(RATE)
        out.writeframes(b"".join(struct.pack("<h", round(x * 32767)) for x in samples))
    print(name, "%.2f s" % (len(samples) / RATE))


save("package_beep", tone(0.13, [[980, 0.6], [1960, 1.0]], 0.6))
high = tone(0.08, [[1320, 0.6], [2640, 1.0], [3960, 0.25]], 0.85)
save("package_alarm", high + [0.0] * int(0.05 * RATE) + high)
