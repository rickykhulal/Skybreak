"""Render original Skybreak PCM sound effects and two phase-matched music stems.

All oscillators, envelopes, notes and filters in this file are original. No sample
packs, downloads, recordings, network services or external synthesizers are used.
"""
from pathlib import Path
import wave

import numpy as np

ROOT = Path(__file__).resolve().parents[1] / "game" / "audio"
RATE = 24000
TAU = 2 * np.pi
RNG = np.random.default_rng(2044)


def timeline(seconds):
    return np.arange(round(RATE * seconds)) / RATE


def tone(t, hz, phase=0):
    return np.sin(TAU * hz * t + phase)


def glide(t, start, end, decay):
    return np.sin(TAU * (t * end + (start - end) * decay * (1 - np.exp(-t / decay))))


def noise(t, low, high):
    # Filter a periodic block of white noise in the frequency domain. The two
    # endpoints remain continuous when Godot repeats the block.
    freq = np.fft.rfftfreq(t.size, 1 / RATE)
    band = (1 - np.exp(-(freq / low) ** 4)) * np.exp(-(freq / high) ** 2)
    signal = np.fft.irfft(np.fft.rfft(RNG.normal(size=t.size)) * band, t.size)
    return signal / max(1e-9, signal.std())


def contour(t, attack, release):
    return np.minimum(1, t / attack) * np.minimum(1, (t[-1] - t) / release)


def hit(t, decay, attack=0.003):
    return contour(t, attack, 0.02) * np.exp(-t / decay)


def mix(output, time, data):
    # Wrap tails at loop boundaries for reverb and syncopated pickups.
    start = int(round(time * RATE)) % output.shape[0]
    length = min(len(data), len(output) - start)
    output[start:start + length] += data[:length]
    if length < len(data):
        output[:len(data) - length] += data[length:]


def pan(x, amount=0.50):
    return np.column_stack([x * np.sqrt(1 - amount), x * np.sqrt(amount)])


def master(name, data, drive=1.1):
    data = data - np.mean(data, axis=0)
    data = np.tanh(data * drive / max(np.abs(data).max(), 1e-9))
    data *= 0.85 / np.abs(data).max()
    assert np.isfinite(data).all() and np.std(data) > 0.01
    pcm = np.round(np.clip(data, -1, 1) * 32767).astype("<i2")
    with wave.open(str(ROOT / f"{name}.wav"), "wb") as f:
        f.setnchannels(1 if data.ndim == 1 else data.shape[1])
        f.setsampwidth(2)
        f.setframerate(RATE)
        f.writeframes(pcm.tobytes())
    print(f"{name:12} {len(data)/RATE:6.2f}s   RMS {np.std(data):.3f}   Boundary {np.max(np.abs(data[0]-data[-1])):.3f}")


def flight():
    t = timeline(5)
    growl = 0.75 * noise(t, 26, 140) + 0.44 * noise(t, 155, 530)
    turbine = (0.31 * tone(t, 83, 0.15 * tone(t, 2)) + 0.12 * tone(t, 168.4)
               + 0.08 * tone(t, 453.6, 0.6 * tone(t, 0.6)) + 0.05 * tone(t, 911.4))
    pressure = 0.26 * noise(t, 550, 2350) + 0.13 * noise(t, 2200, 7300)
    engine = (growl + pressure) * (1 + 0.07 * tone(t, 0.6) + 0.05 * tone(t, 27)) + turbine
    master("engine", engine, 1.8)
    wind = noise(t, 60, 380) * (1 + 0.20 * tone(t, 0.4) + 0.15 * tone(t, 1.2))
    master("wind", pan(wind) + np.column_stack([0.27 * noise(t, 350, 3400) for _ in range(2)]))
    cabin = noise(t, 42, 200) * 0.76 + tone(t, 109) * 0.39 + 0.09 * tone(t, 436)
    cabin += noise(t, 390, 1690) * 0.27 + 0.04 * tone(t, 1600, 0.6 * tone(t, 0.4))
    master("cockpit", cabin, 1.4)
    exhaust = noise(t, 45, 195) * 0.74 + 0.5 * noise(t, 235, 1800)
    master("exhaust", exhaust * (1 + 0.16 * tone(t, 17.4)), 2.1)


def cues():
    t = timeline(0.18)
    snap = 0.72 * noise(t, 240, 6200) * hit(t, 0.022, 0.0007)
    body = (glide(t, 360, 62, 0.013) + noise(t, 95, 580) * 0.7) * hit(t, 0.046, 0.001)
    master("gun", snap + body, 2.4)
    t = timeline(1.35)
    launch = (0.6 * noise(t, 60, 670) + 0.46 * noise(t, 690, 5600)) * hit(t, 0.33, 0.05)
    launch += 0.54 * hit(t, 0.39, 0.12) * glide(t, 1050, 103, 0.24)
    master("launch", launch, 1.7)
    t = timeline(2.6)
    impact = (glide(t, 130, 32, 0.1) * 0.87 + noise(t, 39, 160)) * hit(t, 0.56)
    debris = noise(t, 180, 2800) * hit(t, 0.28) * (0.62 + 0.3 * tone(t, 19))
    sonic = (impact + debris) * (1 + np.exp(-((t - 0.17) / 0.08) ** 2))
    master("burst", sonic + np.roll(sonic, int(0.21 * RATE)) * 0.25, 2.3)
    t = timeline(0.8)
    flare = noise(t, 2000, 7400) * hit(t, 0.19) + 0.77 * glide(t, 1250, 300, 0.016) * hit(t, 0.06)
    master("flare", flare + 0.65 * np.roll(flare, int(0.12 * RATE)))
    t = timeline(0.54)
    gate = np.exp(-((t - 0.07) / 0.047) ** 4) + 0.85 * np.exp(-((t - 0.25) / 0.04) ** 4)
    master("alarm", gate * (tone(t, 760) + 0.32 * tone(t, 1520)))
    t = timeline(0.23)
    master("lock", contour(t, 0.009, 0.04) * (tone(t, 1100) + 0.24 * tone(t, 1650)))
    t = timeline(0.10)
    master("click", (tone(t, 830.61) + tone(t, 1244.5) * 0.32) * hit(t, 0.018))
    t = timeline(0.46)
    master("radio", noise(t, 640, 4780) * hit(t, 0.097, 0.003) * 0.5 +
           tone(t, 1290) * np.exp(-((t - 0.092) / 0.023) ** 4) * 0.32)
    for outcome, chord in (("win", (50, 57, 62, 64, 69)), ("fail", (53, 52, 48, 45, 38))):
        track = np.zeros(len(timeline(2.6)))
        t = timeline(1.6)
        for i, note in enumerate(chord):
            freq = midi(note)
            bell = (tone(t, freq) + 0.31 * tone(t, freq * 2.003) + 0.08 * tone(t, freq * 4.17))
            mix(track, 0.18 * i, bell * hit(t, 0.42, 0.02))
        master(outcome, track)


def midi(key):
    return 440 * 2 ** ((key - 69) / 12)


def score():
    # 16 bars at 112.5 BPM. A D minor / F major progression with extensions,
    # octave pedals and a quarter-note pickup at the end of every fourth bar.
    beat = 8 / 15
    pad = np.zeros((round(64 * beat * RATE), 2))
    pulse = np.zeros_like(pad)
    harmony = [
        (38, 45, 53, 60, 64), (38, 45, 53, 60, 65),
        (34, 41, 50, 57, 62), (34, 41, 50, 57, 60),
        (41, 48, 53, 57, 64), (40, 48, 53, 57, 60),
        (36, 43, 52, 55, 62), (36, 43, 48, 55, 64),
        (38, 45, 53, 60, 65), (38, 45, 53, 57, 64),
        (34, 41, 50, 60, 65), (34, 41, 50, 57, 62),
        (31, 38, 50, 58, 65), (31, 38, 53, 58, 62),
        (36, 43, 52, 55, 62), (33, 40, 52, 57, 64),
    ]
    for b, chord in enumerate(harmony):
        start = 4 * b * beat
        t = timeline(beat * 6)
        for i, note in enumerate(chord):
            f = midi(note)
            layer = (tone(t, f) + 0.46 * tone(t, f * 1.002) + 0.20 * tone(t, f * 2.001)
                     + 0.09 * tone(t, f * 2.994 + 0.03, 0.4 * tone(t, 0.33)))
            shape = np.sin(np.pi * t / (beat * 6)) ** 1.3
            mix(pad, start - beat, pan(shape * layer * (0.8 if i < 2 else 0.42), (0.45, 0.58, 0.28, 0.72, 0.38)[i]))
        for j in (0, 1.5, 2.5, 3.75):
            f = midi(chord[(4, 3, 2, 3)[int(j)]] + 12)
            t = timeline(beat * 3.8)
            signal = (tone(t, f, 0.4 * np.exp(-9 * t) * tone(t, f * 2.001)) + 0.12 * tone(t, f * 2))
            signal *= hit(t, 0.58, 0.023) * (0.52 if j == 0 else 0.26)
            mix(pad, start + beat * j, pan(signal, 0.3 if j < 2 else 0.7))
        for j in range(8):
            t = timeline(beat * 0.95)
            f = midi(chord[(0, 1, 2, 1, 0, 3, 2, 1)[j]])
            staccato = sum(tone(t, f * h) / h for h in range(1, 8))
            mix(pulse, start + beat * j / 2, pan(staccato * hit(t, 0.12, 0.016) * 0.80, 0.58 if j % 2 else 0.42))
            t = timeline(0.092)
            hat = noise(t, 4200, 8100) * hit(t, 0.025) * (0.12 if j % 2 else 0.07)
            mix(pulse, start + beat * j / 2, pan(hat, 0.72 if j % 2 else 0.3))
        for j in ((0, 1.5, 2, 3.5) if b % 2 else (0, 0.75, 2.5)):
            t = timeline(0.68)
            drum = glide(t, 134, 46, 0.036) * hit(t, 0.16) + noise(t, 120, 690) * hit(t, 0.039) * 0.34
            mix(pulse, start + beat * j, pan(drum * 1.45))
        for j in ((1, 3, 3.75) if b % 4 == 3 else (1, 3)):
            t = timeline(0.44)
            crack = (0.32 * noise(t, 400, 4400) + glide(t, 283, 149, 0.02) * 0.36) * hit(t, 0.085)
            mix(pulse, start + beat * j, pan(crack))
    # Short reflections widen the two layers without changing their length.
    for track, name in ((pad, "horizon"), (pulse, "pursuit")):
        for delay, gain in ((0.068, 0.10), (0.153, 0.09), (beat * 0.75, 0.16), (beat * 1.5, 0.08)):
            track += np.roll(track[:, ::-1], int(delay * RATE), axis=0) * gain
        master(name, track, 1.25)


if __name__ == "__main__":
    ROOT.mkdir(parents=True, exist_ok=True)
    flight()
    cues()
    score()
