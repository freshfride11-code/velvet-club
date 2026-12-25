#!/usr/bin/env python3
"""Synthesize warm, licence-clean Velvet City outdoor audio.

All files are generated locally from oscillators and filtered
noise. No samples and no downloads. Loops are overlap-crossfaded
so AVAudioPlayer can wrap them with no click.
"""
from __future__ import annotations

import math
import wave
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "Velvet Club" / "AssetsAudio"
RATE = 22050
RNG = np.random.default_rng(20261225)


def write_wav(name: str, audio: np.ndarray, rate: int = RATE) -> None:
    audio = np.asarray(audio, dtype=np.float64)
    if audio.ndim == 1:
        audio = audio[:, None]
    peak = np.max(np.abs(audio))
    if peak > 1.0:
        audio = audio / peak
    pcm = np.clip(audio * 32767.0, -32767, 32767).astype(np.int16)
    path = OUT / name
    with wave.open(str(path), "wb") as wav:
        wav.setnchannels(pcm.shape[1])
        wav.setsampwidth(2)
        wav.setframerate(rate)
        wav.writeframes(pcm.tobytes())
    print(f"wrote {path.name:22} {pcm.shape[0] / rate:5.2f}s  "
          f"{pcm.shape[1]}ch  {path.stat().st_size / 1024:6.1f} KB")


def fade_edges(x: np.ndarray, attack: float, release: float,
               rate: int = RATE) -> np.ndarray:
    y = x.copy()
    a = max(1, int(attack * rate))
    r = max(1, int(release * rate))
    y[:a] *= np.linspace(0.0, 1.0, a)
    y[-r:] *= np.linspace(1.0, 0.0, r)
    return y


def one_pole_lp(x: np.ndarray, cutoff: float, rate: int = RATE) -> np.ndarray:
    alpha = math.exp(-2.0 * math.pi * cutoff / rate)
    y = np.empty_like(x)
    acc = 0.0
    for i, sample in enumerate(x):
        acc = (1.0 - alpha) * sample + alpha * acc
        y[i] = acc
    return y


def one_pole_hp(x: np.ndarray, cutoff: float, rate: int = RATE) -> np.ndarray:
    return x - one_pole_lp(x, cutoff, rate)


def steep_hp(x: np.ndarray, cutoff: float, rate: int = RATE) -> np.ndarray:
    y = x
    for _ in range(3):
        y = one_pole_hp(y, cutoff, rate)
    return y


def bandpass(x: np.ndarray, low: float, high: float,
             rate: int = RATE) -> np.ndarray:
    return one_pole_lp(one_pole_hp(x, low, rate), high, rate)


def pink_noise(n: int) -> np.ndarray:
    white = RNG.standard_normal(n)
    b = np.zeros(7)
    out = np.empty(n)
    for i, sample in enumerate(white):
        b[0] = 0.99886 * b[0] + sample * 0.0555179
        b[1] = 0.99332 * b[1] + sample * 0.0750759
        b[2] = 0.96900 * b[2] + sample * 0.1538520
        b[3] = 0.86650 * b[3] + sample * 0.3104856
        b[4] = 0.55000 * b[4] + sample * 0.5329522
        b[5] = -0.7616 * b[5] - sample * 0.0168980
        out[i] = (b[0] + b[1] + b[2] + b[3] + b[4] + b[5] + b[6]
                  + sample * 0.5362)
        b[6] = sample * 0.115926
    out -= out.mean()
    peak = np.max(np.abs(out))
    return out / peak if peak else out


def brown_noise(n: int) -> np.ndarray:
    white = RNG.standard_normal(n)
    brown = np.cumsum(white)
    brown = one_pole_hp(brown, 18.0)
    peak = np.max(np.abs(brown))
    return brown / peak if peak else brown


def slow_mod(n: int, hz: float, depth: float, phase: float = 0.0) -> np.ndarray:
    t = np.arange(n) / RATE
    return 1.0 - depth + depth * (0.5 + 0.5 * np.sin(2 * math.pi * hz * t + phase))


def seamless_loop(stereo: np.ndarray, fade_s: float = 0.7) -> np.ndarray:
    fade = int(fade_s * RATE)
    if stereo.ndim == 1:
        stereo = stereo[:, None]
    body = stereo[:-fade]
    tail = stereo[-fade:]
    t = np.linspace(0.0, 1.0, fade)[:, None]
    fade_in = np.sin(t * math.pi * 0.5)
    fade_out = np.cos(t * math.pi * 0.5)
    looped = body.copy()
    looped[:fade] = body[:fade] * fade_in + tail * fade_out
    # Nudge the wrap so the last sample meets the first.
    looped[-1] = looped[0]
    return looped


def normalize(x: np.ndarray, peak: float) -> np.ndarray:
    mag = np.max(np.abs(x))
    if mag < 1e-9:
        return x
    return x * (peak / mag)


def stereo_from_mono(left: np.ndarray, right: np.ndarray) -> np.ndarray:
    n = min(len(left), len(right))
    return np.stack([left[:n], right[:n]], axis=1)


def city_bed(seconds: float, night: bool) -> np.ndarray:
    fade = 0.75
    n = int((seconds + fade) * RATE)
    t = np.arange(n) / RATE

    def channel(seed_shift: int) -> np.ndarray:
        rng_state = RNG.bit_generator.state
        # Independent air, shared rumble later.
        air = bandpass(pink_noise(n), 900.0, 2800.0)
        # iPhone speakers roll off under ~200 Hz, so the
        # wash lives in the low mids instead of sub rumble.
        wash = bandpass(pink_noise(n), 160.0, 520.0 if night else 640.0)
        mid = bandpass(pink_noise(n), 280.0, 1100.0)
        tire = bandpass(pink_noise(n), 800.0, 2100.0)
        RNG.bit_generator.state = rng_state

        wash *= slow_mod(n, 0.07 + 0.01 * seed_shift, 0.28, seed_shift)
        mid *= slow_mod(n, 0.11, 0.22, 1.3 + seed_shift)
        tire *= slow_mod(n, 0.19, 0.35, 0.4 + seed_shift)
        air *= slow_mod(n, 0.05, 0.40, 2.1 + seed_shift)

        # Soft distant engine pulses, irregular and quiet.
        engines = np.zeros(n)
        hop = int((2.8 if night else 1.9) * RATE)
        cursor = int(0.4 * RATE)
        while cursor < n - hop:
            length = int(RNG.uniform(0.55, 1.15) * RATE)
            env = np.hanning(length)
            freq = RNG.uniform(72.0, 118.0)
            tt = np.arange(length) / RATE
            engines[cursor:cursor + length] += (
                0.045 * env * np.sin(2 * math.pi * freq * tt))
            cursor += int(RNG.uniform(1.6, 3.4) * RATE)

        if night:
            mix = (0.38 * wash + 0.36 * mid + 0.08 * tire
                   + 0.12 * air + engines * 0.7)
        else:
            mix = (0.32 * wash + 0.40 * mid + 0.14 * tire
                   + 0.10 * air + engines)
        mix = steep_hp(mix, 140.0)
        mix = one_pole_lp(mix, 2600.0 if night else 3000.0)
        return mix

    left = channel(0)
    right = channel(1)
    shared = 0.38 * (left + right)
    stereo = stereo_from_mono(0.62 * left + shared, 0.62 * right + shared)
    stereo = seamless_loop(stereo, fade)
    peak = 0.62 if night else 0.68
    return normalize(stereo, peak)


def club_loop(seconds: float = 8.0) -> np.ndarray:
    fade = 0.6
    n = int((seconds + fade) * RATE)
    t = np.arange(n) / RATE
    # Muffled four-on-the-floor: kick + warm bass, heavy low-pass.
    kick = np.zeros(n)
    bpm = 118.0
    beat = 60.0 / bpm
    for i, start in enumerate(np.arange(0.0, seconds + fade, beat)):
        idx = int(start * RATE)
        length = int(0.18 * RATE)
        if idx + length >= n:
            break
        tt = np.arange(length) / RATE
        env = np.exp(-tt * 18.0)
        freq = 118.0 * np.exp(-tt * 9.0) + 72.0
        phase = 2 * math.pi * np.cumsum(freq) / RATE
        kick[idx:idx + length] += env * np.sin(phase)
    bass = 0.18 * np.sin(2 * math.pi * 82.0 * t)
    bass += 0.12 * np.sin(2 * math.pi * 123.0 * t)
    bass += 0.06 * np.sin(2 * math.pi * 196.0 * t)
    hat = 0.03 * bandpass(pink_noise(n), 1800.0, 4200.0)
    hat *= (0.4 + 0.6 * (0.5 + 0.5 * np.sin(2 * math.pi * (bpm / 30.0) * t)))
    mix = one_pole_lp(0.85 * kick + bass + hat, 640.0)
    mix = steep_hp(mix, 70.0)
    mix = fade_edges(mix, 0.01, 0.01)
    stereo = stereo_from_mono(mix, mix * 0.98)
    return normalize(seamless_loop(stereo, fade), 0.70)


def murmur_loop(seconds: float, colour: str) -> np.ndarray:
    fade = 0.65
    n = int((seconds + fade) * RATE)
    t = np.arange(n) / RATE
    bed = bandpass(pink_noise(n), 220.0, 1400.0)
    # Speech-like grains: short formant bursts, never intelligible.
    grains = np.zeros(n)
    density = {"street": 18, "dining": 26, "stadium": 14, "plaza": 8}[colour]
    for _ in range(int(seconds * density)):
        start = int(RNG.uniform(0, n - 1))
        length = int(RNG.uniform(0.08, 0.28) * RATE)
        if start + length >= n:
            continue
        f1 = RNG.uniform(280.0, 520.0)
        f2 = RNG.uniform(780.0, 1400.0)
        tt = np.arange(length) / RATE
        env = np.hanning(length) * RNG.uniform(0.08, 0.18)
        grain = env * (
            0.7 * np.sin(2 * math.pi * f1 * tt)
            + 0.3 * np.sin(2 * math.pi * f2 * tt + 0.4))
        grain *= bandpass(RNG.standard_normal(length), 200.0, 1800.0) * 0.35 + 0.65
        grains[start:start + length] += grain
    air = 0.08 * bandpass(pink_noise(n), 600.0, 2200.0)
    if colour == "plaza":
        breeze = 0.22 * bandpass(pink_noise(n), 400.0, 1600.0)
        breeze *= slow_mod(n, 0.06, 0.45)
        mix = 0.35 * bed + 0.25 * grains + breeze + air
        mix = one_pole_lp(mix, 2100.0)
        peak = 0.42
    elif colour == "dining":
        mix = 0.40 * bed + 0.85 * grains + air
        mix *= slow_mod(n, 0.09, 0.18)
        mix = one_pole_lp(mix, 2300.0)
        peak = 0.50
    elif colour == "stadium":
        roar = bandpass(pink_noise(n), 160.0, 620.0)
        roar *= slow_mod(n, 0.13, 0.40)
        mix = 0.55 * roar + 0.35 * bed + 0.55 * grains
        mix = one_pole_lp(mix, 1800.0)
        peak = 0.52
    else:
        mix = 0.50 * bed + 0.70 * grains + air
        mix *= slow_mod(n, 0.08, 0.16)
        mix = one_pole_lp(mix, 2200.0)
        peak = 0.46
    mix = mix * (0.92 + 0.08 * np.sin(2 * math.pi * 0.03 * t))
    return normalize(seamless_loop(mix, fade), peak)


def boulevard_flow(seconds: float = 10.0) -> np.ndarray:
    fade = 0.7
    n = int((seconds + fade) * RATE)
    wash = bandpass(pink_noise(n), 180.0, 680.0)
    tires = bandpass(pink_noise(n), 420.0, 1700.0)
    wash *= slow_mod(n, 0.15, 0.32)
    tires *= slow_mod(n, 0.23, 0.40, 0.8)
    mix = steep_hp(0.52 * wash + 0.48 * tires, 150.0)
    mix = one_pole_lp(mix, 2300.0)
    return normalize(seamless_loop(mix, fade), 0.50)


def horn(near: bool, variant: int) -> np.ndarray:
    duration = 0.62 if near else 0.78
    n = int(duration * RATE)
    t = np.arange(n) / RATE
    # Dual-tone car horn, slightly detuned per variant.
    f1 = 392.0 + 8.0 * variant
    f2 = 494.0 + 11.0 * variant
    tone = (
        0.62 * np.sin(2 * math.pi * f1 * t)
        + 0.48 * np.sin(2 * math.pi * f2 * t)
        + 0.16 * np.sin(2 * math.pi * f1 * 2 * t)
        + 0.12 * np.sin(2 * math.pi * f2 * 2 * t)
        + 0.05 * np.sin(2 * math.pi * f1 * 3 * t)
    )
    env = np.zeros(n)
    # Two warm pulses, like a real tap on the horn.
    pulses = [(0.02, 0.20), (0.28, 0.22)] if near else [(0.04, 0.34)]
    for start, length in pulses:
        a = int(start * RATE)
        b = min(n, int((start + length) * RATE))
        span = b - a
        if span <= 8:
            continue
        attack = max(2, int(0.018 * RATE))
        release = max(2, int(0.070 * RATE))
        pulse = np.ones(span)
        pulse[:attack] = np.linspace(0.0, 1.0, attack)
        pulse[-release:] = np.linspace(1.0, 0.0, release)
        env[a:b] = np.maximum(env[a:b], pulse)
    body = tone * env
    # Soft cabinet resonance, then gentle saturation.
    body = one_pole_lp(body, 1800.0 if near else 780.0)
    body = np.tanh(body * (1.15 if near else 0.9))
    if not near:
        # Cheap outdoor tail so distant horns sit in the city, not in-ear.
        tail = np.zeros(n)
        delay = int(0.045 * RATE)
        tail[delay:] = body[:-delay] * 0.28
        body = one_pole_lp(body + tail, 700.0)
    body = fade_edges(body, 0.008, 0.05)
    peak = 0.78 if near else 0.42
    return normalize(body, peak)


def car_pass(near: bool) -> np.ndarray:
    duration = 2.15 if near else 2.55
    n = int(duration * RATE)
    t = np.arange(n) / RATE
    # Doppler-ish engine: approach slightly sharp, recede flatter.
    centre = 0.48 * duration
    doppler = 1.0 + 0.07 * np.tanh((centre - t) * 3.2)
    freq = (96.0 if near else 78.0) * doppler
    phase = 2 * math.pi * np.cumsum(freq) / RATE
    engine = 0.28 * np.sin(phase) + 0.16 * np.sin(2 * phase)
    tires = bandpass(pink_noise(n), 320.0, 1800.0 if near else 1000.0)
    # Whoosh envelope peaking as the car draws alongside.
    env = np.exp(-0.5 * ((t - centre) / (0.38 if near else 0.52)) ** 2)
    env *= np.linspace(0.55, 1.0, n) * np.linspace(1.0, 0.45, n) ** 0.4
    mix = (engine * (0.55 if near else 0.40) + tires * (0.70 if near else 0.50)) * env
    mix = steep_hp(mix, 140.0)
    mix = one_pole_lp(mix, 2400.0 if near else 1100.0)
    mix = fade_edges(mix, 0.04, 0.12)
    return normalize(mix, 0.70 if near else 0.38)


def footstep(variant: int) -> np.ndarray:
    n = int(0.16 * RATE)
    t = np.arange(n) / RATE
    thump = np.sin(2 * math.pi * (168.0 + 12 * variant) * t) * np.exp(-t * 36.0)
    grit = bandpass(RNG.standard_normal(n), 500.0, 2100.0) * np.exp(-t * 40.0)
    mix = 0.42 * thump + 0.28 * grit
    mix = one_pole_lp(mix, 1800.0)
    mix = fade_edges(mix, 0.003, 0.04)
    return normalize(mix, 0.38)


def stadium_cheer() -> np.ndarray:
    n = int(1.55 * RATE)
    t = np.arange(n) / RATE
    roar = bandpass(pink_noise(n), 180.0, 1200.0)
    swell = np.sin(np.clip(t / 1.55, 0, 1) * math.pi) ** 1.15
    voices = np.zeros(n)
    for _ in range(18):
        start = int(RNG.uniform(0.15, 0.9) * RATE)
        length = int(RNG.uniform(0.18, 0.45) * RATE)
        if start + length >= n:
            continue
        tt = np.arange(length) / RATE
        f = RNG.uniform(320.0, 680.0)
        voices[start:start + length] += (
            np.hanning(length) * 0.12 * np.sin(2 * math.pi * f * tt))
    mix = one_pole_lp((0.7 * roar + voices) * swell, 1400.0)
    mix = fade_edges(mix, 0.04, 0.18)
    return normalize(mix, 0.48)


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    write_wav("city-day.wav", city_bed(12.0, night=False))
    write_wav("city-night.wav", city_bed(12.0, night=True))
    write_wav("club-muffled.wav", club_loop(8.0))
    write_wav("street-murmur.wav", murmur_loop(10.0, "street"))
    write_wav("dining-patio.wav", murmur_loop(10.0, "dining"))
    write_wav("plaza-air.wav", murmur_loop(10.0, "plaza"))
    write_wav("stadium-crowd.wav", murmur_loop(10.0, "stadium"))
    write_wav("boulevard-flow.wav", boulevard_flow(10.0))
    write_wav("car-honk.wav", horn(near=True, variant=0))
    write_wav("car-honk-b.wav", horn(near=True, variant=1))
    write_wav("car-honk-far.wav", horn(near=False, variant=0))
    write_wav("car-pass.wav", car_pass(near=True))
    write_wav("car-pass-far.wav", car_pass(near=False))
    write_wav("footstep.wav", footstep(0))
    write_wav("footstep-b.wav", footstep(1))
    write_wav("stadium-cheer.wav", stadium_cheer())


if __name__ == "__main__":
    main()
