"""Rebuild the mono team radio cues from audio-quips with Python and ffmpeg."""
from array import array
from math import exp, pi, sin, tanh
from pathlib import Path
from random import Random
import subprocess
import wave

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "game/art/sounds/pings"
RATE = 24000
OUT.mkdir(exist_ok=True)


def radio(source):
    # Keep a little room before consonants. Band-limit and compress before soft clipping.
    filters = ("highpass=f=350,lowpass=f=3500,lowpass=f=3650,"
               "equalizer=f=1850:width_type=o:w=1:g=4,"
               "acompressor=threshold=0.045:ratio=4:attack=4:release=90:makeup=3")
    raw = subprocess.check_output(["ffmpeg", "-v", "error", "-i", source, "-af", filters,
                                   "-ac", "1", "-ar", str(RATE), "-f", "f32le", "-"])
    voice = array("f", raw)
    active = [i for i, x in enumerate(voice) if abs(x) > 0.055]
    voice = voice[max(0, active[0] - 1800):active[-1] + 3000]
    gain = 0.32 / (sum(x*x for x in voice) / len(voice))**0.5
    noise = Random(42)
    samples = array("h")
    for i in range(len(voice) + 4800):
        t = i / RATE
        # A short, clean pitched tick followed by the radio opening and closing.
        tone = (sin(2*pi*1175*t) + 0.32*sin(2*pi*1760*t)) * min(1, t*300) * exp(-22*t)
        j = i - 3360
        hiss = 0.008 + 0.08 * exp(-abs(j+900)/340) + 0.06 * exp(-abs(j-len(voice))/390)
        speech = tanh(voice[j]*gain) if 0 <= j < len(voice) else 0
        samples.append(round(19000 * (speech + noise.uniform(-hiss, hiss) + 0.62*tone)))
    with wave.open(str(OUT / (source.stem + ".wav")), "wb") as dest:
        dest.setparams((1, 2, RATE, 0, "NONE", "NONE"))
        dest.writeframes(samples.tobytes())


if __name__ == "__main__":
    for clip in sorted((ROOT / "audio-quips").glob("*.mp3")):
        radio(clip)
