"""Build original biome foley, spatial environmental cues, crystalline creature voices,
and seamless biome ambient beds across ALL 6 combat biomes + Town:

  - The Pale Gorge (Shattered Glacier): 5-take combat foley + chasm ambience + frost_hound voice
  - The Drowned Causeway (Flooded Sea-Fort): 5-take combat foley + Rotten Sea Captain Boss foley & voice + sea-fort ambience
  - The Briarwood (Wilderness): forest creature foley + woodland ambience
  - The Hollow Beneath (Caves): ocular/demon foley + cavern drip/stone ambience
  - Black Sanctuary (Volcanic Cathedral): caldera/ram/salamander foley + magma/obsidian ambience
  - The Blood Pit (Arena): iron chain/horn/brazier foley + pit ambience
  - Hearthstead (Town): gentle warm open-air breeze bed

    python tools/build_biome_audio.py
    python tools/build_biome_audio.py --mosaic   # also build .runtime/biome-audio/audition.wav

Reuses the studio's modal/turbulence synthesis primitives, mastering stage, and
48 kHz mono Ogg Vorbis q6 encoder from `tools/forge_combat_foley.py`. No samples.
"""
from __future__ import annotations

import argparse
import concurrent.futures
import hashlib
import json
import os
import tempfile
import wave
from pathlib import Path

import numpy as np
import scipy
from scipy import signal

from forge_combat_foley import (
    BODIES,
    SR,
    TAU,
    Bed,
    clock,
    command,
    encode_and_measure,
    envelope,
    master,
    unit,
)

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets/audio/sfx/biome"
VOICE_ROOT = ROOT / "assets/audio/voice"
VOICE_OUT = VOICE_ROOT / "frost_hound"
RIME_VOICE_OUT = VOICE_ROOT / "rime_sapling"
CAPTAIN_VOICE_OUT = VOICE_ROOT / "sea_captain"
AMB_OUT = ROOT / "assets/audio/sfx/ambient"
QA = ROOT / ".runtime/biome-audio"

# Extended physical modal bodies for iron, chain, ice, crystal, chitin, timber, and obsidian.
BIOME_BODIES = {
    **BODIES,
    "anchor": (
        (1.0, 1.0, 1.0), (1.012, 0.64, 0.90), (2.19, 0.56, 0.72),
        (3.41, 0.44, 0.58), (4.86, 0.30, 0.44), (6.92, 0.18, 0.32),
    ),
    "chain": (
        (1.0, 0.85, 0.72), (1.63, 1.0, 0.90), (2.54, 0.68, 0.65),
        (3.89, 0.52, 0.48), (5.74, 0.34, 0.35),
    ),
    "ice_mass": (
        (1.0, 1.0, 1.0), (1.44, 0.76, 0.78), (2.71, 0.58, 0.62),
        (4.15, 0.42, 0.50), (6.28, 0.28, 0.38), (9.10, 0.16, 0.26),
    ),
    "crystal": (
        (1.0, 1.0, 1.0), (1.58, 0.74, 0.88), (2.37, 0.62, 0.74),
        (3.42, 0.45, 0.60), (4.93, 0.28, 0.45),
    ),
    "chitin": (
        (1.0, 0.92, 0.60), (2.14, 1.0, 0.82), (3.62, 0.55, 0.58), (5.95, 0.30, 0.38),
    ),
    "carapace": (
        (1.0, 1.0, 0.88), (1.42, 0.86, 0.94), (2.24, 0.72, 0.76),
        (3.18, 0.48, 0.56), (4.65, 0.28, 0.40), (6.30, 0.14, 0.26),
    ),
    "timber": (
        (1.0, 1.0, 0.85), (1.82, 0.62, 0.62), (2.94, 0.38, 0.46),
        (4.35, 0.22, 0.32),
    ),
    "obsidian": (
        (1.0, 1.0, 0.95), (1.71, 0.72, 0.84), (2.88, 0.55, 0.68),
        (4.42, 0.36, 0.50), (6.75, 0.18, 0.34),
    ),
    "bell": (
        (1.0, 1.0, 1.0), (1.19, 0.78, 0.92), (2.0, 0.64, 0.80),
        (2.76, 0.44, 0.62), (3.98, 0.28, 0.46),
    ),
    "naval_mine": (
        (1.0, 1.0, 1.0), (1.028, 0.72, 0.92), (1.56, 0.64, 0.80),
        (2.29, 0.52, 0.66), (3.18, 0.38, 0.50), (4.46, 0.24, 0.36), (6.12, 0.14, 0.24),
    ),
    "gold_coin": (
        (1.0, 0.88, 1.0), (2.08, 1.0, 0.92), (3.44, 0.72, 0.78),
        (5.12, 0.46, 0.62), (7.18, 0.22, 0.44),
    ),
    "prism": (
        (1.0, 1.0, 1.0), (1.502, 0.82, 0.94), (2.008, 0.74, 0.88),
        (3.015, 0.56, 0.76), (4.52, 0.34, 0.62), (6.04, 0.18, 0.48),
    ),
    "granite": (
        (1.0, 1.0, 0.85), (1.46, 0.78, 0.66), (2.28, 0.62, 0.54),
        (3.55, 0.42, 0.40), (5.30, 0.24, 0.28),
    ),
}


class BiomeBed(Bed):
    """Extended performance buffer with nautical, corrosive, glacial, cavern, and volcanic gestures."""

    def __init__(self, seed: int, seconds: float = 3.2):
        self.r = np.random.default_rng(seed)
        self.x = np.zeros(round(SR * seconds))

    def hit(self, at, material, hz, tau, amp, *, bend=.03, max_dur=.85):
        t = clock(min(max_dur, tau * 6.5))
        out = np.zeros_like(t)
        for ratio, amount, damping in BIOME_BODIES[material]:
            f = hz * ratio * self.r.uniform(.984, 1.016)
            if f > SR * .45:
                continue
            phase = TAU * f * (t + bend * .014 * (-np.expm1(-t / .014)))
            out += amount * self.r.uniform(.80, 1.08) * np.sin(phase) * np.exp(-t / (tau * damping))
        self.add(at, amp * out * (-np.expm1(-t / .00048)) * np.minimum(1, (t[-1] - t) / .008))

    def sub_drop(self, at: float, dur: float, f0: float, f1: float, amp: float, *, bend_tau: float = 0.045):
        t = clock(dur)
        freq = f1 + (f0 - f1) * np.exp(-t / bend_tau)
        phase = TAU * np.cumsum(freq) / SR
        body = np.sin(phase) + 0.28 * np.sin(2.0 * phase + 0.4)
        env = (-np.expm1(-t / 0.0018)) * np.exp(-t / (dur * 0.32)) * np.minimum(1.0, (t[-1] - t) / 0.012)
        self.add(at, amp * body * env)

    def splash(self, at: float, dur: float, bubbles: int, lo_hz: float, hi_hz: float,
               amp: float, *, spray_amp: float = 0.55):
        self.rub(at, dur * 0.88, (lo_hz, hi_hz * 0.72, lo_hz * 1.1), amp * spray_amp,
                 apex=0.14, width=2.2, rough=125)
        for p in np.sort(self.r.random(bubbles)):
            hz = self.r.uniform(lo_hz * 1.1, hi_hz) * (0.72 + 0.48 * p)
            t = clock(self.r.uniform(0.014, 0.052))
            chirp = self.r.uniform(0.22, 0.75)
            phase = TAU * hz * (t + chirp * t * t / max(t[-1], 1e-4))
            pop = np.sin(phase) + 0.26 * self.band(len(t), max(80.0, hz * 0.6), min(SR * 0.44, hz * 2.1))
            win = np.maximum(0.0, np.sin(np.pi * (t / max(t[-1], 1e-4)))) ** 1.25
            decay = np.exp(-t / (0.010 + 0.010 * p))
            self.add(at + p * dur * 0.84, amp * 0.40 * pop * win * decay * (1.0 - 0.52 * p))

    def foghorn(self, at: float, dur: float, hz: float, amp: float):
        t = clock(dur)
        pitch_curve = 1.0 - 0.055 * np.exp(-t / 0.14) - 0.042 * np.maximum(0.0, (t / dur - 0.72) / 0.28) ** 2
        vib = 1.0 + 0.0045 * np.sin(TAU * 3.1 * t)
        f1 = hz * pitch_curve * vib
        f2 = hz * 1.0085 * pitch_curve * (1.0 - 0.003 * np.sin(TAU * 2.3 * t))
        p1 = TAU * np.cumsum(f1) / SR
        p2 = TAU * np.cumsum(f2) / SR
        horn = np.zeros_like(t)
        for h, w in ((1, 1.0), (2, 0.78), (3, 0.62), (4, 0.40), (5, 0.24), (6, 0.14), (7, 0.08)):
            horn += w * (np.sin(h * p1) + 0.65 * np.sin(h * p2 + h * 0.35))
        horn += 0.34 * np.sin(0.5 * p1)
        sos = signal.butter(2, [max(45.0, hz * 0.65), min(1450.0, hz * 11.0)], 'bandpass', fs=SR, output='sos')
        horn = unit(signal.sosfilt(sos, horn))
        steam = self.band(len(t), hz * 1.8, hz * 12.0)
        env = envelope(t, [(0.0, 0.0), (0.14, 0.78), (0.42, 1.0), (0.76, 0.84), (0.92, 0.35), (1.0, 0.0)])
        self.add(at, amp * (0.86 * horn + 0.22 * steam) * env)

    def whistle_sweep(self, at: float, dur: float, f0: float, f_peak: float, f1: float,
                      amp: float, *, apex: float = 0.38):
        t = clock(dur)
        frac = t / max(t[-1], 1e-4)
        freq = np.where(
            frac <= apex,
            f0 * (f_peak / f0) ** (frac / max(apex, 1e-4)),
            f_peak * (f1 / f_peak) ** ((frac - apex) / max(1.0 - apex, 1e-4)),
        )
        phase = TAU * np.cumsum(freq) / SR
        hiss = self.band(len(t), min(f0, f1) * 0.65, min(SR * 0.44, f_peak * 1.9))
        tone = (np.sin(phase) + 0.42 * np.sin(1.498 * phase + 0.7) + 0.22 * np.sin(2.01 * phase))
        mod = 0.58 + 0.42 * np.clip(self.band(len(t), 18.0, 140.0), -1.0, 1.0)
        env = envelope(t, [(0.0, 0.0), (apex * 0.75, 0.85), (apex, 1.0), (0.82, 0.46), (1.0, 0.0)])
        b_hp, a_hp = signal.butter(2, max(220.0, min(f0, f1) * 0.5), 'highpass', fs=SR)
        out = signal.lfilter(b_hp, a_hp, (0.58 * tone * mod + 0.55 * hiss))
        self.add(at, amp * unit(out) * env)

    def shard_cascade(self, at: float, span: float, count: int, lo_hz: float, hi_hz: float,
                      amp: float, *, bounces: int = 3):
        for i in range(count):
            t0 = at + (0.0 if i == 0 else self.r.uniform(0.008, span))
            hz = self.r.uniform(lo_hz, hi_hz)
            gap = self.r.uniform(0.032, 0.088)
            base_amp = amp * self.r.uniform(0.32, 1.0) * (1.0 - 0.35 * (t0 - at) / max(span, 1e-4))
            for n in range(self.r.integers(max(1, bounces - 1), bounces + 1)):
                tau = self.r.uniform(0.022, 0.055) * (0.78 ** n)
                self.hit(t0, "crystal", hz, tau, base_amp * (0.58 ** n), bend=0.005, max_dur=0.28)
                self.grain(t0, 0.0055, min(SR * 0.40, hz * 0.9), min(SR * 0.44, hz * 2.4),
                           base_amp * 0.52 * (0.58 ** n))
                t0 += gap * (0.64 ** n)

    def muffle(self, cutoff_hz: float, order: int = 2) -> None:
        """Warm low-pass distance/air absorption filter for varied muffled takes."""
        sos = signal.butter(order, min(cutoff_hz, SR * 0.44), "lowpass", fs=SR, output="sos")
        self.x = signal.sosfilt(sos, self.x)

    def early_echo(self, delays_s: tuple[float, ...], gains: tuple[float, ...], cutoff_hz: float = 3400.0) -> None:
        """Subtle damped canyon/cavern reflections baked into spatial takes."""
        wet = np.zeros_like(self.x)
        sos = signal.butter(2, min(cutoff_hz, SR * 0.44), "lowpass", fs=SR, output="sos")
        damped = signal.sosfilt(sos, self.x)
        n = len(self.x)
        for dt, g in zip(delays_s, gains):
            shift = int(round(dt * SR))
            if 0 < shift < n:
                wet[shift:] += damped[: n - shift] * g
        self.x = self.x + wet

    def brine_roar(self, at: float, dur: float, f_points: list[tuple[float, float]],
                   formants_start: list[tuple[float, float, float]],
                   formants_end: list[tuple[float, float, float]],
                   amp: float, *, gurgle_hz: float = 24.0, gurgle_depth: float = 0.30,
                   bubbles: int = 12, fry: float = 0.38,
                   env_points: list[tuple[float, float]] | None = None) -> None:
        """Brine-soaked undead guttural vocalization with vocal fry and watery gurgle resonance."""
        t = clock(dur)
        frac = t / max(t[-1], 1e-4)
        p_t, p_hz = np.asarray(f_points, dtype=float).T
        f = np.interp(frac, p_t, p_hz)
        excitation = np.zeros_like(t)
        j = 0
        pulse = 0
        while j < len(t):
            fry_gain = (1.0 + fry) if (pulse % 2 == 0) else (1.0 - fry * 0.65)
            excitation[j] = self.r.uniform(0.54, 1.22) * fry_gain
            j += max(1, round(SR / max(24.0, float(f[j])) * self.r.uniform(0.84, 1.16)))
            pulse += 1
        glottis = signal.lfilter([1.0], [1.0, -0.962], excitation)
        source = unit(glottis - np.mean(glottis)) + 0.56 * self.band(len(t), 110.0, 2900.0)
        out_a = np.zeros_like(t)
        for hz, weight, q in formants_start:
            b_i, a_i = signal.iirpeak(min(SR * 0.44, hz), q, fs=SR)
            out_a += weight * unit(signal.lfilter(b_i, a_i, source))
        out_b = np.zeros_like(t)
        for hz, weight, q in formants_end:
            b_i, a_i = signal.iirpeak(min(SR * 0.44, hz), q, fs=SR)
            out_b += weight * unit(signal.lfilter(b_i, a_i, source))
        # Smooth formant trajectory from opening roar to closing collapse
        morph = 0.5 - 0.5 * np.cos(np.pi * frac)
        voice = (1.0 - morph) * out_a + morph * out_b
        # Uneven wet-lung watery gurgle modulation
        g_rate = gurgle_hz * (0.84 + 0.32 * np.sin(TAU * 2.1 * t + self.r.uniform(0.0, TAU)))
        g_mod = 1.0 - gurgle_depth * (0.5 + 0.5 * np.sin(TAU * np.cumsum(g_rate) / SR))
        pts = env_points if env_points is not None else [
            (0.0, 0.0), (0.09, 0.92), (0.34, 1.0), (0.76, 0.62), (1.0, 0.0)
        ]
        env = envelope(t, pts)
        self.add(at, amp * unit(voice) * g_mod * env)
        # Embedded throat/brine bubble resonances inside the vocalization
        for p in np.sort(self.r.random(bubbles)):
            t_b = at + p * dur * 0.86
            bt = clock(self.r.uniform(0.016, 0.044))
            hz = self.r.uniform(240.0, 1020.0) * (1.12 - 0.34 * p)
            chirp = self.r.uniform(0.28, 0.68)
            ph = TAU * hz * (bt + chirp * bt * bt / max(bt[-1], 1e-4))
            pop = np.sin(ph) * (np.maximum(0.0, np.sin(np.pi * bt / max(bt[-1], 1e-4))) ** 1.2) * np.exp(-bt / 0.014)
            self.add(t_b, amp * 0.22 * pop * (0.55 + 0.45 * np.sin(np.pi * p)))

    def formant_voice(self, at: float, dur: float, f_points: list[tuple[float, float]],
                      formants_start: list[tuple[float, float, float]],
                      formants_end: list[tuple[float, float, float]],
                      amp: float, *, breath: float = 0.55, fry: float = 0.25,
                      trem_hz: float = 0.0, trem_depth: float = 0.0,
                      tone_mix: float = 0.0, tone_ratios: tuple[float, ...] = (1.0,),
                      env_points: list[tuple[float, float]] | None = None) -> None:
        """Versatile creature/boss vocal tract with optional vocal fry, tremolo, breath, and harmonic choir."""
        t = clock(dur)
        frac = t / max(t[-1], 1e-4)
        p_t, p_hz = np.asarray(f_points, dtype=float).T
        f = np.interp(frac, p_t, p_hz)
        excitation = np.zeros_like(t)
        j = 0
        pulse = 0
        while j < len(t):
            fry_gain = (1.0 + fry) if (pulse % 2 == 0) else (1.0 - fry * 0.65)
            excitation[j] = self.r.uniform(0.58, 1.18) * fry_gain
            j += max(1, round(SR / max(22.0, float(f[j])) * self.r.uniform(0.86, 1.14)))
            pulse += 1
        glottis = signal.lfilter([1.0], [1.0, -0.958], excitation)
        source = unit(glottis - np.mean(glottis))
        if tone_mix > 0.0:
            ph = TAU * np.cumsum(f) / SR
            choir = np.zeros_like(t)
            for idx, ratio in enumerate(tone_ratios):
                choir += (0.85 ** idx) * np.sin(ph * ratio + idx * 0.7)
            source = (1.0 - tone_mix) * source + tone_mix * unit(choir)
        source = source + breath * self.band(len(t), 120.0, 3200.0)
        out_a = np.zeros_like(t)
        for hz, weight, q in formants_start:
            b_i, a_i = signal.iirpeak(min(SR * 0.44, max(35.0, hz)), q, fs=SR)
            out_a += weight * unit(signal.lfilter(b_i, a_i, source))
        out_b = np.zeros_like(t)
        for hz, weight, q in formants_end:
            b_i, a_i = signal.iirpeak(min(SR * 0.44, max(35.0, hz)), q, fs=SR)
            out_b += weight * unit(signal.lfilter(b_i, a_i, source))
        morph = 0.5 - 0.5 * np.cos(np.pi * frac)
        voice = (1.0 - morph) * out_a + morph * out_b
        mod = np.ones_like(t)
        if trem_hz > 0.0 and trem_depth > 0.0:
            tr = trem_hz * (0.88 + 0.24 * np.sin(TAU * 1.7 * t + self.r.uniform(0.0, TAU)))
            mod = 1.0 - trem_depth * (0.5 + 0.5 * np.sin(TAU * np.cumsum(tr) / SR))
        pts = env_points if env_points is not None else [
            (0.0, 0.0), (0.10, 0.90), (0.36, 1.0), (0.76, 0.60), (1.0, 0.0)
        ]
        self.add(at, amp * unit(voice) * mod * envelope(t, pts))


# =============================================================================
# 1. DROWNED CAUSEWAY (5 takes per combat cue + 3 environmental cues)
# =============================================================================

def anchor_slam(b: BiomeBed, k: int) -> None:
    i = k % 3
    b.sub_drop(0.0, (0.46, 0.54, 0.40)[i], (108, 92, 124)[i], (36, 32, 41)[i], 0.95)
    b.hit(0.0, "rock", (118, 96, 138)[i] * (0.88 if k >= 3 else 1.0), (0.068, 0.082, 0.055)[i], 0.72, bend=0.18)
    b.grain(0.0, 0.024, 340, 6400, 0.88)
    base_hz = (138, 114, 158, 102, 126)[k]
    b.hit(0.002, "anchor", base_hz, (0.28, 0.34, 0.24, 0.38, 0.30)[k], 0.68, bend=0.018, max_dur=0.95)
    b.hit(0.005, "iron", base_hz * (4.15, 3.82, 4.48, 3.45, 3.95)[k], (0.14, 0.17, 0.11, 0.18, 0.14)[k], 0.34, bend=0.01)
    chain_times = ((0.032, 0.068, 0.118, 0.175), (0.026, 0.058, 0.095, 0.148, 0.212),
                   (0.038, 0.082, 0.136), (0.044, 0.096, 0.160), (0.030, 0.072, 0.128, 0.194))[k]
    for j, t_c in enumerate(chain_times):
        b.hit(t_c, "chain", b.r.uniform(720, 1420), 0.028, 0.32 / (1.0 + j * 0.22), bend=0.006)
        b.grain(t_c, 0.009, 1200, 6800, 0.26 / (1.0 + j * 0.2))
    wash_dur = (0.62, 0.74, 0.54, 0.82, 0.66)[k]
    b.rub(0.012, wash_dur, (180, 920, 2400, 460), 0.52, apex=0.12, width=2.2, rough=92)
    b.splash(0.020, wash_dur * 0.92, (28, 38, 22, 34, 26)[k], 340, 2700, 0.54, spray_amp=0.62)
    if k >= 3:
        b.early_echo((0.052, 0.118), (0.24, 0.12), cutoff_hz=2600.0)
        b.muffle(4600.0 if k == 3 else 5800.0)


def fin_lunge(b: BiomeBed, k: int) -> None:
    d = (0.34, 0.40, 0.29, 0.37, 0.31)[k]
    b.rub(0.0, d * 0.72, [(520, 3400, 1650), (410, 2750, 1280), (680, 4200, 1950),
                          (380, 2400, 1120), (490, 3100, 1480)][k],
          0.62, apex=0.22, width=1.9, rough=155)
    b.splash(0.004, d * 0.85, (22, 30, 18, 26, 20)[k], 500, 3300, 0.56, spray_amp=0.60)
    snap = (0.048, 0.064, 0.036, 0.056, 0.042)[k]
    b.grain(snap, 0.013, 1000, 7600, 0.82)
    b.hit(snap, "bone", (440, 365, 520, 330, 410)[k], 0.022, 0.42, bend=0.06)
    b.hit(snap + 0.004, "hide", (148, 124, 172, 116, 138)[k], 0.030, 0.40, bend=0.32)
    b.throat(snap + 0.008, d * 0.68, (240, 195, 285, 175, 215)[k], (115, 92, 138, 86, 104)[k],
             [(620, 0.55, 2.8), (1540, 0.72, 3.6), (3150, 0.48, 4.2)], 0.34, apex=0.18)
    if k >= 3:
        b.muffle(4200.0 if k == 3 else 5400.0)


def acid_lob(b: BiomeBed, k: int) -> None:
    d = (0.31, 0.37, 0.26, 0.34, 0.29)[k]
    b.hit(0.0, "chitin", (620, 510, 740, 470, 575)[k], 0.018, 0.44, bend=0.04)
    b.grain(0.0, 0.009, 1300, 5600, 0.40)
    b.throat(0.012, d * 0.82, (82, 68, 98, 64, 76)[k], (158, 132, 184, 122, 146)[k],
             [(290, 0.82, 2.4), (760, 0.68, 3.2), (1680, 0.35, 3.8)], 0.64, apex=0.46)
    pop_at = (0.088, 0.112, 0.072, 0.098, 0.080)[k]
    b.sub_drop(pop_at, 0.14, (175, 145, 205, 135, 162)[k], (68, 56, 78, 52, 62)[k], 0.68, bend_tau=0.025)
    b.hit(pop_at + 0.003, "hide", (132, 108, 154, 98, 120)[k], 0.036, 0.52, bend=0.48)
    b.rub(0.018, d * 0.88, (320, 1420, 640), 0.46, apex=0.38, width=1.65, rough=135)
    b.splash(pop_at, d * 0.72, (16, 22, 12, 19, 15)[k], 380, 1950, 0.46, spray_amp=0.35)
    if k >= 3:
        b.muffle(3800.0 if k == 3 else 4900.0)


def acid_burst(b: BiomeBed, k: int) -> None:
    d = (0.68, 0.80, 0.58, 0.74, 0.62)[k]
    b.sub_drop(0.0, 0.18, (148, 124, 170, 114, 136)[k], (52, 44, 62, 40, 48)[k], 0.72, bend_tau=0.028)
    b.hit(0.0, "hide", (112, 92, 134, 86, 102)[k], 0.048, 0.76, bend=0.62)
    b.grain(0.0, 0.020, 380, 5200, 0.80)
    b.rub(0.004, 0.16, (880, 340, 180), 0.64, apex=0.10, width=1.9, rough=165)
    for j, t_g in enumerate(((0.024, 0.056, 0.095), (0.019, 0.048, 0.082, 0.124),
                             (0.028, 0.068), (0.022, 0.060, 0.108), (0.026, 0.058, 0.092))[k]):
        b.hit(t_g, "hide", b.r.uniform(135, 250), 0.022, 0.42 / (1.0 + j * 0.25), bend=0.45)
        b.splash(t_g, 0.12, 7, 300, 1500, 0.42 / (1.0 + j * 0.22), spray_amp=0.25)
    b.rub(0.022, d, (3600, 6200, 4000, 2400), 0.50, apex=0.12, width=1.85, rough=185)
    b.grit(0.020, d * 0.90, (40, 54, 30, 46, 36)[k], (2200, 9200), 0.0065, 0.40)
    if k >= 3:
        b.muffle(4400.0 if k == 3 else 5600.0)


def surge_warn(b: BiomeBed, k: int) -> None:
    d = (1.55, 1.78, 1.38, 1.66)[k]
    b.rub(0.0, d, [(62, 165, 310, 190), (54, 138, 255, 155), (72, 195, 355, 220), (58, 150, 280, 170)][k],
          0.56, apex=0.66, width=2.2, rough=18)
    b.rub(0.08, d * 0.88, (320, 880, 480), 0.24, apex=0.62, width=1.9, rough=34)
    horn_hz = (73.4, 65.4, 82.4, 69.3)[k]
    b.foghorn(0.06, d * 0.88, horn_hz, 0.88)
    b.foghorn(0.12, d * 0.78, horn_hz * 1.498, 0.24)
    b.hit(0.08, "anchor", horn_hz * 2.0, 0.38, 0.14, bend=0.01, max_dur=1.1)
    b.splash(d * 0.46, d * 0.44, (14, 18, 11, 16)[k], 400, 1850, 0.24, spray_amp=0.55)
    b.early_echo((0.085, 0.19), (0.28, 0.14), cutoff_hz=1800.0)
    if k == 3:
        b.muffle(3200.0)


def surge_crash(b: BiomeBed, k: int) -> None:
    d = (1.52, 1.74, 1.36, 1.64)[k]
    b.rub(0.0, d * 0.52, (95, 380, 980), 0.56, apex=0.72, width=2.2, rough=26)
    brk = (0.18, 0.22, 0.14, 0.20)[k]
    b.sub_drop(brk, 0.58, (88, 76, 102, 82)[k], (34, 30, 38, 32)[k], 0.82, bend_tau=0.09)
    b.grain(brk, 0.065, 160, 2900, 0.64)
    b.rub(brk - 0.04, d - brk, (130, 640, 420, 145), 0.86, apex=0.16, width=2.4, rough=32)
    b.rub(brk, d - brk, (640, 3200, 2100, 680), 0.68, apex=0.14, width=2.1, rough=78)
    b.rub(brk + 0.34, (d - brk) * 0.68, (500, 2500, 860), 0.44, apex=0.22, width=2.0, rough=95)
    b.splash(brk + 0.02, (d - brk) * 0.90, (44, 56, 36, 48)[k], 360, 3200, 0.60, spray_amp=0.62)
    if k == 3:
        b.muffle(4200.0)


def tide_lap(b: BiomeBed, k: int) -> None:
    """Distant muffled sea-swell slapping dark fort masonry."""
    d = (1.15, 1.35, 0.98, 1.24)[k]
    b.rub(0.0, d, [(120, 460, 240, 110), (95, 380, 195, 90), (145, 560, 285, 130), (110, 420, 215, 100)][k],
          0.68, apex=0.32, width=2.1, rough=28)
    b.splash(0.18, d * 0.65, (14, 18, 11, 15)[k], 240, 1450, 0.44, spray_amp=0.45)
    b.early_echo((0.09, 0.21), (0.30, 0.14), cutoff_hz=1800.0)
    b.muffle(2800.0)


def hull_creak(b: BiomeBed, k: int) -> None:
    """Distant waterlogged sunken ship hull groaning."""
    d = (0.95, 1.18, 0.82, 1.05)[k]
    hz0 = (96, 82, 112, 88)[k]
    b.throat(0.0, d, hz0, hz0 * (0.78, 1.16, 0.84, 0.92)[k],
             [(220, 0.85, 3.2), (520, 0.62, 4.4), (1180, 0.30, 5.2)], 0.72, apex=0.42)
    b.rub(0.04, d * 0.85, (180, 620, 280), 0.38, apex=0.38, width=1.6, rough=65)
    b.hit(0.12, "timber", hz0 * 1.4, 0.08, 0.28, bend=0.14)
    b.early_echo((0.07, 0.16), (0.28, 0.12), cutoff_hz=1900.0)
    b.muffle(2600.0)


def harbor_chain(b: BiomeBed, k: int) -> None:
    """Distant muffled iron harbor chain swaying."""
    t_c = 0.04
    for j in range((5, 7, 4, 6)[k]):
        b.hit(t_c, "chain", b.r.uniform(520, 1080), 0.045, 0.42 * (0.85 ** j), bend=0.008)
        b.grain(t_c, 0.010, 700, 3600, 0.24 * (0.85 ** j))
        t_c += b.r.uniform(0.09, 0.19)
    b.early_echo((0.08, 0.19), (0.34, 0.18), cutoff_hz=2200.0)
    b.muffle(3200.0)


def crab_pinch(b: BiomeBed, k: int) -> None:
    """Reef-Crab heavy snappy serrated pincer CLACK-CRUNCH!"""
    snap = (0.044, 0.056, 0.036)[k]
    # Rapid hinged claw draw & wet air sweep leading into the clamp
    b.hit(0.0, "chitin", (540.0, 460.0, 620.0)[k], 0.014, 0.28, bend=0.06, max_dur=0.12)
    b.rub(0.0, snap + 0.055, [(380.0, 1850.0, 740.0), (310.0, 1480.0, 580.0), (460.0, 2240.0, 920.0)][k],
          0.42, apex=0.62, width=1.65, rough=130)
    # Primary heavy calcified pincer CLACK transient + weighty low claw slam
    b.sub_drop(snap, 0.18, (158.0, 134.0, 174.0)[k], (52.0, 46.0, 58.0)[k], 0.84, bend_tau=0.024)
    b.grain(snap, 0.015, 880.0, (7400.0, 5600.0, 7800.0)[k], 0.96)
    b.hit(snap, "carapace", (415.0, 345.0, 475.0)[k], (0.052, 0.064, 0.042)[k], 0.88, bend=0.09, max_dur=0.40)
    b.hit(snap + 0.002, "chitin", (860.0, 720.0, 980.0)[k], 0.028, 0.72, bend=0.05, max_dur=0.22)
    b.hit(snap + 0.004, "bone", (1240.0, 1040.0, 1420.0)[k], 0.020, 0.56, bend=0.04, max_dur=0.18)
    # Overlapping serrated tooth CRUNCH & locking double-clamp grind
    teeth = (
        (0.018, 0.042, 0.072, 0.112),
        (0.024, 0.058, 0.098, 0.146),
        (0.016, 0.036, 0.078, 0.104),
    )[k]
    for j, dt in enumerate(teeth):
        t_c = snap + dt
        g = (0.64 if (k == 2 and j == 2) else 0.52) / (1.0 + j * 0.22)
        b.hit(t_c, "carapace" if j % 2 == 0 else "chitin", b.r.uniform(520.0, 1180.0),
              0.020, g, bend=0.06, max_dur=0.18)
        b.hit(t_c + 0.002, "bone", b.r.uniform(960.0, 1680.0), 0.014, g * 0.72, bend=0.04, max_dur=0.14)
        b.grain(t_c, 0.011, 1050.0, 6200.0, g * 0.86)
    b.rub(snap + 0.010, (0.20, 0.24, 0.18)[k], (1450.0, 680.0, 320.0), 0.48, apex=0.16, width=1.7, rough=195)
    b.grit(snap + 0.012, (0.18, 0.22, 0.16)[k], (14, 18, 12)[k], (1100.0, 5600.0), 0.007, 0.46)
    b.splash(snap + 0.016, (0.24, 0.28, 0.20)[k], (10, 13, 8)[k], 380.0, 2200.0, 0.34, spray_amp=0.42)
    b.early_echo((0.048, 0.108), (0.20, 0.09), cutoff_hz=2600.0)
    b.muffle((5000.0, 4200.0, 5200.0)[k])


def crab_shell_clank(b: BiomeBed, k: int) -> None:
    """Dense armored Reef-Crab carapace deflection knock/ring when melee strikes tough shell."""
    # Heavy solid body shock + instant weapon-meets-calcified-armor crack
    b.sub_drop(0.0, 0.14, (148.0, 124.0, 162.0)[k], (52.0, 44.0, 58.0)[k], 0.80, bend_tau=0.022)
    b.grain(0.0, 0.012, 1100.0, (8200.0, 6200.0, 8600.0)[k], 0.94)
    # Dense domed calcified shell knock + thick mineral-chitin impact (tight, organic armor decay)
    shell_hz = (345.0, 292.0, 392.0)[k]
    b.hit(0.0, "carapace", shell_hz, (0.056, 0.066, 0.048)[k], 0.96, bend=0.065, max_dur=0.38)
    b.hit(0.002, "carapace", shell_hz * 1.92, (0.036, 0.042, 0.030)[k], 0.56, bend=0.035, max_dur=0.26)
    b.hit(0.001, "chitin", (740.0, 620.0, 860.0)[k], 0.028, 0.68, bend=0.05, max_dur=0.20)
    b.hit(0.001, "granite", (510.0, 430.0, 575.0)[k], 0.038, 0.64, bend=0.08, max_dur=0.24)
    # Glancing steel-off-carapace deflection ring & ribbed ridge skitter
    b.hit(0.003, "iron", (1480.0, 1260.0, 1720.0)[k], (0.068, 0.056, 0.082)[k],
          (0.46, 0.34, 0.56)[k], bend=0.014, max_dur=0.36)
    b.hit(0.005, "obsidian", (1880.0, 1580.0, 2180.0)[k], 0.042, 0.32, bend=0.010, max_dur=0.26)
    b.rub(0.004, (0.098, 0.086, 0.122)[k],
          [(980.0, 2650.0, 1080.0), (780.0, 1950.0, 820.0), (1180.0, 3150.0, 1320.0)][k],
          (0.46, 0.38, 0.56)[k], apex=0.16, width=1.55, rough=185)
    # Flying barnacle chips & brittle shell-scale ticks
    chips = ((0.026, 0.060, 0.102), (0.030, 0.072), (0.020, 0.046, 0.082, 0.122))[k]
    for j, dt in enumerate(chips):
        b.hit(dt, "chitin" if j % 2 == 0 else "bone", b.r.uniform(920.0, 1950.0),
              0.015, 0.34 / (1.0 + j * 0.25), bend=0.04, max_dur=0.11)
        b.grain(dt, 0.007, 1500.0, 6400.0, 0.28 / (1.0 + j * 0.25))
    b.grit(0.010, 0.13, (10, 8, 14)[k], (1400.0, 5800.0), 0.006, 0.34)
    b.early_echo((0.044, 0.098), (0.18, 0.08), cutoff_hz=2800.0)
    b.muffle((5400.0, 4500.0, 5400.0)[k])


# =============================================================================
# 1B. ROTTEN SEA CAPTAIN BOSS (Drowned Causeway — 8 bespoke spatial SFX cues)
# =============================================================================

def captain_whistle(b: BiomeBed, k: int) -> None:
    """Eerie cracked brass boatswain's whistle: dual-tone maritime trill (~2.1-2.8 kHz)
    with airy pea-flutter modulation and ghostly sea-cave reverb tail."""
    d = (1.18, 1.34, 1.06)[k]
    t = clock(d)
    frac = t / max(t[-1], 1e-4)
    contours = (
        [(0.0, 2120.0), (0.14, 2580.0), (0.42, 2720.0), (0.64, 2440.0), (0.80, 2640.0), (1.0, 2060.0)],
        [(0.0, 2040.0), (0.18, 2540.0), (0.44, 2360.0), (0.68, 2790.0), (0.86, 2480.0), (1.0, 1980.0)],
        [(0.0, 2240.0), (0.12, 2760.0), (0.48, 2820.0), (0.72, 2520.0), (0.88, 2340.0), (1.0, 2140.0)],
    )[k]
    c_t, c_f = np.asarray(contours, dtype=float).T
    base_f = np.interp(frac, c_t, c_f)
    # Airy cork/brass pea rattling inside the cracked whistle chamber (26-36 Hz)
    pea_rate = (31.0, 27.5, 34.5)[k] * (0.92 + 0.16 * np.sin(TAU * 1.6 * t + k))
    pea_ph = TAU * np.cumsum(pea_rate) / SR
    pea_am = 0.66 + 0.34 * (0.5 + 0.5 * np.sin(pea_ph))
    pea_fm = 1.0 + 0.017 * np.sin(pea_ph + 0.5)
    f1 = base_f * pea_fm
    # Cracked brass secondary split-bore ghost tone
    split_ratio = (1.058, 0.946, 1.048)[k]
    f2 = base_f * split_ratio * (1.0 - 0.012 * np.sin(pea_ph * 0.88 + 1.1))
    p1 = TAU * np.cumsum(f1) / SR
    p2 = TAU * np.cumsum(f2) / SR
    pipe = (
        1.00 * np.sin(p1)
        + 0.34 * np.sin(p2 + 0.6)
        + 0.16 * np.sin(2.006 * p1 + 0.3)
        + 0.12 * np.sin(0.501 * p1)
    )
    # Air jet hiss around the whistle embouchure + cracked brass breathiness
    air = b.band(len(t), 1650.0, 4600.0)
    env = envelope(t, [
        (0.0, 0.0), (0.045, 0.86), (0.14, 1.0), (0.52, 0.94), (0.82, 0.72), (0.94, 0.28), (1.0, 0.0)
    ])
    sos = signal.butter(2, [1150.0, 6200.0], "bandpass", fs=SR, output="sos")
    sig = signal.sosfilt(sos, (0.76 * unit(pipe) * pea_am + 0.36 * air))
    b.add(0.0, 0.84 * unit(sig) * env)
    # Sharp breath chiff & brass mouthpiece attack
    b.grain(0.0, 0.032, 1800.0, 5600.0, 0.52)
    b.hit(0.002, "brass", (2150.0, 2020.0, 2280.0)[k], 0.042, 0.22, bend=0.005)
    # Ghostly sea-cave reverberant tail
    b.early_echo((0.068, 0.148, 0.244, 0.362, 0.504), (0.38, 0.26, 0.17, 0.10, 0.055), cutoff_hz=3200.0)
    b.muffle(5200.0 if k != 1 else 4500.0)


def captain_cannon(b: BiomeBed, k: int) -> None:
    """Booming spectral broadside cannon blast: 55-95 Hz chest-thumping sub punch,
    hollow oak gunport crack, and whipping iron breeching-chain rattle."""
    # 1. Chest-thumping 55-95 Hz sub cannon punch + concussion pressure wave
    b.sub_drop(0.0, (0.62, 0.68, 0.56, 0.65)[k], (94.0, 82.0, 96.0, 88.0)[k],
               (52.0, 48.0, 55.0, 50.0)[k], 1.05, bend_tau=0.072)
    b.sub_drop(0.008, 0.42, (74.0, 66.0, 78.0, 70.0)[k], (46.0, 42.0, 49.0, 44.0)[k],
               0.62, bend_tau=0.11)
    # Explosive black-powder muzzle crack & blast roar
    b.grain(0.0, 0.044, 95.0, 5800.0, 0.96)
    b.rub(0.004, (0.78, 0.88, 0.70, 0.84)[k], (90.0, 440.0, 260.0, 85.0),
          0.90, apex=0.06, width=2.4, rough=44)
    # Spectral cast-iron cannon bore resonance
    b.hit(0.003, "anchor", (118.0, 102.0, 130.0, 110.0)[k], 0.25, 0.54, bend=0.022, max_dur=0.78)
    # 2. Hollow timber gunport flap crack & oak deck recoil
    b.hit(0.005, "timber", (152.0, 130.0, 168.0, 140.0)[k], 0.095, 0.80, bend=0.16, max_dur=0.48)
    b.hit(0.014, "wood", (325.0, 278.0, 362.0, 298.0)[k], 0.044, 0.58, bend=0.09)
    b.grain(0.010, 0.022, 620.0, 4900.0, 0.64)
    # 3. Whipping iron breeching-chain recoil rattle
    b.rub(0.042, 0.26, (720.0, 2350.0, 920.0), 0.36, apex=0.20, width=1.65, rough=140)
    chain_ts = (
        (0.046, 0.088, 0.136, 0.194, 0.262, 0.338),
        (0.040, 0.078, 0.122, 0.172, 0.232, 0.304, 0.386),
        (0.052, 0.098, 0.152, 0.214, 0.286),
        (0.044, 0.084, 0.134, 0.192, 0.258, 0.332),
    )[k]
    for j, tc in enumerate(chain_ts):
        b.hit(tc, "chain", b.r.uniform(700.0, 1540.0), 0.036, 0.44 / (1.0 + j * 0.20), bend=0.007)
        b.grain(tc, 0.010, 1100.0, 5600.0, 0.26 / (1.0 + j * 0.22))
    # Sea-fort harbor reflections
    b.early_echo((0.078, 0.172, 0.298), (0.30, 0.17, 0.08), cutoff_hz=2200.0)
    b.muffle(4500.0 if k == 3 else 5600.0)


def captain_cannon_lock(b: BiomeBed, k: int) -> None:
    """Tense 1.1s apex stall targeting hum: eerie metallic resonant whine climbing
    into a sharp mechanical brass-and-iron lock-on click."""
    lock_t = (0.95, 0.98, 0.92)[k]
    whine_d = lock_t + 0.015
    t = clock(whine_d)
    frac = t / max(t[-1], 1e-4)
    # Accelerating exponential pitch climb into apex tension stall
    f0 = (208.0, 188.0, 228.0)[k]
    f1 = (635.0, 575.0, 695.0)[k]
    freq = f0 * ((f1 / f0) ** (frac ** 1.38))
    ph = TAU * np.cumsum(freq) / SR
    ph_det = TAU * np.cumsum(freq * 1.0085) / SR
    # Eerie haunted brass/iron metallic harmonic sheen
    whine = (
        0.72 * np.sin(ph)
        + 0.46 * np.sin(ph_det + 0.4)
        + 0.44 * np.sin(1.498 * ph + 0.7)
        + 0.30 * np.sin(2.012 * ph + 0.2)
        + 0.18 * np.sin(2.96 * ph + 1.1)
    )
    # Accelerating sighting-ratchet pulse (5 Hz -> 19 Hz) freezing right before lock
    pulse_hz = 5.0 + 14.0 * (frac ** 1.5)
    pulse = 0.72 + 0.28 * np.sin(TAU * np.cumsum(pulse_hz) / SR)
    env = envelope(t, [
        (0.0, 0.0), (0.12, 0.48), (0.58, 0.80), (0.86, 1.0), (0.94, 0.72), (0.99, 0.18), (1.0, 0.0)
    ])
    b.add(0.0, 0.64 * unit(whine) * pulse * env)
    b.rub(0.02, lock_t * 0.94, (360.0, 1280.0, 2700.0), 0.34, apex=0.86, width=1.45, rough=62)
    # Sharp mechanical lock-on click & brass sighting-pin latch at apex (~0.95s -> ends ~1.12s)
    b.grain(lock_t, 0.011, 1450.0, 8200.0, 0.96)
    b.hit(lock_t, "iron", (1480.0, 1340.0, 1660.0)[k], 0.036, 0.74, bend=0.012, max_dur=0.18)
    b.hit(lock_t, "anchor", (275.0, 245.0, 310.0)[k], 0.042, 0.52, bend=0.04, max_dur=0.18)
    b.hit(lock_t + 0.015, "brass", (2180.0, 1960.0, 2420.0)[k], 0.046, 0.68, bend=0.006, max_dur=0.18)
    b.early_echo((0.046, 0.102), (0.20, 0.09), cutoff_hz=3000.0)
    b.muffle(5400.0 if k != 1 else 4600.0)


def captain_mine_bounce(b: BiomeBed, k: int) -> None:
    """Heavy hollow rusted-iron naval mine ricochet clang, metallic shell ring, and water splash burst."""
    # Heavy rolling impact thump
    b.sub_drop(0.0, 0.22, (132.0, 114.0, 148.0, 122.0)[k], (52.0, 46.0, 58.0, 48.0)[k], 0.76, bend_tau=0.030)
    # Primary hollow riveted rusted-iron sphere clang & ring
    shell_hz = (196.0, 168.0, 224.0, 182.0)[k]
    b.hit(0.0, "naval_mine", shell_hz, (0.34, 0.40, 0.29, 0.36)[k], 0.94, bend=0.024, max_dur=1.05)
    b.hit(0.003, "iron", (740.0, 635.0, 845.0, 690.0)[k], 0.17, 0.58, bend=0.014, max_dur=0.56)
    b.grain(0.0, 0.018, 650.0, 7400.0, 0.86)
    # Contact-horn / shackle iron rattle as the mine tumbles
    for j, dt in enumerate(((0.036, 0.082), (0.032, 0.072, 0.118), (0.042, 0.092), (0.038, 0.086))[k]):
        b.hit(dt, "chain", b.r.uniform(760.0, 1480.0), 0.032, 0.34 / (1.0 + j * 0.28), bend=0.006)
    # Water splash burst from skipping across the flooded causeway
    b.splash(0.012, (0.44, 0.52, 0.38, 0.48)[k], (20, 26, 16, 22)[k],
             380.0, 2650.0, 0.58, spray_amp=0.66)
    b.early_echo((0.056, 0.126), (0.24, 0.11), cutoff_hz=2800.0)
    b.muffle(4500.0 if k >= 2 else 5600.0)


def captain_mine_blast(b: BiomeBed, k: int) -> None:
    """Massive submerged naval mine depth-charge detonation: deep water-muffled thump,
    roaring surface plume explosion, and iron shrapnel spray."""
    # 1. Deep water-muffled underwater shock thump arrives first
    b.sub_drop(0.0, (0.76, 0.84, 0.68, 0.80)[k], (88.0, 76.0, 98.0, 82.0)[k],
               (30.0, 27.0, 34.0, 28.0)[k], 1.12, bend_tau=0.11)
    b.hit(0.0, "naval_mine", (92.0, 80.0, 106.0, 86.0)[k], 0.25, 0.80, bend=0.12, max_dur=0.82)
    b.grain(0.0, 0.050, 72.0, 1680.0, 0.94)
    # 2. Roaring surface detonation plume & bubbling explosion column
    breach = (0.054, 0.068, 0.044, 0.060)[k]
    blast_d = (1.42, 1.58, 1.28, 1.50)[k]
    b.grain(breach, 0.052, 160.0, 5600.0, 0.96)
    b.rub(breach - 0.01, blast_d, (82.0, 460.0, 280.0, 95.0), 0.94, apex=0.11, width=2.4, rough=44)
    b.rub(breach + 0.02, blast_d * 0.88, (420.0, 2400.0, 920.0, 320.0), 0.66, apex=0.12, width=2.1, rough=88)
    b.splash(breach + 0.018, blast_d * 0.92, (42, 52, 34, 46)[k],
             280.0, 2950.0, 0.68, spray_amp=0.72)
    # 3. Iron casing shrapnel spray & whizzing shards
    for j in range((7, 9, 6, 8)[k]):
        t_s = breach + 0.03 + b.r.uniform(0.0, 0.72)
        b.hit(t_s, "iron" if j % 2 == 0 else "chain", b.r.uniform(860.0, 2450.0),
              b.r.uniform(0.022, 0.058), b.r.uniform(0.24, 0.48) * (1.0 - 0.45 * (t_s - breach)), bend=0.01)
    b.grit(breach + 0.03, 0.78, (26, 34, 22, 30)[k], (1400.0, 6800.0), 0.008, 0.46)
    b.early_echo((0.088, 0.195, 0.340), (0.34, 0.18, 0.09), cutoff_hz=2000.0)
    b.muffle(4200.0 if k == 3 else 5200.0)


def captain_chain_yank(b: BiomeBed, k: int) -> None:
    """Heavy taut iron anchor-chain harp pluck/whip, metallic rattle, and crackling
    cyan sea-lightning snap."""
    # 1. Heavy taut anchor-chain harp pluck (Karplus-Strong metallic tension string!)
    base_hz = (142.0, 124.0, 162.0, 134.0)[k]
    b.string(0.0, (0.54, 0.62, 0.48, 0.58)[k], base_hz, 0.88, loss=0.986, pick=0.18)
    b.string(0.003, (0.44, 0.50, 0.38, 0.46)[k], base_hz * 1.985, 0.48, loss=0.980, pick=0.26)
    b.hit(0.004, "anchor", (195.0, 168.0, 224.0, 180.0)[k], 0.22, 0.62, bend=0.04, max_dur=0.68)
    # Chain whip air tear
    b.rub(0.0, 0.24, (420.0, 2950.0, 1120.0), 0.58, apex=0.34, width=1.6, rough=122)
    # 2. Heavy metallic anchor-link rattle
    for j in range((6, 8, 5, 7)[k]):
        tc = 0.024 + j * b.r.uniform(0.036, 0.056)
        b.hit(tc, "chain", b.r.uniform(760.0, 1680.0), 0.034, 0.46 * (0.86 ** j), bend=0.008)
        b.grain(tc, 0.009, 1250.0, 5800.0, 0.28 * (0.86 ** j))
    # 3. Crackling cyan sea-lightning snap right at apex of the yank
    snap = (0.068, 0.082, 0.056, 0.074)[k]
    b.grain(snap, 0.015, 1650.0, 10200.0 if k < 3 else 6400.0, 0.96)
    # Ionized electric arc buzz + rapid micro-spark crackles
    arc_d = (0.36, 0.42, 0.31, 0.39)[k]
    ta = clock(arc_d)
    buzz = (0.60 * np.sin(TAU * 120.0 * ta) + 0.40 * np.sin(TAU * 240.0 * ta + 0.5)
            + 0.28 * np.sin(TAU * 480.0 * ta))
    spark_noise = b.band(len(ta), 2200.0, 9200.0 if k < 3 else 5800.0)
    arc_env = (-np.expm1(-ta / 0.003)) * np.exp(-ta / (arc_d * 0.34))
    b.add(snap, 0.46 * unit(0.42 * buzz + 0.85 * spark_noise * (0.55 + 0.45 * np.abs(buzz))) * arc_env)
    b.grit(snap + 0.008, arc_d * 0.92, (20, 26, 16, 22)[k],
           (2400.0, 9400.0 if k < 3 else 6000.0), 0.004, 0.52)
    b.early_echo((0.058, 0.132), (0.24, 0.11), cutoff_hz=3000.0)
    b.muffle(4600.0 if k == 3 else 5800.0)


def captain_maelstrom(b: BiomeBed, k: int) -> None:
    """Roaring oceanic whirlpool turbine surge: deep swirling churning water roar,
    creaking shipwreck wood, and howling cyclonic sea-wind."""
    d = (2.05, 2.26, 1.88)[k]
    t = clock(d)
    frac = t / max(t[-1], 1e-4)
    # 1. Swirling Doppler-like whirlpool turbine water roar (accelerating spin LFO)
    spin_hz = (1.8, 1.6, 2.1)[k] + (1.7, 1.5, 1.9)[k] * frac
    spin_ph = TAU * np.cumsum(spin_hz) / SR
    swirl_lo = 0.62 + 0.38 * np.sin(spin_ph)
    swirl_mid = 0.56 + 0.44 * np.sin(spin_ph + 1.4)
    swirl_hi = 0.52 + 0.48 * np.sin(spin_ph + 2.8)
    lo_churn = b.band(len(t), 46.0, 185.0) * swirl_lo
    mid_churn = b.band(len(t), 180.0, 880.0) * swirl_mid
    foam_churn = b.band(len(t), 820.0, 2850.0) * swirl_hi
    env = envelope(t, [
        (0.0, 0.0), (0.14, 0.72), (0.36, 1.0), (0.70, 0.90), (0.90, 0.38), (1.0, 0.0)
    ])
    b.add(0.0, 0.88 * unit(0.62 * lo_churn + 0.48 * mid_churn + 0.30 * foam_churn) * env)
    b.sub_drop(0.06, 0.88, (76.0, 68.0, 84.0)[k], (38.0, 34.0, 42.0)[k], 0.64, bend_tau=0.22)
    # Churning vortex wave crests
    for s_at, n_bub in ((0.12, 24), (0.64, 28), (1.16, 20)):
        if s_at + 0.62 < d:
            b.splash(s_at, 0.58, n_bub, 260.0, 2250.0, 0.44, spray_amp=0.58)
    # 2. Creaking sunken shipwreck timber groans caught in the vortex
    b.throat(0.20, 0.78, (104.0, 90.0, 116.0)[k], (78.0, 108.0, 86.0)[k],
             [(220.0, 0.85, 3.4), (540.0, 0.60, 4.6), (1160.0, 0.28, 5.2)], 0.52, apex=0.40)
    b.hit(0.34, "timber", (142.0, 124.0, 158.0)[k], 0.09, 0.42, bend=0.14)
    b.throat(0.96, 0.68, (88.0, 76.0, 98.0)[k], (72.0, 64.0, 82.0)[k],
             [(210.0, 0.82, 3.4), (490.0, 0.54, 4.4)], 0.44, apex=0.45)
    b.hit(1.12, "timber", (165.0, 146.0, 182.0)[k], 0.075, 0.36, bend=0.12)
    # 3. Howling cyclonic gale wind
    b.whistle_sweep(0.08, d * 0.88, (340.0, 295.0, 385.0)[k],
                    (1180.0, 1020.0, 1340.0)[k], (420.0, 360.0, 480.0)[k], 0.44, apex=0.46)
    b.early_echo((0.092, 0.210, 0.365), (0.28, 0.15, 0.08), cutoff_hz=2200.0)
    b.muffle(4600.0)


def captain_emerge(b: BiomeBed, k: int) -> None:
    """Dramatic treasure-mound ambush burst: cascading gold coin shower, erupting
    seawater splash, and cavernous drowned admiral roar."""
    # 1. Explosive treasure-mound breach + erupting seawater geyser
    b.sub_drop(0.0, 0.66, (104.0, 92.0)[k], (34.0, 30.0)[k], 0.98, bend_tau=0.085)
    b.grain(0.0, 0.042, 180.0, 5400.0, 0.90)
    b.hit(0.008, "timber", (142.0, 126.0)[k], 0.11, 0.66, bend=0.15)
    b.hit(0.022, "chain", (820.0, 740.0)[k], 0.048, 0.44, bend=0.008)
    b.rub(0.0, 1.38, (140.0, 1250.0, 2400.0, 480.0), 0.78, apex=0.14, width=2.3, rough=84)
    b.splash(0.015, 1.42, (48, 56)[k], 320.0, 3150.0, 0.72, spray_amp=0.74)
    # 2. Cascading pirate gold-coin bullion shower (18-22 glittering bouncing coins!)
    n_coins = (20, 24)[k]
    for j in range(n_coins):
        t0 = 0.025 + (0.0 if j < 2 else b.r.uniform(0.02, 1.08))
        hz = b.r.uniform(1480.0, 3250.0)
        gap = b.r.uniform(0.036, 0.078)
        base_amp = b.r.uniform(0.18, 0.36) * (1.0 - 0.30 * (t0 / 1.15))
        for n in range(int(b.r.integers(2, 4))):
            if t0 + 0.18 >= 2.8:
                break
            mat = "gold_coin" if (j + n) % 3 != 0 else "brass"
            b.hit(t0, mat, hz, 0.042 * (0.76 ** n), base_amp * (0.62 ** n), bend=0.004, max_dur=0.22)
            b.grain(t0, 0.006, 1800.0, 6800.0, base_amp * 0.55 * (0.62 ** n))
            t0 += gap * (0.64 ** n)
    # 3. Cavernous drowned-admiral ambush roar rising out of the splash
    f_pts = (
        [(0.0, 88.0), (0.14, 132.0), (0.42, 118.0), (0.78, 76.0), (1.0, 58.0)],
        [(0.0, 80.0), (0.18, 122.0), (0.48, 108.0), (0.80, 70.0), (1.0, 54.0)],
    )[k]
    b.brine_roar(
        0.16, (1.72, 1.86)[k], f_pts,
        [(260.0, 0.92, 2.5), (690.0, 0.78, 3.0), (1540.0, 0.44, 3.8)],
        [(210.0, 0.90, 2.6), (520.0, 0.66, 3.2), (1180.0, 0.30, 4.0)],
        0.92, gurgle_hz=(22.0, 19.5)[k], gurgle_depth=0.32, bubbles=16, fry=0.42,
        env_points=[(0.0, 0.0), (0.08, 0.88), (0.28, 1.0), (0.72, 0.76), (0.92, 0.30), (1.0, 0.0)],
    )
    b.early_echo((0.082, 0.185, 0.325, 0.485), (0.34, 0.21, 0.12, 0.06), cutoff_hz=2400.0)
    b.muffle(5000.0)


# =============================================================================
# 2. THE PALE GORGE (5 takes per combat cue w/ muffled variants + glacier ambience)
# =============================================================================

def ram_skid(b: BiomeBed, k: int) -> None:
    d = (0.76, 0.88, 0.66, 0.84, 0.72)[k]
    b.grain(0.0, 0.028, 340, 3400, 0.54)
    b.throat(0.012, d * 0.58, (112, 92, 132, 84, 102)[k], (64, 52, 76, 48, 58)[k],
             [(240, 0.86, 2.2), (690, 0.68, 2.8), (1460, 0.38, 3.6)], 0.76, apex=0.28)
    skid_at = (0.085, 0.105, 0.068, 0.092, 0.076)[k]
    b.hit(skid_at, "ice_mass", (220, 185, 255, 165, 198)[k], 0.052, 0.56, bend=0.10)
    skid_d = d - skid_at
    b.rub(skid_at, skid_d, [(1750, 3450, 1180), (1420, 2800, 940), (2050, 3950, 1350),
                            (1150, 2250, 760), (1520, 3050, 1020)][k],
          0.72, apex=0.24, width=1.55, rough=200)
    b.rub(skid_at + 0.02, skid_d * 0.90, (380, 920, 310), 0.50, apex=0.28, width=1.8, rough=140)
    if k < 3:
        b.whistle_sweep(skid_at + 0.02, skid_d * 0.82, (2050, 1750, 2400)[k],
                        (3350, 2850, 3850)[k], (1380, 1160, 1620)[k], 0.24, apex=0.32)
    b.grit(skid_at, skid_d * 0.92, (30, 42, 24, 34, 28)[k], (1600, 7800), 0.009, 0.44)
    b.shard_cascade(skid_at + 0.06, skid_d * 0.65, (6, 8, 5, 7, 6)[k], 2100, 5000, 0.24, bounces=2)
    b.early_echo((0.064, 0.142), (0.22, 0.10), cutoff_hz=2800.0)
    if k >= 3:
        b.muffle(3800.0 if k == 3 else 4900.0)


def shard_shatter(b: BiomeBed, k: int) -> None:
    """Varied crystalline ice bursts (takes 4-5 warmer/muffled snow-frost variants so packs stay rich)."""
    hi_cut = (9800, 8600, 10400, 5200, 6600)[k]
    b.grain(0.0, 0.015, 1600, hi_cut, 0.90)
    b.grain(0.002, 0.028, 720, 5600, 0.68)
    b.hit(0.0, "crystal", (1520, 1260, 1820, 1040, 1380)[k], 0.056, 0.66, bend=0.012, max_dur=0.34)
    b.hit(0.003, "crystal", (2580, 2180, 3040, 1780, 2320)[k], 0.042, 0.48, bend=0.008, max_dur=0.28)
    b.hit(0.001, "ice_mass", (385, 325, 455, 290, 355)[k], 0.042, 0.56, bend=0.08)
    b.rub(0.004, (0.14, 0.17, 0.12, 0.19, 0.15)[k], (4600, 2300, 1150), 0.42, apex=0.08, width=1.8, rough=185)
    b.grit(0.008, (0.28, 0.34, 0.22, 0.32, 0.26)[k], (22, 30, 16, 26, 20)[k], (2200, hi_cut), 0.006, 0.44)
    b.shard_cascade(0.018, (0.36, 0.44, 0.29, 0.40, 0.33)[k], (14, 18, 12, 15, 14)[k],
                    1850, 5200 if k < 3 else 3600, 0.48, bounces=3)
    b.early_echo((0.058, 0.130), (0.22, 0.10), cutoff_hz=3000.0)
    if k >= 3:
        b.muffle(4200.0 if k == 3 else 5600.0)


def lance_throw(b: BiomeBed, k: int) -> None:
    d = (0.32, 0.38, 0.27, 0.36, 0.30)[k]
    b.grain(0.0, 0.010, 1900, 8200, 0.50)
    b.hit(0.0, "crystal", (2050, 1740, 2420, 1520, 1880)[k], 0.024, 0.24, bend=0.01)
    b.rub(0.004, d, [(640, 3900, 1100), (520, 3250, 880), (800, 4650, 1320),
                     (460, 2700, 780), (590, 3550, 990)][k],
          0.66, apex=(0.34, 0.40, 0.29, 0.38, 0.32)[k], width=1.55, rough=42)
    b.whistle_sweep(0.006, d * 0.92, (1120, 940, 1340, 840, 1020)[k],
                    (3250, 2750, 3850, 2350, 2980)[k], (1280, 1080, 1540, 960, 1180)[k], 0.48, apex=0.38)
    b.grit(d * 0.16, d * 0.72, (10, 14, 8, 12, 10)[k], (2800, 9400), 0.006, 0.28)
    if k >= 3:
        b.muffle(4500.0 if k == 3 else 5800.0)


def lance_pin(b: BiomeBed, k: int) -> None:
    b.sub_drop(0.0, 0.28, (142, 118, 168, 108, 130)[k], (46, 40, 54, 36, 43)[k], 0.86, bend_tau=0.032)
    b.grain(0.0, 0.018, 1100, 9800, 0.88)
    b.hit(0.0, "ice_mass", (275, 228, 326, 198, 250)[k], (0.14, 0.17, 0.11, 0.19, 0.15)[k], 0.82, bend=0.06, max_dur=0.68)
    split = (0.016, 0.022, 0.012, 0.019, 0.015)[k]
    b.grain(split, 0.015, 2000, 8800, 0.66)
    b.hit(split, "crystal", (1420, 1180, 1680, 1020, 1300)[k], (0.16, 0.20, 0.13, 0.22, 0.16)[k], 0.48, bend=0.008, max_dur=0.68)
    b.rub(0.006, (0.24, 0.29, 0.20, 0.27, 0.22)[k], (2900, 1350, 540), 0.44, apex=0.10, width=1.7, rough=170)
    b.shard_cascade(0.028, 0.26, (7, 9, 5, 8, 6)[k], 2100, 5400, 0.30, bounces=2)
    b.early_echo((0.062, 0.145), (0.26, 0.12), cutoff_hz=2800.0)
    if k >= 3:
        b.muffle(4400.0 if k == 3 else 5600.0)


def monolith_shatter(b: BiomeBed, k: int) -> None:
    pre = (0.085, 0.115, 0.065, 0.102, 0.078)[k]
    b.hit(0.0, "ice_mass", (310, 265, 360, 240, 288)[k], 0.045, 0.48, bend=0.14)
    b.grain(0.0, 0.022, 1400, 8600, 0.60)
    b.rub(0.008, pre + 0.04, (640, 2100, 3400), 0.46, apex=0.82, width=1.7, rough=180)
    b.sub_drop(pre, 0.72, (98, 84, 112, 78, 92)[k], (30, 27, 34, 25, 28)[k], 1.0, bend_tau=0.085)
    b.hit(pre, "rock", (94, 78, 110, 72, 86)[k], 0.14, 0.76, bend=0.22)
    b.hit(pre + 0.003, "ice_mass", (168, 140, 198, 128, 154)[k], 0.22, 0.82, bend=0.12, max_dur=0.95)
    b.grain(pre, 0.036, 480, 10200, 0.92)
    shears = ((0.06, 0.15, 0.27), (0.05, 0.13, 0.23, 0.36), (0.07, 0.19),
              (0.055, 0.14, 0.25, 0.38), (0.065, 0.17, 0.30))[k]
    for j, dt in enumerate(shears):
        t_s = pre + dt
        b.hit(t_s, "ice_mass", b.r.uniform(135, 300), 0.085, 0.56 / (1.0 + j * 0.24), bend=0.10)
        b.hit(t_s + 0.004, "rock", b.r.uniform(110, 230), 0.055, 0.44 / (1.0 + j * 0.22), bend=0.12)
        b.grain(t_s, 0.022, 900, 8200, 0.54 / (1.0 + j * 0.20))
    tail = (1.18, 1.38, 1.02, 1.32, 1.12)[k]
    b.rub(pre, tail * 0.75, (85, 340, 175, 72), 0.68, apex=0.10, width=2.2, rough=48)
    b.rub(pre + 0.015, tail * 0.82, (2400, 4600, 1450, 580), 0.54, apex=0.09, width=2.0, rough=150)
    b.shard_cascade(pre + 0.04, tail * 0.72, (10, 14, 8, 12, 10)[k], 960, 2250, 0.46, bounces=2)
    b.shard_cascade(pre + 0.09, tail * 0.88, (20, 26, 16, 22, 18)[k], 2200, 5800, 0.48, bounces=3)
    b.early_echo((0.080, 0.185), (0.30, 0.16), cutoff_hz=2600.0)
    if k >= 3:
        b.muffle(4600.0 if k == 3 else 6000.0)


def ice_sling(b: BiomeBed, k: int) -> None:
    d = (0.46, 0.54, 0.40, 0.50, 0.43)[k]
    b.grain(0.0, 0.014, 2100, 9200, 0.68)
    b.hit(0.0, "crystal", (2350, 1980, 2720, 1740, 2140)[k], 0.028, 0.32, bend=0.015)
    b.rub(0.0, d * 0.32, (2000, 4200, 2800), 0.50, apex=0.22, width=1.45, rough=165)
    b.rub(0.018, d * 0.94, [(1200, 4600, 2300), (980, 3950, 1950), (1440, 5300, 2750),
                            (880, 3400, 1680), (1120, 4300, 2150)][k],
          0.64, apex=(0.44, 0.50, 0.38, 0.46, 0.42)[k], width=1.65, rough=85)
    b.whistle_sweep(0.022, d * 0.90, (1400, 1180, 1640, 1040, 1280)[k],
                    (4200, 3600, 4800, 3100, 3900)[k], (2350, 2000, 2750, 1750, 2180)[k], 0.44, apex=0.52)
    b.grit(0.024, d * 0.84, (20, 26, 15, 22, 18)[k], (3000, 9600), 0.0065, 0.32)
    if k >= 3:
        b.muffle(4600.0 if k == 3 else 5800.0)


def glacier_creak(b: BiomeBed, k: int) -> None:
    """Deep distant alpine glacier shelf groaning under tension."""
    d = (1.35, 1.65, 1.15, 1.48)[k]
    hz = (68, 56, 78, 62)[k]
    b.throat(0.0, d, hz, hz * (0.76, 1.14, 0.82, 0.90)[k],
             [(180, 0.90, 2.8), (440, 0.58, 3.8), (920, 0.28, 4.6)], 0.78, apex=0.45)
    b.hit(0.24, "ice_mass", hz * 2.6, 0.22, 0.34, bend=0.18)
    b.hit(0.58, "ice_mass", hz * 3.4, 0.14, 0.24, bend=0.12)
    b.early_echo((0.11, 0.26), (0.34, 0.18), cutoff_hz=1600.0)
    b.muffle(2400.0)


def chasm_gust(b: BiomeBed, k: int) -> None:
    """Hollow distant ravine wind gust sweeping icy cliffs."""
    d = (1.65, 1.95, 1.45, 1.78)[k]
    b.rub(0.0, d, [(220, 740, 420, 180), (185, 620, 340, 150), (260, 860, 490, 210), (205, 680, 380, 165)][k],
          0.72, apex=0.42, width=1.9, rough=22)
    b.whistle_sweep(0.14, d * 0.78, (480, 410, 560, 440)[k],
                    (920, 780, 1080, 840)[k], (420, 360, 490, 390)[k], 0.22, apex=0.46)
    b.early_echo((0.12, 0.27), (0.28, 0.14), cutoff_hz=1800.0)
    b.muffle(2600.0)


def crystal_shift(b: BiomeBed, k: int) -> None:
    """Distant muffled frost needles settling softly across ice shelves."""
    b.shard_cascade(0.02, (0.55, 0.72, 0.44, 0.62)[k], (6, 8, 5, 7)[k], 1600, 3800, 0.48, bounces=2)
    b.early_echo((0.08, 0.18), (0.32, 0.16), cutoff_hz=2400.0)
    b.muffle(3400.0)


# =============================================================================
# 2B. GLACIER SOVEREIGN BOSS (Pale Gorge — 8 bespoke spatial SFX cues)
# =============================================================================

def sovereign_spear_rise(b: BiomeBed, k: int) -> None:
    """40 jagged icicle spears ripping violently out of chasm ice walls."""
    d = (1.18, 1.32, 1.06, 1.24)[k]
    # Sub-glacial ice-wall heave & ripping fracture
    b.sub_drop(0.0, 0.56, (104.0, 90.0, 116.0, 96.0)[k], (36.0, 32.0, 40.0, 34.0)[k], 0.92, bend_tau=0.075)
    b.rub(0.0, d, [(220.0, 1450.0, 3400.0, 1650.0), (190.0, 1220.0, 2950.0, 1400.0),
                   (260.0, 1680.0, 3800.0, 1850.0), (205.0, 1340.0, 3150.0, 1520.0)][k],
          0.74, apex=0.58, width=1.9, rough=155)
    # Rapid accelerating chorus of jagged icicle spears tearing loose from walls
    n_spears = (15, 18, 13, 16)[k]
    for j in range(n_spears):
        p = (j / max(n_spears - 1, 1)) ** 1.15
        t_s = 0.015 + p * (d * 0.82) + b.r.uniform(0.0, 0.028)
        hz_ice = b.r.uniform(180.0, 390.0) * (0.85 + 0.35 * p)
        hz_crys = b.r.uniform(980.0, 2650.0) * (0.78 + 0.52 * p)
        g = (0.34 + 0.32 * p) * b.r.uniform(0.8, 1.12)
        b.hit(t_s, "ice_mass", hz_ice, 0.062, g, bend=0.14, max_dur=0.36)
        b.hit(t_s + 0.004, "crystal", hz_crys, 0.072, g * 0.72, bend=0.015, max_dur=0.40)
        b.grain(t_s, 0.014, 1200.0, 6800.0, g * 0.78)
    b.shard_cascade(0.10, d * 0.84, (12, 16, 10, 14)[k], 1650.0, 4400.0, 0.38, bounces=2)
    b.early_echo((0.068, 0.155, 0.275), (0.30, 0.16, 0.08), cutoff_hz=2800.0)
    b.muffle(4800.0 if k == 3 else 5600.0)


def sovereign_spear_lock(b: BiomeBed, k: int) -> None:
    """Sharp tense 1.0s crystalline harmonic hum locking onto target."""
    lock_t = (0.86, 0.90, 0.83)[k]
    hum_d = lock_t + 0.012
    t = clock(hum_d)
    frac = t / max(t[-1], 1e-4)
    f0 = (392.0, 352.0, 432.0)[k]
    f1 = (784.0, 704.0, 864.0)[k]
    freq = f0 * ((f1 / f0) ** (frac ** 1.45))
    ph = TAU * np.cumsum(freq) / SR
    ph_d = TAU * np.cumsum(freq * 1.0065) / SR
    # Pure glassy crystalline harmonic chord (root + fifth + octave + shimmer 12th)
    chord = (
        0.72 * np.sin(ph)
        + 0.48 * np.sin(ph_d + 0.4)
        + 0.46 * np.sin(1.498 * ph + 0.8)
        + 0.36 * np.sin(2.004 * ph + 0.2)
        + 0.22 * np.sin(3.005 * ph + 1.1)
    )
    shimmer = 0.74 + 0.26 * np.sin(TAU * np.cumsum(7.0 + 18.0 * (frac ** 1.6)) / SR)
    env = envelope(t, [
        (0.0, 0.0), (0.10, 0.52), (0.62, 0.86), (0.88, 1.0), (0.96, 0.65), (1.0, 0.0)
    ])
    b.add(0.0, 0.62 * unit(chord) * shimmer * env)
    b.rub(0.02, lock_t * 0.92, (620.0, 2100.0, 3800.0), 0.28, apex=0.86, width=1.4, rough=68)
    # Razor-crisp crystalline lock-on SNAP right around 0.86s -> finishes cleanly ~1.04s
    b.grain(lock_t, 0.010, 1800.0, 8600.0, 0.94)
    b.hit(lock_t, "prism", (1568.0, 1408.0, 1728.0)[k], 0.056, 0.78, bend=0.005, max_dur=0.18)
    b.hit(lock_t + 0.012, "crystal", (2350.0, 2110.0, 2590.0)[k], 0.048, 0.64, bend=0.004, max_dur=0.17)
    b.hit(lock_t, "ice_mass", (380.0, 340.0, 420.0)[k], 0.036, 0.44, bend=0.05, max_dur=0.16)
    b.early_echo((0.042, 0.095), (0.20, 0.09), cutoff_hz=3200.0)
    b.muffle(5600.0 if k != 1 else 4800.0)


def sovereign_spear_fire(b: BiomeBed, k: int) -> None:
    """Supersonic crystalline lance volley whoosh & ice-pillar impact."""
    # Staggered supersonic volley launches
    launches = ((0.0, 0.048, 0.102), (0.0, 0.058, 0.118, 0.175),
                (0.0, 0.042, 0.088), (0.0, 0.052, 0.110))[k]
    for j, t_l in enumerate(launches):
        scale = 1.0 - 0.12 * j
        b.whistle_sweep(t_l, 0.24, (1320.0, 1140.0, 1480.0, 1220.0)[k] * (1.0 + 0.08 * j),
                        (4150.0, 3600.0, 4600.0, 3850.0)[k], (1480.0, 1280.0, 1680.0, 1380.0)[k],
                        0.48 * scale, apex=0.32)
        b.rub(t_l, 0.26, (720.0, 4200.0, 1250.0), 0.56 * scale, apex=0.30, width=1.55, rough=52)
        b.grain(t_l, 0.012, 2200.0, 8800.0, 0.52 * scale)
    # Devastating ice-pillar impale impact
    imp = (0.175, 0.215, 0.155, 0.195)[k]
    b.sub_drop(imp, 0.44, (128.0, 112.0, 142.0, 120.0)[k], (40.0, 36.0, 44.0, 38.0)[k], 0.98, bend_tau=0.048)
    b.grain(imp, 0.024, 920.0, 9400.0 if k < 3 else 5800.0, 0.96)
    b.hit(imp, "ice_mass", (245.0, 212.0, 282.0, 228.0)[k], 0.18, 0.88, bend=0.09, max_dur=0.78)
    b.hit(imp + 0.004, "prism", (1280.0, 1120.0, 1460.0, 1190.0)[k], 0.22, 0.62, bend=0.01, max_dur=0.74)
    b.shard_cascade(imp + 0.02, 0.56, (14, 18, 12, 16)[k], 1750.0, 4800.0, 0.52, bounces=3)
    b.early_echo((0.068, 0.155, 0.275), (0.28, 0.15, 0.07), cutoff_hz=2800.0)
    b.muffle(4600.0 if k == 3 else 5600.0)


def sovereign_monolith_roll(b: BiomeBed, k: int) -> None:
    """Heavy grinding tumbling ice-block roar & explosive ice shrapnel shotgun blast."""
    blast_t = (0.58, 0.66, 0.52, 0.62)[k]
    # Heavy grinding tumbling monolith rolling across glacier stone
    b.rub(0.0, blast_t + 0.08, (75.0, 340.0, 620.0, 280.0), 0.78, apex=0.72, width=2.1, rough=95)
    b.rub(0.02, blast_t, (620.0, 1950.0, 1120.0), 0.44, apex=0.68, width=1.7, rough=175)
    tumbles = ((0.02, 0.18, 0.36, 0.50), (0.02, 0.19, 0.38, 0.54),
               (0.02, 0.16, 0.32, 0.45), (0.02, 0.18, 0.37, 0.52))[k]
    for j, t_r in enumerate(tumbles):
        g = 0.48 + 0.12 * j
        b.hit(t_r, "rock", b.r.uniform(96.0, 152.0), 0.082, g, bend=0.16)
        b.hit(t_r + 0.006, "ice_mass", b.r.uniform(165.0, 260.0), 0.095, g * 0.85, bend=0.12)
        b.grain(t_r, 0.022, 420.0, 4200.0, g * 0.72)
    # Explosive ice-shrapnel shotgun blast detonation!
    b.sub_drop(blast_t, 0.62, (112.0, 96.0, 124.0, 104.0)[k], (32.0, 28.0, 36.0, 30.0)[k], 1.08, bend_tau=0.068)
    b.grain(blast_t, 0.042, 320.0, 9600.0 if k < 3 else 5800.0, 1.00)
    b.hit(blast_t, "ice_mass", (185.0, 160.0, 212.0, 172.0)[k], 0.22, 0.88, bend=0.14, max_dur=0.88)
    b.rub(blast_t, 0.82, (160.0, 1680.0, 720.0, 180.0), 0.76, apex=0.08, width=2.2, rough=140)
    b.grit(blast_t + 0.015, 0.74, (36, 44, 30, 40)[k], (1500.0, 7800.0 if k < 3 else 5200.0), 0.007, 0.56)
    b.shard_cascade(blast_t + 0.025, 0.86, (18, 22, 15, 20)[k], 1500.0, 5000.0, 0.56, bounces=3)
    b.early_echo((0.075, 0.172, 0.305), (0.30, 0.16, 0.08), cutoff_hz=2600.0)
    b.muffle(4500.0 if k == 3 else 5400.0)


def sovereign_black_ice(b: BiomeBed, k: int) -> None:
    """Arena-wide mirror black-ice flash-freeze crackle & crystalline buzzsaw whirr."""
    d = (1.68, 1.84, 1.54)[k]
    t = clock(d)
    frac = t / max(t[-1], 1e-4)
    # 1. Sub-zero flash-freeze floor pressure drop & propagating ice-lattice crackle
    b.sub_drop(0.0, 0.48, (92.0, 82.0, 102.0)[k], (36.0, 32.0, 40.0)[k], 0.82, bend_tau=0.09)
    b.rub(0.0, d * 0.86, (380.0, 2600.0, 4400.0, 1350.0), 0.58, apex=0.22, width=1.9, rough=185)
    b.grit(0.01, d * 0.80, (48, 58, 40)[k], (1800.0, 7600.0), 0.006, 0.52)
    b.shard_cascade(0.04, d * 0.72, (16, 20, 14)[k], 1700.0, 4600.0, 0.44, bounces=2)
    # 2. Crystalline buzzsaw spinning ice-disc whirr (sawtooth-harmonic FM/AM rotation)
    spin_hz = (24.0, 21.0, 27.0)[k] + (26.0, 22.0, 30.0)[k] * np.sin(np.pi * frac)
    spin_ph = TAU * np.cumsum(spin_hz) / SR
    disc_f = (680.0, 610.0, 750.0)[k] * (0.85 + 0.38 * np.sin(np.pi * frac)) * (1.0 + 0.025 * np.sin(spin_ph))
    d_ph = TAU * np.cumsum(disc_f) / SR
    saw_crys = (
        0.70 * np.sin(d_ph) + 0.52 * np.sin(1.505 * d_ph + 0.4)
        + 0.40 * np.sin(2.01 * d_ph) + 0.28 * np.sin(3.02 * d_ph + 0.8)
        + 0.18 * np.sin(4.03 * d_ph)
    )
    buzz_am = 0.52 + 0.48 * np.sin(spin_ph)
    env = envelope(t, [(0.0, 0.0), (0.14, 0.82), (0.48, 1.0), (0.82, 0.68), (1.0, 0.0)])
    b.add(0.04, 0.60 * unit(saw_crys) * buzz_am * env)
    b.early_echo((0.068, 0.155, 0.275), (0.28, 0.14, 0.07), cutoff_hz=2800.0)
    b.muffle(5200.0)


def sovereign_chakram_bounce(b: BiomeBed, k: int) -> None:
    """Razor spinning ice-chakram ricochet ping off glacier walls."""
    d = (0.58, 0.66, 0.52, 0.62)[k]
    # Razor ricochet impact transient + crystalline-steel ring
    b.grain(0.0, 0.012, 1600.0, 9200.0 if k < 3 else 6000.0, 0.92)
    hz = (1180.0, 1020.0, 1340.0, 1100.0)[k]
    b.hit(0.0, "prism", hz, 0.22, 0.82, bend=0.014, max_dur=0.62)
    b.hit(0.002, "iron", hz * 1.38, 0.16, 0.52, bend=0.010, max_dur=0.52)
    b.hit(0.001, "ice_mass", hz * 0.28, 0.055, 0.48, bend=0.08)
    # Rapid spinning chakram Doppler blade-whir leaving the wall
    t = clock(d)
    frac = t / max(t[-1], 1e-4)
    whir_hz = (34.0, 30.0, 38.0, 32.0)[k] * (1.0 - 0.22 * frac)
    whir_ph = TAU * np.cumsum(whir_hz) / SR
    ring_f = hz * (1.02 - 0.14 * frac) * (1.0 + 0.022 * np.sin(whir_ph))
    r_ph = TAU * np.cumsum(ring_f) / SR
    spin_ring = (np.sin(r_ph) + 0.45 * np.sin(2.01 * r_ph + 0.5)) * (0.58 + 0.42 * np.sin(whir_ph))
    b.add(0.006, 0.44 * unit(spin_ring) * np.exp(-t / (d * 0.40)) * (-np.expm1(-t / 0.003)))
    b.shard_cascade(0.012, 0.28, (6, 8, 5, 7)[k], 1900.0, 4800.0, 0.36, bounces=2)
    b.early_echo((0.058, 0.132), (0.26, 0.12), cutoff_hz=3000.0)
    b.muffle(4600.0 if k == 3 else 5600.0)


def sovereign_chasm_split(b: BiomeBed, k: int) -> None:
    """Colossal 60ft crystal blade cleave, glacier chasm tearing roar & tectonic slam-shut shockwave."""
    # Stage 1 (0.0..0.46s): Colossal 60ft crystal blade cleave
    b.rub(0.0, 0.46, (180.0, 1450.0, 3200.0, 620.0), 0.78, apex=0.46, width=2.0, rough=72)
    b.whistle_sweep(0.02, 0.42, (620.0, 540.0, 700.0)[k],
                    (2650.0, 2320.0, 2980.0)[k], (780.0, 680.0, 880.0)[k], 0.52, apex=0.48)
    cleave = (0.34, 0.38, 0.31)[k]
    b.sub_drop(cleave, 0.52, (118.0, 104.0, 130.0)[k], (36.0, 32.0, 40.0)[k], 0.96, bend_tau=0.065)
    b.hit(cleave, "prism", (740.0, 650.0, 830.0)[k], 0.26, 0.72, bend=0.03, max_dur=0.82)
    b.grain(cleave, 0.032, 620.0, 8400.0, 0.92)
    # Stage 2 (0.36..1.58s): Glacier chasm tearing open roar
    tear_d = (1.24, 1.32, 1.16)[k]
    b.rub(cleave + 0.02, tear_d, (58.0, 280.0, 540.0, 145.0), 0.86, apex=0.32, width=2.3, rough=52)
    b.rub(cleave + 0.04, tear_d * 0.92, (720.0, 2400.0, 960.0), 0.54, apex=0.28, width=1.9, rough=155)
    for j in range(6):
        t_f = cleave + 0.08 + j * (tear_d * 0.14)
        b.hit(t_f, "rock", b.r.uniform(76.0, 145.0), 0.11, 0.60, bend=0.18)
        b.hit(t_f + 0.01, "ice_mass", b.r.uniform(140.0, 285.0), 0.14, 0.66, bend=0.12)
        b.grain(t_f, 0.024, 480.0, 5800.0, 0.54)
    # Stage 3 (1.56..2.65s): Tectonic slam-shut shockwave!
    slam = cleave + tear_d - 0.06
    b.sub_drop(slam, 0.86, (94.0, 82.0, 104.0)[k], (28.0, 25.0, 31.0)[k], 1.15, bend_tau=0.12)
    b.hit(slam, "rock", (82.0, 72.0, 92.0)[k], 0.18, 0.88, bend=0.24, max_dur=0.72)
    b.hit(slam + 0.004, "ice_mass", (148.0, 130.0, 168.0)[k], 0.28, 0.88, bend=0.14, max_dur=0.95)
    b.grain(slam, 0.048, 120.0, 6800.0, 0.98)
    b.rub(slam + 0.01, 0.92, (72.0, 420.0, 180.0, 68.0), 0.82, apex=0.10, width=2.4, rough=48)
    b.shard_cascade(slam + 0.03, 0.86, (18, 22, 16)[k], 1450.0, 4600.0, 0.52, bounces=3)
    b.early_echo((0.088, 0.195, 0.345), (0.34, 0.18, 0.09), cutoff_hz=2400.0)
    b.muffle(5000.0)


def sovereign_prism_core(b: BiomeBed, k: int) -> None:
    """Magnetic crystal vortex pull, refracted prism frost-beam hum & blinding whiteout detonation."""
    # Stage 1 (0.0..0.95s): Magnetic crystal vortex suction pull
    pull_d = (0.94, 1.02, 0.88)[k]
    t1 = clock(pull_d)
    f1 = t1 / max(t1[-1], 1e-4)
    spin = TAU * np.cumsum(2.2 + 5.8 * (f1 ** 1.4)) / SR
    vortex_lo = b.band(len(t1), 65.0, 340.0) * (0.58 + 0.42 * np.sin(spin))
    vortex_hi = b.band(len(t1), 520.0, 2600.0) * (0.52 + 0.48 * np.sin(spin + 1.5))
    b.add(0.0, 0.64 * unit(0.62 * vortex_lo + 0.48 * vortex_hi) * envelope(
        t1, [(0.0, 0.0), (0.25, 0.48), (0.82, 1.0), (1.0, 0.45)]
    ))
    for j in range(7):
        tp = 0.06 + j * (pull_d * 0.12)
        b.hit(tp, "prism", (440.0, 392.0, 494.0)[k] * (1.0 + 0.16 * j), 0.12, 0.24 + 0.04 * j, bend=0.01)
    # Stage 2 (0.82..1.58s): Refracted prism frost-beam harmonic hum
    beam_t = pull_d - 0.10
    beam_d = (0.76, 0.82, 0.70)[k]
    t2 = clock(beam_d)
    f2 = t2 / max(t2[-1], 1e-4)
    base = (330.0, 294.0, 370.0)[k] * (1.0 + 0.18 * (f2 ** 1.6))
    ph = TAU * np.cumsum(base) / SR
    prism_hum = (
        0.74 * np.sin(ph) + 0.56 * np.sin(1.498 * ph + 0.3)
        + 0.48 * np.sin(2.005 * ph + 0.7) + 0.34 * np.sin(3.01 * ph + 1.1)
        + 0.20 * np.sin(4.51 * ph)
    )
    b.add(beam_t, 0.66 * unit(prism_hum) * envelope(
        t2, [(0.0, 0.0), (0.14, 0.84), (0.84, 1.0), (1.0, 0.0)]
    ))
    b.rub(beam_t, beam_d, (880.0, 2800.0, 4200.0), 0.46, apex=0.80, width=1.6, rough=88)
    # Stage 3 (1.50..2.65s): Blinding whiteout detonation!
    det = beam_t + beam_d - 0.06
    b.sub_drop(det, 0.82, (104.0, 92.0, 114.0)[k], (30.0, 27.0, 33.0)[k], 1.14, bend_tau=0.10)
    b.grain(det, 0.052, 180.0, 8800.0, 1.00)
    b.hit(det, "prism", (880.0, 784.0, 988.0)[k], 0.38, 0.76, bend=0.02, max_dur=0.95)
    b.hit(det + 0.004, "ice_mass", (175.0, 154.0, 196.0)[k], 0.26, 0.82, bend=0.12, max_dur=0.90)
    b.rub(det, 1.02, (110.0, 1650.0, 2800.0, 340.0), 0.88, apex=0.10, width=2.4, rough=64)
    b.shard_cascade(det + 0.02, 0.92, (20, 24, 18)[k], 1600.0, 5200.0, 0.56, bounces=3)
    b.early_echo((0.082, 0.185, 0.325), (0.32, 0.18, 0.09), cutoff_hz=2600.0)
    b.muffle(5400.0)


# =============================================================================
# 3. THE BRIARWOOD (Wilderness) — forest ambience + Watcher/Forest-Mob foley
# =============================================================================

def timber_creak(b: BiomeBed, k: int) -> None:
    """Ancient gnarled deadwood canopy bough groaning in night wind."""
    d = (1.10, 1.32, 0.92, 1.20)[k]
    hz = (118, 96, 134, 106)[k]
    b.throat(0.0, d, hz, hz * (0.82, 1.12, 0.88, 0.78)[k],
             [(260, 0.85, 3.4), (640, 0.56, 4.8), (1380, 0.26, 5.4)], 0.72, apex=0.38)
    b.hit(0.18, "timber", hz * 1.6, 0.06, 0.30, bend=0.16)
    b.rub(0.08, d * 0.72, (240, 560, 220), 0.30, apex=0.45, width=1.6, rough=52)
    b.muffle(2400.0)


def briar_rustle(b: BiomeBed, k: int) -> None:
    """Dry thorny briar twigs and nocturnal dead-leaf wind rustle."""
    d = (0.78, 0.96, 0.64, 0.86)[k]
    b.rub(0.0, d, [(420, 1650, 760, 320), (350, 1380, 620, 280),
                   (490, 1920, 880, 360), (380, 1520, 690, 300)][k],
          0.64, apex=0.34, width=1.8, rough=98)
    b.grit(0.04, d * 0.82, (16, 22, 12, 18)[k], (900, 3600), 0.009, 0.34)
    b.muffle(3200.0)


def wood_call(b: BiomeBed, k: int) -> None:
    """Distant muffled night-owl / hollow dark-wood echo."""
    d = (0.92, 1.08, 0.78, 1.00)[k]
    f0 = (390, 345, 430, 365)[k]
    t = clock(d)
    f = f0 * (1.0 - 0.10 * np.sin(np.pi * (t / d)) - 0.06 * (t / d))
    ph = TAU * np.cumsum(f) / SR
    coo = (np.sin(ph) + 0.18 * np.sin(2.0 * ph + 0.3)) * envelope(
        t, [(0.0, 0.0), (0.12, 0.9), (0.32, 0.65), (0.54, 1.0), (0.85, 0.4), (1.0, 0.0)]
    )
    b.add(0.04, 0.74 * coo)
    b.rub(0.02, d, (280, 520, 260), 0.16, apex=0.45, width=1.4, rough=18)
    b.early_echo((0.14, 0.32), (0.38, 0.18), cutoff_hz=1200.0)
    b.muffle(1800.0)


def root_slam(b: BiomeBed, k: int) -> None:
    """Gallowsroot massive gnarled timber earth-slam + dry branch snap."""
    b.sub_drop(0.0, (0.42, 0.48, 0.36, 0.45)[k], (96, 82, 108, 88)[k], (34, 30, 38, 32)[k], 0.94)
    b.hit(0.0, "timber", (128, 108, 146, 116)[k], 0.11, 0.84, bend=0.14, max_dur=0.58)
    b.hit(0.008, "rock", (142, 120, 162, 130)[k], 0.06, 0.56, bend=0.18)
    b.grain(0.0, 0.024, 280, 4200, 0.82)
    b.hit(0.028, "bone", (380, 320, 430, 350)[k], 0.024, 0.38, bend=0.06)
    b.rub(0.015, 0.34, (220, 880, 280), 0.46, apex=0.14, width=1.8, rough=130)
    b.grit(0.02, 0.30, (16, 22, 12, 18)[k], (650, 3400), 0.010, 0.38)
    if k >= 2:
        b.muffle(3800.0 if k == 2 else 4800.0)


def warden_scrape(b: BiomeBed, k: int) -> None:
    """Hollow Warden eerie deadwood-bark & iron cage-lantern windup scrape."""
    d = (0.46, 0.54, 0.40, 0.50)[k]
    b.rub(0.0, d, [(320, 1350, 520), (260, 1120, 440), (380, 1580, 620), (290, 1240, 480)][k],
          0.62, apex=0.38, width=1.55, rough=140)
    b.hit(0.04, "timber", (185, 158, 212, 170)[k], 0.065, 0.46, bend=0.12)
    b.hit(0.11, "chain", (680, 590, 770, 630)[k], 0.045, 0.34, bend=0.008)
    b.throat(0.02, d * 0.85, (124, 106, 142, 114)[k], (88, 76, 102, 82)[k],
             [(340, 0.72, 3.2), (820, 0.48, 4.0)], 0.40, apex=0.35)
    b.muffle(4200.0)


def stalker_hiss(b: BiomeBed, k: int) -> None:
    """Ossuary Stalker dry rattling bone-rush lunging hiss."""
    d = (0.34, 0.40, 0.28, 0.36)[k]
    b.rub(0.0, d, [(680, 2650, 960), (540, 2200, 780), (820, 3100, 1120), (610, 2400, 860)][k],
          0.62, apex=0.24, width=1.6, rough=145)
    for j in range(4):
        b.hit(0.01 + j * 0.045, "bone", b.r.uniform(540, 980), 0.016, 0.38 * (0.82 ** j), bend=0.04)
    b.grain(0.02, 0.016, 950, 4800, 0.56)
    b.muffle(4600.0)


# =============================================================================
# 4. THE HOLLOW BENEATH (Caves) — echoing drips, ocular chitin & demon foley
# =============================================================================

def cave_drip(b: BiomeBed, k: int) -> None:
    """Resonant subterranean water droplet plop echoing through stone cavern."""
    for j in range(1 if k != 1 else 2):
        t0 = 0.02 + j * 0.26
        t = clock(0.068)
        f0 = (880, 740, 1040, 680, 950)[k] * (1.0 if j == 0 else 1.18)
        # Classic Minnaert rising-bubble droplet chirp
        freq = f0 * (1.0 + 0.62 * (t / t[-1]) ** 1.4)
        ph = TAU * np.cumsum(freq) / SR
        drop = np.sin(ph) * (-np.expm1(-t / 0.0012)) * np.exp(-t / 0.016)
        b.add(t0, 0.88 * drop * (1.0 if j == 0 else 0.62))
        b.grain(t0, 0.004, 1400, 4200, 0.22)
    b.early_echo((0.095, 0.215, 0.360), (0.44, 0.24, 0.12), cutoff_hz=2200.0)
    b.muffle(3400.0)


def rock_tumble(b: BiomeBed, k: int) -> None:
    """Distant cavern shale pebbles shifting and tumbling in stone darkness."""
    t_r = 0.02
    for j in range((7, 10, 6, 8)[k]):
        hz = b.r.uniform(210, 620)
        b.hit(t_r, "rock", hz, 0.032, 0.46 * (0.86 ** j), bend=0.12)
        b.grain(t_r, 0.010, 420, 3200, 0.38 * (0.86 ** j))
        t_r += b.r.uniform(0.045, 0.135)
    b.early_echo((0.09, 0.22), (0.36, 0.18), cutoff_hz=2000.0)
    b.muffle(3000.0)


def cave_moan(b: BiomeBed, k: int) -> None:
    """Deep hollow subterranean tunnel draft sighing through arches."""
    d = (1.60, 1.90, 1.40, 1.72)[k]
    b.rub(0.0, d, [(95, 340, 190, 88), (82, 285, 160, 74), (112, 395, 220, 102), (88, 310, 175, 80)][k],
          0.74, apex=0.44, width=1.9, rough=16)
    b.throat(0.12, d * 0.78, (118, 98, 134, 108)[k], (92, 78, 104, 84)[k],
             [(210, 0.80, 3.6), (480, 0.42, 4.8)], 0.34, apex=0.48)
    b.early_echo((0.14, 0.31), (0.36, 0.18), cutoff_hz=1400.0)
    b.muffle(1800.0)


def ocular_chitter(b: BiomeBed, k: int) -> None:
    """Ocular Spider crisp chitinous mandible click-clack chitter."""
    t_c = 0.0
    clicks = (5, 7, 4, 6, 5)[k]
    for j in range(clicks):
        hz = b.r.uniform(760, 1520) * (0.86 if k >= 3 else 1.0)
        b.hit(t_c, "chitin", hz, 0.016, 0.62 * (0.88 ** j), bend=0.05)
        b.grain(t_c, 0.006, 1200, 5800, 0.44 * (0.88 ** j))
        t_c += b.r.uniform(0.028, 0.058)
    b.rub(0.01, t_c + 0.08, (640, 1850, 740), 0.28, apex=0.28, width=1.5, rough=155)
    b.early_echo((0.065, 0.14), (0.24, 0.10), cutoff_hz=2600.0)
    b.muffle(4400.0 if k >= 3 else 5800.0)


def ocular_gaze(b: BiomeBed, k: int) -> None:
    """Ocular Spider ominous resonant eye-beam charge-thrum."""
    d = (0.72, 0.84, 0.62, 0.78)[k]
    f0 = (165, 142, 188, 154)[k]
    t = clock(d)
    f = f0 * (1.0 + 0.55 * (t / d) ** 1.6)
    ph = TAU * np.cumsum(f) / SR
    hum = (0.68 * np.sin(ph) + 0.36 * np.sin(1.5 * ph + 0.4) + 0.22 * np.sin(2.01 * ph))
    env = envelope(t, [(0.0, 0.0), (0.20, 0.62), (0.74, 1.0), (0.90, 0.48), (1.0, 0.0)])
    b.add(0.0, 0.72 * hum * env)
    b.rub(0.02, d, (480, 2200, 1200), 0.34, apex=0.72, width=1.6, rough=68)
    b.early_echo((0.075, 0.165), (0.28, 0.14), cutoff_hz=2400.0)
    b.muffle(4200.0)


def ocular_leap(b: BiomeBed, k: int) -> None:
    """Ocular Spider elastic chitinous launch thump + air zip."""
    d = (0.34, 0.40, 0.29, 0.36)[k]
    b.sub_drop(0.0, 0.16, (162, 138, 186, 150)[k], (58, 50, 68, 54)[k], 0.78, bend_tau=0.026)
    b.hit(0.0, "chitin", (640, 540, 740, 590)[k], 0.022, 0.54, bend=0.06)
    b.hit(0.018, "chitin", (820, 700, 940, 760)[k], 0.018, 0.38, bend=0.04)
    b.rub(0.01, d, (380, 1850, 680), 0.54, apex=0.25, width=1.6, rough=90)
    b.muffle(4400.0)


def demon_snarl(b: BiomeBed, k: int) -> None:
    """Low muffled subterranean cavern demon guttural snarl (warm & heavy, never piercing)."""
    d = (0.54, 0.64, 0.46, 0.58, 0.50)[k]
    f0 = (96, 82, 112, 76, 89)[k]
    b.throat(0.0, d, f0, f0 * (0.68, 0.62, 0.74, 0.65, 0.70)[k],
             [(210, 0.92, 2.4), (560, 0.66, 3.0), (1180, 0.34, 3.8)], 0.84, apex=0.30)
    b.rub(0.01, d * 0.85, (180, 720, 290), 0.44, apex=0.28, width=1.8, rough=115)
    b.early_echo((0.08, 0.18), (0.32, 0.15), cutoff_hz=1800.0)
    b.muffle(2800.0 if k >= 3 else 3600.0)


# =============================================================================
# 5. BLACK SANCTUARY (Volcanic Cathedral) — magma, obsidian & caldera foley
# =============================================================================

def magma_bubble(b: BiomeBed, k: int) -> None:
    """Thick molten lava blister swelling and popping deep in caldera."""
    d = (0.48, 0.58, 0.42, 0.54, 0.46)[k]
    b.sub_drop(0.04, 0.24, (118, 98, 136, 90, 108)[k], (46, 40, 52, 36, 42)[k], 0.82, bend_tau=0.048)
    b.splash(0.02, d * 0.86, (9, 12, 7, 11, 8)[k], 160, 780, 0.66, spray_amp=0.30)
    b.rub(0.06, d * 0.75, (280, 960, 320), 0.38, apex=0.26, width=1.8, rough=95)
    b.early_echo((0.10, 0.24), (0.34, 0.16), cutoff_hz=1600.0)
    b.muffle(2400.0)


def obsidian_crack(b: BiomeBed, k: int) -> None:
    """Thermal stress fracture cracking across cooled volcanic glass pillars."""
    b.grain(0.0, 0.014, 950, 5600, 0.84)
    b.hit(0.0, "obsidian", (520, 440, 620, 480)[k], 0.085, 0.76, bend=0.08, max_dur=0.45)
    b.hit(0.018, "obsidian", (940, 790, 1120, 860)[k], 0.062, 0.52, bend=0.05, max_dur=0.38)
    b.hit(0.045, "rock", (260, 220, 310, 240)[k], 0.055, 0.44, bend=0.14)
    b.early_echo((0.09, 0.21), (0.36, 0.18), cutoff_hz=2600.0)
    b.muffle(4200.0)


def sanctuary_toll(b: BiomeBed, k: int) -> None:
    """Distant deep muffled dark-obsidian cathedral bell tremor."""
    d = (2.10, 2.40, 1.85, 2.25)[k]
    hz = (110.0, 98.0, 123.5, 103.8)[k]
    b.hit(0.02, "bell", hz, 0.78, 0.82, bend=0.008, max_dur=d)
    b.hit(0.03, "anchor", hz * 0.5, 0.65, 0.44, bend=0.01, max_dur=d * 0.9)
    b.early_echo((0.14, 0.34, 0.58), (0.42, 0.24, 0.12), cutoff_hz=1500.0)
    b.muffle(2200.0)


def brimstone_charge(b: BiomeBed, k: int) -> None:
    """Brimstone Ram volcanic snort + scorching slag-stone scrape."""
    d = (0.72, 0.84, 0.64, 0.78)[k]
    b.throat(0.0, d * 0.58, (94, 78, 108, 86)[k], (56, 48, 66, 52)[k],
             [(210, 0.88, 2.2), (620, 0.68, 2.9), (1320, 0.36, 3.6)], 0.82, apex=0.28)
    b.hit(0.07, "rock", (145, 122, 168, 132)[k], 0.065, 0.64, bend=0.16)
    b.rub(0.08, d - 0.08, (320, 1680, 560), 0.66, apex=0.26, width=1.8, rough=175)
    b.grit(0.09, d * 0.78, (26, 34, 20, 30)[k], (1100, 5200), 0.009, 0.42)
    b.early_echo((0.085, 0.19), (0.28, 0.14), cutoff_hz=2200.0)
    b.muffle(4200.0)


def magma_erupt(b: BiomeBed, k: int) -> None:
    """Pressurized caldera vent eruption whoosh + heavy molten slag splash."""
    d = (0.86, 0.98, 0.74, 0.92)[k]
    b.sub_drop(0.0, 0.42, (112, 94, 128, 102)[k], (36, 32, 42, 34)[k], 0.92, bend_tau=0.065)
    b.rub(0.0, d, (140, 1180, 520, 180), 0.74, apex=0.16, width=2.1, rough=95)
    b.splash(0.03, d * 0.82, (18, 24, 14, 20)[k], 240, 1480, 0.56, spray_amp=0.45)
    b.early_echo((0.095, 0.22), (0.30, 0.15), cutoff_hz=2000.0)
    b.muffle(3800.0)


def salamander_hiss(b: BiomeBed, k: int) -> None:
    """Magma Salamander sizzling steam-hiss lunge."""
    d = (0.36, 0.42, 0.30, 0.38)[k]
    b.rub(0.0, d, [(1250, 3850, 1420), (1020, 3250, 1180), (1480, 4450, 1680), (1140, 3550, 1300)][k],
          0.66, apex=0.22, width=1.65, rough=150)
    b.hit(0.012, "hide", (165, 142, 188, 152)[k], 0.028, 0.44, bend=0.35)
    b.grit(0.015, d * 0.80, (18, 24, 14, 20)[k], (1800, 6400), 0.007, 0.34)
    b.muffle(4600.0)


# =============================================================================
# 6. THE BLOOD PIT (Arena) — chains, pit wind, braziers & warhorn
# =============================================================================

def chain_rattle(b: BiomeBed, k: int) -> None:
    """Suspended heavy iron arena chains clinking against stone arches."""
    t_c = 0.02
    for j in range((6, 8, 5, 7)[k]):
        b.hit(t_c, "chain", b.r.uniform(580, 1280), 0.042, 0.48 * (0.86 ** j), bend=0.008)
        b.grain(t_c, 0.009, 850, 4200, 0.28 * (0.86 ** j))
        t_c += b.r.uniform(0.055, 0.135)
    b.early_echo((0.07, 0.16), (0.30, 0.14), cutoff_hz=2400.0)
    b.muffle(3600.0)


def pit_draft(b: BiomeBed, k: int) -> None:
    """Ominous low stone amphitheatre air swirl."""
    d = (1.35, 1.60, 1.18, 1.48)[k]
    b.rub(0.0, d, [(110, 420, 230, 95), (92, 355, 195, 80), (128, 480, 265, 110), (100, 385, 212, 88)][k],
          0.72, apex=0.40, width=2.0, rough=20)
    b.early_echo((0.08, 0.19), (0.28, 0.12), cutoff_hz=1600.0)
    b.muffle(2200.0)


def brazier_pop(b: BiomeBed, k: int) -> None:
    """Distant iron torch-bowl ember crackle & flame puff."""
    d = (0.48, 0.58, 0.40, 0.52)[k]
    b.rub(0.0, d, (240, 880, 310), 0.52, apex=0.22, width=1.8, rough=85)
    b.grit(0.02, d * 0.85, (14, 18, 10, 16)[k], (1100, 4800), 0.006, 0.54)
    b.muffle(3400.0)


def arena_horn(b: BiomeBed, k: int) -> None:
    """Grim low Blood Pit iron warhorn announcing the fight."""
    d = (1.65, 1.90, 1.48)[k]
    hz = (87.3, 82.4, 98.0)[k]
    b.foghorn(0.04, d * 0.90, hz, 0.90)
    b.foghorn(0.10, d * 0.80, hz * 1.498, 0.28)
    b.early_echo((0.09, 0.22), (0.32, 0.16), cutoff_hz=2000.0)
    b.muffle(3400.0)


# =============================================================================
# 7. FROST HOUND CRYSTALLINE VOICE (replaces loud dog whining in Pale Gorge!)
# =============================================================================

def frost_hound_snarl(b: BiomeBed, k: int) -> None:
    """Subtle muffled crystalline frost-jaw chitter & icy breath snarl (ZERO dog whining)."""
    d = (0.32, 0.38, 0.28, 0.35, 0.30)[k]
    # Low icy-chitin jaw rattle + breathy cold growl (no high whining formant!)
    b.throat(0.0, d * 0.82, (132, 114, 148, 104, 122)[k], (88, 76, 98, 72, 82)[k],
             [(280, 0.78, 2.6), (720, 0.52, 3.4), (1540, 0.26, 4.2)], 0.56, apex=0.28)
    # Brittle frost-fang click & cold air puff
    b.hit(0.025, "crystal", (1420, 1240, 1620, 1120, 1340)[k], 0.024, 0.30, bend=0.01)
    b.hit(0.068, "ice_mass", (380, 330, 440, 300, 360)[k], 0.028, 0.36, bend=0.08)
    b.rub(0.01, d, (480, 1750, 620), 0.44, apex=0.26, width=1.6, rough=125)
    b.early_echo((0.055, 0.12), (0.20, 0.09), cutoff_hz=2200.0)
    b.muffle(3000.0)


def frost_hound_death(b: BiomeBed, k: int) -> None:
    """Short muted brittle frost-snuff / hollow crystalline crack (complements shard_shatter)."""
    d = (0.26, 0.31, 0.22, 0.28, 0.24)[k]
    b.hit(0.0, "ice_mass", (320, 275, 365, 250, 300)[k], 0.048, 0.62, bend=0.10)
    b.hit(0.012, "crystal", (1280, 1100, 1480, 980, 1180)[k], 0.036, 0.42, bend=0.015)
    b.rub(0.006, d, (420, 1380, 360), 0.52, apex=0.16, width=1.7, rough=140)
    b.throat(0.004, d * 0.65, (148, 126, 164, 118, 138)[k], (68, 58, 76, 54, 64)[k],
             [(260, 0.72, 2.8), (640, 0.40, 3.6)], 0.38, apex=0.18)
    b.muffle(2800.0)


def rime_whip(b: BiomeBed, k: int) -> None:
    """Razor-sharp crystalline ice-tendril whip-crack + shimmering frost-cord lash."""
    d = (0.44, 0.50, 0.38, 0.47, 0.41)[k]
    # Rapid accelerating whip-cord whistle sweep
    b.rub(0.0, d * 0.68, [(480, 3800, 1400), (410, 3200, 1150), (580, 4400, 1650),
                          (380, 2850, 1020), (450, 3500, 1280)][k],
          0.66, apex=0.42, width=1.5, rough=85)
    b.whistle_sweep(0.01, d * 0.62, (920, 780, 1080, 720, 860)[k],
                    (3650, 3100, 4200, 2750, 3380)[k], (1450, 1220, 1680, 1100, 1340)[k], 0.48, apex=0.48)
    # Supersonic crystalline ice-whip SNAP at apex!
    crack = (0.145, 0.168, 0.125, 0.155, 0.138)[k]
    b.grain(crack, 0.012, 1600, 9600 if k < 3 else 5600, 0.96)
    b.hit(crack, "crystal", (1950, 1640, 2280, 1420, 1780)[k], 0.048, 0.68, bend=0.012)
    b.hit(crack + 0.004, "ice_mass", (420, 355, 490, 320, 385)[k], 0.036, 0.44, bend=0.08)
    b.shard_cascade(crack + 0.015, d * 0.56, (8, 11, 6, 9, 7)[k], 2100, 5400 if k < 3 else 3800, 0.42, bounces=2)
    b.early_echo((0.062, 0.14), (0.24, 0.11), cutoff_hz=2800.0)
    if k >= 3:
        b.muffle(4400.0 if k == 3 else 5600.0)


def rime_swipe(b: BiomeBed, k: int) -> None:
    """Close-range frozen-timber claw slash + brittle ice-knuckle snap."""
    d = (0.28, 0.32, 0.24, 0.30)[k]
    b.rub(0.0, d, [(360, 1950, 720), (300, 1650, 600), (420, 2280, 840), (330, 1800, 660)][k],
          0.66, apex=0.28, width=1.6, rough=120)
    b.hit(0.035, "timber", (290, 245, 335, 265)[k], 0.038, 0.52, bend=0.12)
    b.hit(0.042, "crystal", (1580, 1340, 1840, 1460)[k], 0.030, 0.42, bend=0.01)
    b.grain(0.038, 0.012, 950, 5800, 0.62)
    if k >= 2:
        b.muffle(4200.0)


def rime_sapling_chatter(b: BiomeBed, k: int) -> None:
    """Hollow resonant frozen-wood rattle / creaking ice-bark vocalization (zero whining)."""
    d = (0.36, 0.42, 0.30, 0.39, 0.33)[k]
    hz = (155, 132, 178, 122, 144)[k]
    b.throat(0.0, d * 0.85, hz, hz * (0.76, 1.12, 0.82, 0.72, 0.90)[k],
             [(310, 0.82, 3.6), (760, 0.52, 4.4), (1420, 0.24, 5.0)], 0.58, apex=0.32)
    for j in range(3):
        b.hit(0.02 + j * 0.062, "timber", b.r.uniform(220, 420), 0.028, 0.44 * (0.82 ** j), bend=0.10)
        b.hit(0.028 + j * 0.062, "crystal", b.r.uniform(1180, 1920), 0.022, 0.26 * (0.82 ** j), bend=0.01)
    b.early_echo((0.06, 0.13), (0.22, 0.10), cutoff_hz=2200.0)
    b.muffle(3200.0)


def rime_sapling_death(b: BiomeBed, k: int) -> None:
    """Hollow frozen-sapling crack & tumbling ice-bark collapse."""
    d = (0.48, 0.56, 0.40, 0.52, 0.44)[k]
    b.hit(0.0, "timber", (185, 158, 212, 145, 172)[k], 0.075, 0.72, bend=0.14)
    b.hit(0.012, "ice_mass", (295, 250, 340, 230, 275)[k], 0.065, 0.58, bend=0.10)
    b.grain(0.008, 0.018, 820, 5200, 0.68)
    b.shard_cascade(0.04, d * 0.75, (7, 9, 5, 8, 6)[k], 1400, 3800, 0.44, bounces=2)
    b.early_echo((0.07, 0.16), (0.24, 0.12), cutoff_hz=2200.0)
    b.muffle(3400.0)


# =============================================================================
# 7B. ROTTEN SEA CAPTAIN BOSS VOICE (brine-soaked pirate snarls & drowned death)
# =============================================================================

def sea_captain_attack(b: BiomeBed, k: int) -> None:
    """Deep raspy brine-soaked undead pirate captain battle snarl/shout (warmly muffled ~3.6 kHz)."""
    if k == 1:
        # Two-syllable aggressive deck-command bark ("GRR-KAAH!")
        b.brine_roar(
            0.0, 0.24, [(0.0, 78.0), (0.55, 108.0), (1.0, 74.0)],
            [(290.0, 0.88, 2.5), (760.0, 0.72, 3.0), (1680.0, 0.40, 3.8)],
            [(250.0, 0.85, 2.6), (620.0, 0.64, 3.2), (1420.0, 0.34, 4.0)],
            0.78, gurgle_hz=28.0, gurgle_depth=0.34, bubbles=6, fry=0.40,
            env_points=[(0.0, 0.0), (0.14, 1.0), (0.72, 0.76), (1.0, 0.0)],
        )
        b.brine_roar(
            0.22, 0.56, [(0.0, 96.0), (0.24, 126.0), (0.64, 92.0), (1.0, 62.0)],
            [(340.0, 0.92, 2.4), (920.0, 0.82, 3.0), (1920.0, 0.46, 3.6)],
            [(240.0, 0.88, 2.6), (640.0, 0.64, 3.2), (1380.0, 0.30, 4.0)],
            0.94, gurgle_hz=24.0, gurgle_depth=0.32, bubbles=11, fry=0.44,
        )
        b.rub(0.02, 0.72, (240.0, 960.0, 360.0), 0.34, apex=0.38, width=1.8, rough=118)
    else:
        d = (0.78, 0.78, 0.84, 0.62, 0.90)[k]
        f_curves = {
            0: [(0.0, 82.0), (0.22, 118.0), (0.58, 96.0), (1.0, 64.0)],
            2: [(0.0, 68.0), (0.36, 108.0), (0.72, 86.0), (1.0, 62.0)],
            3: [(0.0, 96.0), (0.18, 126.0), (0.54, 88.0), (1.0, 58.0)],
            4: [(0.0, 76.0), (0.26, 104.0), (0.64, 82.0), (1.0, 54.0)],
        }[k]
        f_start = {
            0: [(310.0, 0.92, 2.4), (860.0, 0.80, 3.0), (1860.0, 0.44, 3.8)],
            2: [(260.0, 0.94, 2.4), (720.0, 0.76, 3.0), (1620.0, 0.42, 3.8)],
            3: [(350.0, 0.90, 2.5), (960.0, 0.82, 3.2), (1980.0, 0.46, 3.8)],
            4: [(250.0, 0.95, 2.3), (680.0, 0.78, 2.9), (1520.0, 0.38, 3.8)],
        }[k]
        f_end = [
            (220.0, 0.88, 2.6), (560.0, 0.62, 3.2), (1240.0, 0.28, 4.0)
        ]
        b.brine_roar(
            0.0, d, f_curves, f_start, f_end, 0.94,
            gurgle_hz=(23.0, 24.0, 20.5, 29.0, 18.5)[k],
            gurgle_depth=(0.30, 0.32, 0.34, 0.36, 0.32)[k],
            bubbles=(12, 12, 14, 10, 15)[k],
            fry=(0.40, 0.42, 0.46, 0.38, 0.44)[k],
        )
        b.rub(0.01, d * 0.90, (220.0, 880.0, 310.0), 0.36, apex=0.26, width=1.8, rough=122)
    b.early_echo((0.058, 0.132, 0.228), (0.26, 0.14, 0.06), cutoff_hz=2000.0)
    b.muffle((3600.0, 3550.0, 3450.0, 3600.0, 3400.0)[k], order=3)


def sea_captain_death(b: BiomeBed, k: int) -> None:
    """Dramatic hollow collapsing drowned-admiral death groan fading into bubbling water."""
    groan_d = (1.52, 1.68, 1.40, 1.58)[k]
    f_curves = (
        [(0.0, 108.0), (0.10, 118.0), (0.38, 78.0), (0.72, 54.0), (1.0, 42.0)],
        [(0.0, 96.0), (0.12, 104.0), (0.42, 70.0), (0.76, 48.0), (1.0, 38.0)],
        [(0.0, 116.0), (0.09, 124.0), (0.34, 84.0), (0.68, 58.0), (1.0, 46.0)],
        [(0.0, 102.0), (0.14, 110.0), (0.40, 74.0), (0.74, 52.0), (1.0, 40.0)],
    )[k]
    b.brine_roar(
        0.0, groan_d, f_curves,
        [(360.0, 0.90, 2.5), (860.0, 0.78, 3.0), (1720.0, 0.40, 3.8)],
        [(200.0, 0.92, 2.8), (460.0, 0.62, 3.4), (960.0, 0.24, 4.2)],
        0.94, gurgle_hz=(19.0, 17.5, 21.0, 18.5)[k], gurgle_depth=0.36,
        bubbles=(16, 18, 14, 17)[k], fry=0.45,
        env_points=[(0.0, 0.0), (0.06, 0.96), (0.24, 1.0), (0.58, 0.72), (0.84, 0.34), (1.0, 0.0)],
    )
    # Hollow drowned chest-cavity collapse undertone
    b.sub_drop(0.02, 0.68, (112.0, 98.0, 120.0, 106.0)[k], (40.0, 36.0, 44.0, 38.0)[k],
               0.42, bend_tau=0.18)
    # Subtle waterlogged coat/iron slump into dark seawater
    slump = (0.46, 0.54, 0.42, 0.50)[k]
    b.hit(slump, "hide", (94.0, 84.0, 102.0, 88.0)[k], 0.06, 0.36, bend=0.42)
    b.hit(slump + 0.04, "chain", b.r.uniform(580.0, 920.0), 0.042, 0.22, bend=0.008)
    # Fading into rising bubbling seawater as the admiral sinks
    bub_start = slump + 0.06
    bub_dur = (1.42, 1.56, 1.32, 1.48)[k]
    b.rub(bub_start, bub_dur, (130.0, 520.0, 220.0, 95.0), 0.42, apex=0.28, width=2.0, rough=42)
    for p in np.sort(b.r.random((32, 38, 28, 35)[k])):
        tb = bub_start + p * bub_dur * 0.94
        if tb + 0.06 >= 2.75:
            break
        bt = clock(b.r.uniform(0.018, 0.056))
        hz = b.r.uniform(210.0, 1280.0) * (0.72 + 0.55 * p)
        chirp = b.r.uniform(0.32, 0.78)
        ph = TAU * hz * (bt + chirp * bt * bt / max(bt[-1], 1e-4))
        pop = np.sin(ph) * (np.maximum(0.0, np.sin(np.pi * bt / max(bt[-1], 1e-4))) ** 1.2) * np.exp(-bt / (0.012 + 0.012 * (1.0 - p)))
        b.add(tb, 0.42 * pop * (1.0 - 0.55 * p))
    b.early_echo((0.082, 0.185, 0.320), (0.30, 0.16, 0.08), cutoff_hz=1800.0)
    b.muffle(3400.0, order=3)


# =============================================================================
# 7C. ALL BIOME CREATURE & BOSS SPATIAL VOICE BANKS (16 families, warmly muffled)
# =============================================================================

def hollow_warden_attack(b: BiomeBed, k: int) -> None:
    """Hollow creaking ironwood timber groan + dry bone/bark rasp."""
    d = (0.56, 0.66, 0.48, 0.60)[k]
    hz = (108.0, 92.0, 122.0, 98.0)[k]
    b.formant_voice(
        0.0, d, [(0.0, hz), (0.32, hz * 1.18), (0.76, hz * 0.84), (1.0, hz * 0.72)],
        [(240.0, 0.90, 3.6), (580.0, 0.68, 4.6), (1240.0, 0.36, 5.2)],
        [(205.0, 0.88, 3.8), (470.0, 0.58, 4.8), (980.0, 0.24, 5.4)],
        0.84, breath=0.45, fry=0.36, trem_hz=14.0, trem_depth=0.22,
    )
    for j in range(3):
        b.hit(0.03 + j * 0.09, "timber", b.r.uniform(190.0, 360.0), 0.048, 0.42 * (0.82 ** j), bend=0.14)
        b.hit(0.05 + j * 0.09, "bone", b.r.uniform(480.0, 820.0), 0.020, 0.26 * (0.82 ** j), bend=0.05)
    b.rub(0.02, d * 0.85, (240.0, 760.0, 280.0), 0.32, apex=0.34, width=1.6, rough=110)
    b.early_echo((0.062, 0.138), (0.24, 0.11), cutoff_hz=1900.0)
    b.muffle(3400.0, order=3)


def hollow_warden_death(b: BiomeBed, k: int) -> None:
    """Dry splintering ironwood crack & hollow rattling timber/bone collapse."""
    d = (0.78, 0.90, 0.68, 0.84)[k]
    b.hit(0.0, "timber", (165.0, 142.0, 186.0, 152.0)[k], 0.095, 0.84, bend=0.16)
    b.grain(0.004, 0.020, 480.0, 3800.0, 0.72)
    b.formant_voice(
        0.02, d * 0.72, [(0.0, 118.0), (0.45, 76.0), (1.0, 52.0)],
        [(250.0, 0.88, 3.6), (600.0, 0.56, 4.4)],
        [(185.0, 0.86, 4.0), (410.0, 0.44, 4.8)],
        0.72, breath=0.52, fry=0.40,
        env_points=[(0.0, 0.0), (0.08, 0.95), (0.48, 0.62), (1.0, 0.0)],
    )
    t_r = 0.08
    for j in range((5, 7, 4, 6)[k]):
        b.hit(t_r, "bone" if j % 2 else "timber", b.r.uniform(260.0, 740.0), 0.032, 0.42 * (0.84 ** j), bend=0.08)
        t_r += b.r.uniform(0.065, 0.125)
    b.early_echo((0.072, 0.162), (0.26, 0.12), cutoff_hz=1800.0)
    b.muffle(3500.0, order=3)


def the_lich_attack(b: BiomeBed, k: int) -> None:
    """Echoing cavernous bone-chilling spectral hiss-incantation."""
    d = (0.88, 0.98, 0.78, 0.92, 0.84)[k]
    f0 = (148.0, 132.0, 164.0, 124.0, 140.0)[k]
    # Ghostly dark-whisper choir + raspy spectral vocal tract
    b.formant_voice(
        0.0, d, [(0.0, f0), (0.26, f0 * 1.24), (0.68, f0 * 0.92), (1.0, f0 * 0.74)],
        [(310.0, 0.82, 3.2), (1080.0, 0.86, 3.6), (2250.0, 0.54, 4.2)],
        [(240.0, 0.78, 3.4), (780.0, 0.72, 3.8), (1750.0, 0.42, 4.4)],
        0.88, breath=0.95, fry=0.32, tone_mix=0.32, tone_ratios=(0.5, 1.0, 1.189),
        trem_hz=16.0, trem_depth=0.20,
    )
    b.rub(0.02, d * 0.92, [(680.0, 2650.0, 1450.0), (540.0, 2300.0, 1180.0),
                           (820.0, 2950.0, 1620.0), (580.0, 2400.0, 1280.0),
                           (640.0, 2550.0, 1380.0)][k],
          0.56, apex=0.32, width=1.65, rough=95)
    for j in range(3):
        b.hit(0.06 + j * 0.14, "bone", b.r.uniform(520.0, 960.0), 0.022, 0.28 * (0.8 ** j), bend=0.04)
    b.early_echo((0.075, 0.168, 0.295, 0.440), (0.36, 0.22, 0.13, 0.07), cutoff_hz=2200.0)
    b.muffle(3700.0, order=3)


def the_lich_death(b: BiomeBed, k: int) -> None:
    """Dramatic shattering phylactery collapse & hollow spectral lich death-sigh."""
    d = (1.68, 1.84, 1.54, 1.76)[k]
    # Phylactery crystal vessel fracture + soul vacuum implosion
    b.hit(0.0, "prism", (1180.0, 1040.0, 1320.0, 1100.0)[k], 0.22, 0.78, bend=0.02, max_dur=0.72)
    b.grain(0.0, 0.024, 920.0, 5600.0, 0.88)
    b.sub_drop(0.04, 0.68, (116.0, 102.0, 128.0, 108.0)[k], (36.0, 32.0, 40.0, 34.0)[k], 0.78, bend_tau=0.14)
    b.shard_cascade(0.03, 0.82, (14, 18, 12, 16)[k], 1250.0, 3400.0, 0.54, bounces=3)
    # Hollow unraveling lich death-sigh fading into cold crypt stone
    b.formant_voice(
        0.08, d * 0.88, [(0.0, 192.0), (0.20, 158.0), (0.58, 92.0), (1.0, 56.0)],
        [(360.0, 0.86, 3.0), (1120.0, 0.80, 3.6), (2100.0, 0.44, 4.2)],
        [(200.0, 0.84, 3.6), (520.0, 0.56, 4.2), (1080.0, 0.22, 4.8)],
        0.92, breath=1.05, fry=0.38, tone_mix=0.28, tone_ratios=(0.5, 1.0, 1.189),
        env_points=[(0.0, 0.0), (0.08, 1.0), (0.38, 0.84), (0.76, 0.42), (1.0, 0.0)],
    )
    for j in range(5):
        b.hit(0.32 + j * 0.12, "bone", b.r.uniform(340.0, 820.0), 0.026, 0.34 * (0.82 ** j), bend=0.05)
    b.early_echo((0.088, 0.195, 0.345, 0.510), (0.36, 0.22, 0.13, 0.07), cutoff_hz=2000.0)
    b.muffle(3600.0, order=3)


def hell_goat_attack(b: BiomeBed, k: int) -> None:
    """Guttural volcanic cloven-beast snarl-bleat with tremolo rasp & cinder crackle."""
    d = (0.54, 0.64, 0.46, 0.58)[k]
    f0 = (132.0, 114.0, 148.0, 122.0)[k]
    b.formant_voice(
        0.0, d, [(0.0, f0 * 0.92), (0.24, f0 * 1.24), (0.68, f0 * 1.04), (1.0, f0 * 0.78)],
        [(360.0, 0.88, 2.5), (960.0, 0.84, 3.0), (1950.0, 0.46, 3.8)],
        [(280.0, 0.86, 2.8), (740.0, 0.70, 3.2), (1540.0, 0.32, 4.0)],
        0.92, breath=0.52, fry=0.42, trem_hz=(22.0, 19.5, 25.0, 21.0)[k], trem_depth=0.42,
    )
    b.grit(0.02, d * 0.82, (12, 16, 10, 14)[k], (1100.0, 3400.0), 0.008, 0.34)
    b.early_echo((0.064, 0.145), (0.24, 0.11), cutoff_hz=2000.0)
    b.muffle(3500.0, order=3)


def hell_goat_death(b: BiomeBed, k: int) -> None:
    """Falling guttural demon-goat groan collapsing into glowing cinder crumble."""
    d = (0.76, 0.88, 0.66, 0.82)[k]
    b.formant_voice(
        0.0, d * 0.76, [(0.0, 144.0), (0.22, 112.0), (0.65, 68.0), (1.0, 46.0)],
        [(340.0, 0.88, 2.6), (880.0, 0.76, 3.0), (1720.0, 0.36, 3.8)],
        [(210.0, 0.86, 3.0), (500.0, 0.52, 3.6), (1050.0, 0.22, 4.2)],
        0.86, breath=0.60, fry=0.44, trem_hz=17.0, trem_depth=0.34,
        env_points=[(0.0, 0.0), (0.08, 1.0), (0.46, 0.68), (1.0, 0.0)],
    )
    b.rub(0.18, d * 0.76, (320.0, 1280.0, 420.0), 0.44, apex=0.22, width=1.8, rough=135)
    b.grit(0.14, d * 0.80, (22, 28, 18, 24)[k], (900.0, 3400.0), 0.008, 0.48)
    b.early_echo((0.068, 0.155), (0.24, 0.11), cutoff_hz=1800.0)
    b.muffle(3400.0, order=3)


def succubus_attack(b: BiomeBed, k: int) -> None:
    """Eerie dark-fantasy demonic whisper-wail (cleanly muffled <=3.6 kHz, never shrill)."""
    d = (0.64, 0.76, 0.56, 0.70)[k]
    f0 = (320.0, 288.0, 352.0, 304.0)[k]
    b.formant_voice(
        0.0, d, [(0.0, f0 * 0.88), (0.28, f0 * 1.28), (0.68, f0 * 1.08), (1.0, f0 * 0.82)],
        [(460.0, 0.78, 3.0), (1180.0, 0.86, 3.4), (2150.0, 0.42, 4.2)],
        [(360.0, 0.74, 3.2), (920.0, 0.72, 3.8), (1680.0, 0.30, 4.4)],
        0.84, breath=1.10, fry=0.14, tone_mix=0.44, tone_ratios=(1.0, 1.189, 1.498),
        trem_hz=6.5, trem_depth=0.18,
    )
    b.rub(0.02, d * 0.90, (780.0, 2250.0, 1120.0), 0.42, apex=0.36, width=1.6, rough=62)
    b.early_echo((0.072, 0.165, 0.285), (0.32, 0.18, 0.09), cutoff_hz=2200.0)
    b.muffle(3600.0, order=3)


def succubus_death(b: BiomeBed, k: int) -> None:
    """Hollow dissipating demonic sigh evaporating into warm cavern echo."""
    d = (0.98, 1.14, 0.86, 1.06)[k]
    f0 = (340.0, 305.0, 372.0, 322.0)[k]
    b.formant_voice(
        0.0, d, [(0.0, f0), (0.22, f0 * 0.84), (0.64, f0 * 0.56), (1.0, f0 * 0.42)],
        [(440.0, 0.78, 3.0), (1120.0, 0.78, 3.4), (1980.0, 0.36, 4.2)],
        [(280.0, 0.72, 3.6), (680.0, 0.52, 4.0), (1280.0, 0.22, 4.6)],
        0.84, breath=1.25, fry=0.18, tone_mix=0.38, tone_ratios=(1.0, 1.189),
        env_points=[(0.0, 0.0), (0.10, 0.96), (0.42, 0.74), (0.78, 0.36), (1.0, 0.0)],
    )
    b.rub(0.06, d * 0.90, (520.0, 1750.0, 580.0), 0.44, apex=0.28, width=1.8, rough=48)
    b.early_echo((0.082, 0.185, 0.320), (0.34, 0.19, 0.10), cutoff_hz=2000.0)
    b.muffle(3600.0, order=3)


def spawn_attack(b: BiomeBed, k: int) -> None:
    """Sizzling imp/salamander hiss-chitter."""
    d = (0.42, 0.50, 0.36, 0.46)[k]
    b.rub(0.0, d, [(960.0, 2950.0, 1180.0), (820.0, 2600.0, 980.0),
                   (1120.0, 3200.0, 1320.0), (880.0, 2780.0, 1080.0)][k],
          0.74, apex=0.22, width=1.6, rough=155)
    t_c = 0.01
    for j in range((4, 5, 3, 4)[k]):
        b.hit(t_c, "chitin", b.r.uniform(720.0, 1480.0), 0.016, 0.46 * (0.86 ** j), bend=0.06)
        b.grain(t_c, 0.008, 1200.0, 3600.0, 0.38 * (0.86 ** j))
        t_c += b.r.uniform(0.042, 0.072)
    b.formant_voice(
        0.02, d * 0.80, [(0.0, 210.0), (0.35, 295.0), (1.0, 170.0)],
        [(520.0, 0.72, 2.8), (1380.0, 0.82, 3.4)],
        [(400.0, 0.66, 3.0), (980.0, 0.58, 3.8)],
        0.52, breath=0.90, fry=0.30,
    )
    b.muffle(3500.0, order=3)


def spawn_death(b: BiomeBed, k: int) -> None:
    """Bubbling molten melt-fizz & steam exhale."""
    d = (0.66, 0.76, 0.56, 0.70)[k]
    b.rub(0.0, d, (1480.0, 2850.0, 920.0, 360.0), 0.68, apex=0.14, width=1.8, rough=145)
    b.splash(0.04, d * 0.86, (16, 20, 13, 18)[k], 240.0, 1450.0, 0.62, spray_amp=0.32)
    b.formant_voice(
        0.0, d * 0.58, [(0.0, 235.0), (0.45, 135.0), (1.0, 78.0)],
        [(480.0, 0.76, 2.8), (1240.0, 0.68, 3.4)],
        [(260.0, 0.72, 3.2), (620.0, 0.44, 3.8)],
        0.56, breath=0.85, fry=0.34,
        env_points=[(0.0, 0.0), (0.08, 0.96), (0.50, 0.54), (1.0, 0.0)],
    )
    b.muffle(3400.0, order=3)


def beast_attack(b: BiomeBed, k: int) -> None:
    """Thunderous resonant sub-bass horned bellow."""
    d = (0.78, 0.88, 0.68, 0.82)[k]
    f0 = (68.0, 58.0, 76.0, 62.0)[k]
    b.sub_drop(0.02, 0.54, f0 * 1.45, f0 * 0.68, 0.72, bend_tau=0.14)
    b.formant_voice(
        0.0, d, [(0.0, f0), (0.24, f0 * 1.38), (0.64, f0 * 1.08), (1.0, f0 * 0.76)],
        [(185.0, 0.98, 2.2), (510.0, 0.82, 2.8), (1180.0, 0.42, 3.6)],
        [(155.0, 0.96, 2.4), (390.0, 0.64, 3.0), (880.0, 0.26, 3.8)],
        0.96, breath=0.48, fry=0.46, trem_hz=12.0, trem_depth=0.20,
    )
    b.rub(0.02, d * 0.86, (140.0, 620.0, 220.0), 0.44, apex=0.28, width=1.9, rough=95)
    b.early_echo((0.078, 0.175), (0.28, 0.14), cutoff_hz=1700.0)
    b.muffle(3400.0, order=3)


def beast_death(b: BiomeBed, k: int) -> None:
    """Heavy seismic collapse: descending horned groan + rocky ground thud."""
    d = (1.18, 1.32, 1.04, 1.24)[k]
    b.formant_voice(
        0.0, d * 0.82, [(0.0, 88.0), (0.22, 72.0), (0.62, 48.0), (1.0, 34.0)],
        [(205.0, 0.96, 2.4), (540.0, 0.76, 2.9), (1140.0, 0.34, 3.6)],
        [(145.0, 0.94, 2.6), (340.0, 0.50, 3.4), (740.0, 0.18, 4.0)],
        0.92, breath=0.56, fry=0.48,
        env_points=[(0.0, 0.0), (0.08, 1.0), (0.48, 0.72), (0.82, 0.30), (1.0, 0.0)],
    )
    thud = (0.44, 0.52, 0.38, 0.48)[k]
    b.sub_drop(thud, 0.58, (92.0, 80.0, 102.0, 86.0)[k], (30.0, 27.0, 34.0, 28.0)[k], 0.96, bend_tau=0.09)
    b.hit(thud, "rock", (105.0, 92.0, 118.0, 98.0)[k], 0.12, 0.76, bend=0.20)
    b.grain(thud, 0.036, 140.0, 2800.0, 0.72)
    b.early_echo((0.082, 0.185), (0.30, 0.15), cutoff_hz=1600.0)
    b.muffle(3300.0, order=3)


def gargoyle_attack(b: BiomeBed, k: int) -> None:
    """Grinding stone-jaw screech (lithic friction + hollow granite rasp, warmly muffled)."""
    d = (0.58, 0.68, 0.50, 0.62)[k]
    b.rub(0.0, d, [(340.0, 1480.0, 680.0), (280.0, 1240.0, 560.0),
                   (400.0, 1720.0, 780.0), (310.0, 1360.0, 620.0)][k],
          0.74, apex=0.34, width=1.6, rough=175)
    b.formant_voice(
        0.02, d * 0.88, [(0.0, 152.0), (0.28, 224.0), (0.72, 168.0), (1.0, 118.0)],
        [(380.0, 0.82, 3.6), (1040.0, 0.86, 4.4), (1920.0, 0.44, 5.0)],
        [(280.0, 0.80, 3.8), (740.0, 0.68, 4.6), (1420.0, 0.30, 5.2)],
        0.78, breath=0.72, fry=0.44,
    )
    b.hit(0.03, "granite", (265.0, 228.0, 305.0, 245.0)[k], 0.068, 0.58, bend=0.12)
    b.hit(0.14, "granite", (410.0, 355.0, 465.0, 380.0)[k], 0.048, 0.42, bend=0.08)
    b.early_echo((0.068, 0.152), (0.28, 0.13), cutoff_hz=2000.0)
    b.muffle(3500.0, order=3)


def gargoyle_death(b: BiomeBed, k: int) -> None:
    """Crumbling granite shatter & cascading basalt chunks."""
    d = (0.94, 1.08, 0.82, 1.00)[k]
    b.sub_drop(0.0, 0.34, (112.0, 96.0, 126.0, 104.0)[k], (38.0, 34.0, 42.0, 36.0)[k], 0.82, bend_tau=0.055)
    b.hit(0.0, "granite", (195.0, 168.0, 224.0, 182.0)[k], 0.12, 0.88, bend=0.16)
    b.grain(0.0, 0.028, 360.0, 4200.0, 0.88)
    b.rub(0.04, d * 0.86, (280.0, 1250.0, 360.0), 0.58, apex=0.16, width=1.9, rough=155)
    t_r = 0.05
    for j in range((9, 12, 8, 10)[k]):
        b.hit(t_r, "granite" if j % 2 == 0 else "rock", b.r.uniform(160.0, 620.0),
              b.r.uniform(0.028, 0.062), 0.52 * (0.88 ** j), bend=0.12)
        b.grain(t_r, 0.012, 480.0, 3600.0, 0.38 * (0.88 ** j))
        t_r += b.r.uniform(0.045, 0.105)
    b.early_echo((0.078, 0.175), (0.30, 0.15), cutoff_hz=2000.0)
    b.muffle(3600.0, order=3)


def screech_bat_attack(b: BiomeBed, k: int) -> None:
    """Atmospheric subterranean echolocation chitter (warmly muffled ~3.4 kHz, never shrill)."""
    # Rhythmic 4-6 pulse hollow sonar click-chirps + soft leather wing puff
    n_pulses = (4, 5, 3, 5)[k]
    t_p = 0.015
    for j in range(n_pulses):
        dur_p = b.r.uniform(0.036, 0.054)
        tp = clock(dur_p)
        f_hi = b.r.uniform(1750.0, 2350.0) * (1.0 - 0.06 * j)
        f_lo = f_hi * b.r.uniform(0.58, 0.72)
        freq = f_hi * ((f_lo / f_hi) ** (tp / max(tp[-1], 1e-4)))
        ph = TAU * np.cumsum(freq) / SR
        chirp = (0.78 * np.sin(ph) + 0.28 * np.sin(0.5 * ph + 0.4) + 0.24 * b.band(len(tp), 900.0, 2800.0))
        win = np.maximum(0.0, np.sin(np.pi * tp / max(tp[-1], 1e-4))) ** 1.15
        b.add(t_p, 0.72 * unit(chirp) * win * (0.90 ** j))
        t_p += b.r.uniform(0.058, 0.088)
    # Soft leathery wing-whoosh underneath
    b.rub(0.0, t_p + 0.10, (180.0, 620.0, 220.0), 0.36, apex=0.35, width=1.8, rough=45)
    b.early_echo((0.068, 0.152, 0.258), (0.32, 0.18, 0.09), cutoff_hz=2000.0)
    b.muffle(3400.0, order=3)


def screech_bat_death(b: BiomeBed, k: int) -> None:
    """Muted falling sonar squeak-puff & frantic leather wing-flutter tumble."""
    d = (0.64, 0.74, 0.56, 0.68)[k]
    t = clock(0.24)
    freq = (1850.0, 1650.0, 2020.0, 1740.0)[k] * ((0.38) ** (t / max(t[-1], 1e-4)))
    ph = TAU * np.cumsum(freq) / SR
    squeak = (0.72 * np.sin(ph) + 0.32 * b.band(len(t), 600.0, 2400.0)) * envelope(
        t, [(0.0, 0.0), (0.12, 1.0), (0.65, 0.45), (1.0, 0.0)]
    )
    b.add(0.0, 0.74 * unit(squeak))
    # Tumbling leathery wing-flutters slowing down
    t_w = 0.06
    for j in range((4, 5, 3, 4)[k]):
        b.rub(t_w, 0.12, (160.0, 580.0, 190.0), 0.54 * (0.80 ** j), apex=0.32, width=1.8, rough=52)
        b.hit(t_w + 0.02, "hide", b.r.uniform(110.0, 165.0), 0.028, 0.32 * (0.80 ** j), bend=0.32)
        t_w += 0.105 + j * 0.022
    b.early_echo((0.065, 0.148), (0.28, 0.13), cutoff_hz=1800.0)
    b.muffle(3300.0, order=3)


def ocular_attack(b: BiomeBed, k: int) -> None:
    """Chitinous mandible click-hiss."""
    d = (0.44, 0.52, 0.38, 0.48)[k]
    t_c = 0.0
    for j in range((5, 6, 4, 5)[k]):
        b.hit(t_c, "chitin", b.r.uniform(680.0, 1460.0), 0.018, 0.64 * (0.88 ** j), bend=0.05)
        b.grain(t_c, 0.007, 1050.0, 3600.0, 0.46 * (0.88 ** j))
        t_c += b.r.uniform(0.032, 0.062)
    b.rub(0.02, d, (520.0, 1950.0, 740.0), 0.58, apex=0.28, width=1.6, rough=155)
    b.early_echo((0.062, 0.138), (0.24, 0.11), cutoff_hz=2000.0)
    b.muffle(3500.0, order=3)


def ocular_death(b: BiomeBed, k: int) -> None:
    """Wet arachnid burst: hollow chitin shell pop + viscous ichor splatter & leg rattle."""
    d = (0.62, 0.72, 0.54, 0.66)[k]
    b.sub_drop(0.0, 0.18, (148.0, 128.0, 166.0, 138.0)[k], (52.0, 46.0, 58.0, 48.0)[k], 0.72, bend_tau=0.028)
    b.hit(0.0, "chitin", (540.0, 465.0, 620.0, 500.0)[k], 0.032, 0.76, bend=0.08)
    b.hit(0.008, "hide", (118.0, 102.0, 134.0, 110.0)[k], 0.048, 0.72, bend=0.58)
    b.grain(0.0, 0.022, 420.0, 3600.0, 0.78)
    b.splash(0.018, d * 0.78, (18, 22, 14, 20)[k], 280.0, 1650.0, 0.64, spray_amp=0.45)
    for j in range(4):
        b.hit(0.08 + j * 0.085, "chitin", b.r.uniform(760.0, 1380.0), 0.016, 0.36 * (0.78 ** j), bend=0.04)
    b.early_echo((0.064, 0.145), (0.24, 0.11), cutoff_hz=1900.0)
    b.muffle(3500.0, order=3)


def blood_spawn_attack(b: BiomeBed, k: int) -> None:
    """Wet visceral pulsing squelch-hiss."""
    d = (0.54, 0.64, 0.46, 0.58)[k]
    b.brine_roar(
        0.0, d, [(0.0, 92.0), (0.32, 128.0), (0.74, 84.0), (1.0, 64.0)],
        [(260.0, 0.88, 2.4), (720.0, 0.76, 3.0), (1540.0, 0.38, 3.8)],
        [(200.0, 0.84, 2.8), (520.0, 0.62, 3.4), (1080.0, 0.24, 4.0)],
        0.82, gurgle_hz=(26.0, 22.0, 30.0, 24.0)[k], gurgle_depth=0.42, bubbles=12, fry=0.36,
    )
    b.hit(0.04, "hide", (112.0, 96.0, 126.0, 104.0)[k], 0.044, 0.54, bend=0.52)
    b.rub(0.02, d * 0.90, (320.0, 1480.0, 520.0), 0.54, apex=0.28, width=1.8, rough=145)
    b.muffle(3300.0, order=3)


def blood_spawn_death(b: BiomeBed, k: int) -> None:
    """Viscous rupture: wet membrane pop, crimson splatter & deflating organic sigh."""
    d = (0.72, 0.84, 0.62, 0.78)[k]
    b.sub_drop(0.0, 0.24, (132.0, 114.0, 148.0, 122.0)[k], (46.0, 40.0, 52.0, 42.0)[k], 0.82, bend_tau=0.036)
    b.hit(0.0, "hide", (96.0, 82.0, 110.0, 88.0)[k], 0.062, 0.88, bend=0.72)
    b.grain(0.0, 0.026, 280.0, 3400.0, 0.82)
    b.splash(0.015, d * 0.88, (24, 30, 20, 26)[k], 220.0, 1450.0, 0.74, spray_amp=0.52)
    b.brine_roar(
        0.04, d * 0.72, [(0.0, 118.0), (0.45, 72.0), (1.0, 46.0)],
        [(280.0, 0.86, 2.6), (680.0, 0.64, 3.2)],
        [(180.0, 0.82, 3.0), (420.0, 0.42, 3.8)],
        0.64, gurgle_hz=22.0, gurgle_depth=0.44, bubbles=10, fry=0.38,
        env_points=[(0.0, 0.0), (0.10, 0.92), (0.50, 0.56), (1.0, 0.0)],
    )
    b.muffle(3300.0, order=3)


def anchor_brute_attack(b: BiomeBed, k: int) -> None:
    """Deep waterlogged diver-bell groan & barnacle bellow."""
    d = (0.76, 0.88, 0.66, 0.82)[k]
    f0 = (74.0, 64.0, 84.0, 68.0)[k]
    # Metallic diving-helmet cavity resonances over brine groan
    b.brine_roar(
        0.0, d, [(0.0, f0), (0.28, f0 * 1.24), (0.70, f0 * 0.92), (1.0, f0 * 0.74)],
        [(195.0, 0.96, 4.2), (455.0, 0.82, 5.2), (920.0, 0.48, 5.6)],
        [(175.0, 0.94, 4.4), (395.0, 0.70, 5.4), (780.0, 0.34, 5.8)],
        0.92, gurgle_hz=17.5, gurgle_depth=0.28, bubbles=10, fry=0.42,
    )
    b.hit(0.02, "anchor", (128.0, 112.0, 144.0, 120.0)[k], 0.24, 0.44, bend=0.02, max_dur=0.68)
    b.hit(0.14, "chain", b.r.uniform(620.0, 1020.0), 0.042, 0.28, bend=0.008)
    b.early_echo((0.072, 0.165), (0.28, 0.14), cutoff_hz=1700.0)
    b.muffle(3300.0, order=3)


def anchor_brute_death(b: BiomeBed, k: int) -> None:
    """Waterlogged iron diver-suit collapse: sinking bell-groan, heavy splash & anchor-chain settle."""
    d = (1.16, 1.30, 1.04, 1.22)[k]
    b.brine_roar(
        0.0, d * 0.78, [(0.0, 88.0), (0.25, 68.0), (0.68, 46.0), (1.0, 36.0)],
        [(205.0, 0.94, 4.0), (460.0, 0.78, 5.0), (900.0, 0.38, 5.6)],
        [(160.0, 0.90, 4.4), (340.0, 0.56, 5.2)],
        0.88, gurgle_hz=16.0, gurgle_depth=0.34, bubbles=14, fry=0.44,
        env_points=[(0.0, 0.0), (0.08, 1.0), (0.48, 0.70), (0.85, 0.28), (1.0, 0.0)],
    )
    slump = (0.36, 0.44, 0.32, 0.40)[k]
    b.sub_drop(slump, 0.48, (96.0, 84.0, 108.0, 90.0)[k], (34.0, 30.0, 38.0, 32.0)[k], 0.86, bend_tau=0.075)
    b.hit(slump, "anchor", (122.0, 106.0, 136.0, 114.0)[k], 0.28, 0.64, bend=0.02, max_dur=0.76)
    b.splash(slump + 0.015, 0.68, (22, 28, 18, 24)[k], 240.0, 1650.0, 0.58, spray_amp=0.55)
    for j in range(4):
        b.hit(slump + 0.05 + j * 0.08, "chain", b.r.uniform(560.0, 1120.0), 0.042, 0.34 * (0.80 ** j), bend=0.008)
    b.early_echo((0.078, 0.175), (0.28, 0.14), cutoff_hz=1700.0)
    b.muffle(3300.0, order=3)


def fin_stalker_attack(b: BiomeBed, k: int) -> None:
    """Wet amphibious gill-snarl & lunging tide-rasp."""
    d = (0.46, 0.54, 0.40, 0.50)[k]
    b.brine_roar(
        0.0, d, [(0.0, 168.0), (0.26, 224.0), (0.72, 142.0), (1.0, 98.0)],
        [(420.0, 0.82, 2.8), (1180.0, 0.86, 3.4), (2180.0, 0.44, 4.0)],
        [(310.0, 0.78, 3.0), (840.0, 0.68, 3.6), (1540.0, 0.28, 4.2)],
        0.86, gurgle_hz=(32.0, 28.0, 36.0, 30.0)[k], gurgle_depth=0.38, bubbles=10, fry=0.32,
    )
    b.splash(0.02, d * 0.85, (14, 18, 12, 16)[k], 420.0, 2250.0, 0.54, spray_amp=0.58)
    b.hit(0.05, "bone", (460.0, 395.0, 520.0, 425.0)[k], 0.020, 0.34, bend=0.06)
    b.muffle(3500.0, order=3)


def fin_stalker_death(b: BiomeBed, k: int) -> None:
    """Wet choking amphibious gasp collapsing into foaming splash & fading gill-bubbles."""
    d = (0.72, 0.84, 0.62, 0.78)[k]
    b.brine_roar(
        0.0, d * 0.72, [(0.0, 196.0), (0.30, 128.0), (0.72, 82.0), (1.0, 58.0)],
        [(400.0, 0.82, 2.8), (1060.0, 0.76, 3.4)],
        [(240.0, 0.78, 3.2), (580.0, 0.48, 3.8)],
        0.82, gurgle_hz=26.0, gurgle_depth=0.42, bubbles=14, fry=0.34,
        env_points=[(0.0, 0.0), (0.08, 1.0), (0.45, 0.62), (1.0, 0.0)],
    )
    b.splash(0.08, d * 0.86, (22, 28, 18, 24)[k], 280.0, 1850.0, 0.64, spray_amp=0.52)
    b.muffle(3400.0, order=3)


def abyssal_mortar_attack(b: BiomeBed, k: int) -> None:
    """Hollow armored crustacean clack & pressurized acid belch."""
    d = (0.54, 0.64, 0.46, 0.58)[k]
    # Hard crustacean pincer-shell clacks
    b.hit(0.0, "chitin", (560.0, 480.0, 640.0, 520.0)[k], 0.024, 0.68, bend=0.05)
    b.hit(0.055, "chitin", (710.0, 610.0, 800.0, 660.0)[k], 0.020, 0.54, bend=0.04)
    # Pressurized hollow acid-siphon gulping belch
    b.brine_roar(
        0.04, d * 0.88, [(0.0, 72.0), (0.38, 134.0), (0.76, 112.0), (1.0, 64.0)],
        [(240.0, 0.92, 2.6), (680.0, 0.78, 3.4), (1460.0, 0.36, 4.0)],
        [(290.0, 0.88, 2.8), (820.0, 0.72, 3.6), (1620.0, 0.32, 4.2)],
        0.88, gurgle_hz=24.0, gurgle_depth=0.38, bubbles=12, fry=0.38,
    )
    b.rub(0.08, d * 0.80, (280.0, 1350.0, 540.0), 0.44, apex=0.45, width=1.7, rough=135)
    b.muffle(3400.0, order=3)


def abyssal_mortar_death(b: BiomeBed, k: int) -> None:
    """Cracking crustacean carapace collapse & fizzing corrosive acid-sac rupture."""
    d = (0.86, 0.98, 0.76, 0.92)[k]
    b.hit(0.0, "chitin", (420.0, 360.0, 480.0, 390.0)[k], 0.048, 0.82, bend=0.08)
    b.hit(0.04, "chitin", (640.0, 550.0, 730.0, 595.0)[k], 0.036, 0.62, bend=0.06)
    b.sub_drop(0.05, 0.28, (128.0, 110.0, 144.0, 118.0)[k], (44.0, 38.0, 50.0, 42.0)[k], 0.76, bend_tau=0.045)
    b.hit(0.06, "hide", (102.0, 88.0, 116.0, 94.0)[k], 0.056, 0.76, bend=0.64)
    b.splash(0.06, d * 0.82, (20, 26, 16, 22)[k], 260.0, 1750.0, 0.66, spray_amp=0.48)
    b.rub(0.08, d * 0.88, (1650.0, 3200.0, 1450.0, 620.0), 0.56, apex=0.16, width=1.8, rough=185)
    b.muffle(3500.0, order=3)


def reef_crab_alert(b: BiomeBed, k: int) -> None:
    """Rapid aggressive mandible clicking rattle + frothy wet gill-foam threat hiss."""
    # Rapid aggressive mandible chittering clicks
    click_ts = (
        (0.000, 0.034, 0.064, 0.092, 0.124, 0.162, 0.208, 0.262),
        (0.000, 0.036, 0.072, 0.114, 0.228, 0.264, 0.298, 0.336, 0.382),
    )[k]
    for j, tc in enumerate(click_ts):
        hz = b.r.uniform(740.0, 1460.0) * (1.0 - 0.04 * (j % 3))
        g = 0.64 * (0.94 ** j)
        b.hit(tc, "chitin", hz, 0.015, g, bend=0.05, max_dur=0.12)
        b.grain(tc, 0.006, 1100.0, 3600.0, g * 0.68)
    # Territorial hollow carapace warning knocks inside the rattle
    for j, tk in enumerate(((0.140, 0.214), (0.158, 0.315))[k]):
        b.hit(tk, "carapace", (360.0, 315.0)[k] * (1.0 + 0.12 * j), 0.038, 0.54, bend=0.07, max_dur=0.24)
    # Wet bubbling gill-foam threat hiss + hollow crustacean stridulation rasp
    hiss_d = (0.62, 0.72)[k]
    b.rub(0.05, hiss_d, [(480.0, 2150.0, 820.0), (410.0, 1880.0, 680.0)][k],
          0.66, apex=0.34, width=1.65, rough=150)
    b.brine_roar(
        0.07, hiss_d * 0.80,
        ([(0.0, 116.0), (0.35, 166.0), (0.76, 124.0), (1.0, 90.0)],
         [(0.0, 102.0), (0.42, 148.0), (0.78, 112.0), (1.0, 82.0)])[k],
        [(260.0, 0.84, 3.2), (680.0, 0.76, 3.8), (1460.0, 0.42, 4.4)],
        [(220.0, 0.78, 3.4), (540.0, 0.62, 4.0), (1180.0, 0.28, 4.6)],
        0.58, gurgle_hz=(32.0, 28.0)[k], gurgle_depth=0.40, bubbles=(12, 14)[k], fry=0.38,
    )
    b.splash(0.09, hiss_d * 0.86, (14, 18)[k], 340.0, 1650.0, 0.46, spray_amp=0.38)
    b.early_echo((0.058, 0.130), (0.24, 0.11), cutoff_hz=2000.0)
    b.muffle((3450.0, 3350.0)[k], order=3)


def reef_crab_attack(b: BiomeBed, k: int) -> None:
    """Ferocious snapping claw clack + guttural hollow crustacean click-rasp."""
    # Lead-in mandible clicks + guttural hollow carapace click-growl
    for j, tc in enumerate((0.000, 0.036, 0.074)):
        b.hit(tc, "chitin", b.r.uniform(680.0, 1320.0), 0.015, 0.48 * (0.92 ** j), bend=0.05, max_dur=0.12)
    b.brine_roar(
        0.02, (0.50, 0.58)[k],
        ([(0.0, 92.0), (0.28, 152.0), (0.68, 108.0), (1.0, 74.0)],
         [(0.0, 82.0), (0.34, 136.0), (0.72, 98.0), (1.0, 68.0)])[k],
        [(240.0, 0.90, 3.2), (620.0, 0.78, 3.8), (1380.0, 0.44, 4.4)],
        [(205.0, 0.86, 3.4), (500.0, 0.64, 4.0), (1080.0, 0.28, 4.6)],
        0.78, gurgle_hz=(28.0, 25.0)[k], gurgle_depth=0.40, bubbles=(10, 12)[k], fry=0.44,
    )
    # Ferocious snapping claw clack(s)
    snaps = ((0.122,), (0.088, 0.248))[k]
    for idx, t_s in enumerate(snaps):
        scale = 1.0 if idx == 0 else 0.88
        b.sub_drop(t_s, 0.16, (144.0, 128.0)[k], (50.0, 44.0)[k], 0.76 * scale, bend_tau=0.024)
        b.hit(t_s, "carapace", (392.0, 342.0)[k] * (1.0 - 0.08 * idx), 0.048, 0.90 * scale, bend=0.09, max_dur=0.34)
        b.hit(t_s + 0.002, "chitin", (880.0, 760.0)[k], 0.024, 0.72 * scale, bend=0.05, max_dur=0.18)
        b.hit(t_s + 0.004, "bone", (1220.0, 1060.0)[k], 0.018, 0.54 * scale, bend=0.04, max_dur=0.14)
        b.grain(t_s, 0.014, 860.0, 3800.0, 0.88 * scale)
        b.hit(t_s + 0.036, "chitin", b.r.uniform(760.0, 1180.0), 0.016, 0.44 * scale, bend=0.05, max_dur=0.12)
    b.rub(0.11, (0.44, 0.52)[k], (540.0, 1920.0, 660.0), 0.48, apex=0.26, width=1.65, rough=155)
    b.splash(0.13, (0.36, 0.44)[k], (12, 15)[k], 320.0, 1680.0, 0.42, spray_amp=0.40)
    b.early_echo((0.056, 0.126), (0.24, 0.11), cutoff_hz=2000.0)
    b.muffle((3500.0, 3400.0)[k], order=3)


def reef_crab_hurt(b: BiomeBed, k: int) -> None:
    """Brittle cracking chitin yelp + muffled hollow carapace thud."""
    # Muffled domed carapace thud & inner-tissue recoil
    b.sub_drop(0.0, 0.18, (138.0, 122.0)[k], (48.0, 44.0)[k], 0.80, bend_tau=0.028)
    b.hit(0.0, "carapace", (276.0, 242.0)[k], 0.068, 0.86, bend=0.12, max_dur=0.42)
    b.hit(0.005, "hide", (118.0, 104.0)[k], 0.044, 0.62, bend=0.45, max_dur=0.26)
    # Brittle cracking chitin shell fractures
    for j, dt in enumerate(((0.008, 0.044, 0.088), (0.010, 0.052, 0.104, 0.152))[k]):
        g = 0.70 / (1.0 + j * 0.24)
        b.hit(dt, "chitin" if j % 2 == 0 else "bone", b.r.uniform(760.0, 1480.0),
              0.020, g, bend=0.06, max_dur=0.16)
        b.grain(dt, 0.011, 960.0, 3800.0, g * 0.82)
    # Startled brittle crustacean stridulation yelp (hollow shell rattle, never mammal whine)
    yelp_d = (0.34, 0.40)[k]
    b.formant_voice(
        0.014, yelp_d,
        ([(0.0, 255.0), (0.20, 335.0), (0.62, 198.0), (1.0, 128.0)],
         [(0.0, 228.0), (0.24, 298.0), (0.66, 174.0), (1.0, 114.0)])[k],
        [(360.0, 0.82, 3.4), (1080.0, 0.86, 4.2), (1920.0, 0.44, 4.8)],
        [(240.0, 0.80, 3.6), (680.0, 0.60, 4.4), (1240.0, 0.24, 5.0)],
        0.74, breath=0.78, fry=0.46, trem_hz=(34.0, 30.0)[k], trem_depth=0.38,
        env_points=[(0.0, 0.0), (0.09, 1.0), (0.42, 0.76), (0.82, 0.34), (1.0, 0.0)],
    )
    b.splash(0.06, yelp_d * 0.90, (8, 10)[k], 320.0, 1520.0, 0.36, spray_amp=0.32)
    # Brief staggered leg-tick recoil
    for j, tl in enumerate((0.24, 0.30, 0.37)):
        b.hit(tl, "chitin", b.r.uniform(980.0, 1620.0), 0.012, 0.30 * (0.82 ** j), bend=0.04, max_dur=0.09)
    b.early_echo((0.052, 0.118), (0.22, 0.10), cutoff_hz=1900.0)
    b.muffle((3350.0, 3250.0)[k], order=3)


def reef_crab_death(b: BiomeBed, k: int) -> None:
    """Shattering crab shell collapse + bubbling tidewater deflate."""
    d = (1.22, 1.38)[k]
    # Primary heavy carapace breach & shell split
    b.sub_drop(0.0, 0.34, (128.0, 114.0)[k], (38.0, 34.0)[k], 0.88, bend_tau=0.055)
    b.hit(0.0, "carapace", (295.0, 258.0)[k], 0.095, 0.92, bend=0.14, max_dur=0.58)
    b.hit(0.008, "chitin", (640.0, 560.0)[k], 0.048, 0.74, bend=0.08, max_dur=0.32)
    b.hit(0.016, "hide", (98.0, 86.0)[k], 0.056, 0.62, bend=0.58, max_dur=0.30)
    b.grain(0.0, 0.026, 420.0, 3800.0, 0.86)
    # Collapsing broken crab-shell plates & leg segments clattering onto wet stone
    t_s = 0.045
    for j in range((8, 10)[k]):
        mat = ("carapace", "chitin", "bone")[j % 3]
        hz = b.r.uniform(260.0, 520.0) if mat == "carapace" else b.r.uniform(620.0, 1460.0)
        g = 0.56 * (0.86 ** j)
        b.hit(t_s, mat, hz, b.r.uniform(0.022, 0.048), g, bend=0.08, max_dur=0.28)
        b.grain(t_s, 0.010, 680.0, 3600.0, g * 0.64)
        t_s += b.r.uniform(0.042, 0.088)
    # Fading hollow crustacean death-rattle rasp
    b.brine_roar(
        0.03, (0.58, 0.68)[k],
        ([(0.0, 132.0), (0.32, 86.0), (0.72, 56.0), (1.0, 44.0)],
         [(0.0, 118.0), (0.36, 76.0), (0.74, 50.0), (1.0, 40.0)])[k],
        [(280.0, 0.88, 3.0), (720.0, 0.72, 3.6), (1440.0, 0.34, 4.2)],
        [(195.0, 0.84, 3.4), (440.0, 0.48, 4.0)],
        0.72, gurgle_hz=(22.0, 19.0)[k], gurgle_depth=0.42, bubbles=12, fry=0.42,
        env_points=[(0.0, 0.0), (0.08, 0.96), (0.48, 0.62), (1.0, 0.0)],
    )
    # Long bubbling tidewater deflate escaping the collapsed shell
    def_start = (0.12, 0.14)[k]
    def_dur = d - def_start
    b.rub(def_start, def_dur, (1080.0, 440.0, 160.0), 0.48, apex=0.18, width=1.9, rough=68)
    for p in np.sort(b.r.random((28, 34)[k])):
        tb = def_start + p * def_dur * 0.92
        if tb + 0.06 >= 2.30:
            break
        bt = clock(b.r.uniform(0.018, 0.052))
        hz = b.r.uniform(220.0, 1340.0) * (0.74 + 0.50 * p)
        chirp = b.r.uniform(0.30, 0.76)
        ph = TAU * hz * (bt + chirp * bt * bt / max(bt[-1], 1e-4))
        pop = (np.sin(ph) * (np.maximum(0.0, np.sin(np.pi * bt / max(bt[-1], 1e-4))) ** 1.2)
               * np.exp(-bt / (0.012 + 0.012 * (1.0 - p))))
        b.add(tb, 0.44 * pop * (1.0 - 0.52 * p))
    b.early_echo((0.068, 0.152, 0.258), (0.28, 0.15, 0.07), cutoff_hz=1850.0)
    b.muffle((3400.0, 3300.0)[k], order=3)


def reef_crab_idle(b: BiomeBed, k: int) -> None:
    """Quiet skittering crab-leg ticks & subtle wet bubbling mouthpart clicks."""
    d = (0.88, 1.04)[k]
    # Gentle continuous damp foam-breath & coastal carapace stir underneath the ticks
    b.rub(0.0, d, [(210.0, 740.0, 320.0, 190.0), (185.0, 650.0, 280.0, 170.0)][k],
          0.32, apex=0.38, width=1.8, rough=88)
    # Naturalistic sideways crab-leg skitter clusters on wet stone
    tap_times = (
        (0.025, 0.082, 0.135, 0.295, 0.348, 0.405, 0.468, 0.665, 0.728),
        (0.030, 0.105, 0.168, 0.242, 0.455, 0.520, 0.592, 0.810, 0.885),
    )[k]
    for j, tt in enumerate(tap_times):
        g = b.r.uniform(0.36, 0.54) * (1.0 - 0.18 * (j / len(tap_times)))
        b.hit(tt, "chitin", b.r.uniform(1020.0, 1780.0), b.r.uniform(0.011, 0.016), g, bend=0.04, max_dur=0.10)
        b.hit(tt + 0.002, "rock", b.r.uniform(420.0, 720.0), 0.010, g * 0.46, bend=0.06, max_dur=0.08)
        b.grain(tt, 0.005, 1100.0, 3200.0, g * 0.36)
    # Subtle quiet mandible clicks & delicate wet gill-foam bubbles
    for tm in ((0.205, 0.548), (0.335, 0.688, 0.742))[k]:
        b.hit(tm, "chitin", b.r.uniform(680.0, 960.0), 0.016, 0.36, bend=0.05, max_dur=0.12)
        b.hit(tm + 0.004, "carapace", b.r.uniform(310.0, 420.0), 0.024, 0.22, bend=0.06, max_dur=0.16)
    for p in np.sort(b.r.random((11, 14)[k])):
        tb = 0.05 + p * (d - 0.14)
        bt = clock(b.r.uniform(0.016, 0.042))
        hz = b.r.uniform(310.0, 1180.0)
        chirp = b.r.uniform(0.28, 0.68)
        ph = TAU * hz * (bt + chirp * bt * bt / max(bt[-1], 1e-4))
        pop = np.sin(ph) * (np.maximum(0.0, np.sin(np.pi * bt / max(bt[-1], 1e-4))) ** 1.2) * np.exp(-bt / 0.014)
        b.add(tb, b.r.uniform(0.24, 0.36) * pop)
    b.early_echo((0.055, 0.122), (0.20, 0.09), cutoff_hz=1900.0)
    b.muffle((3250.0, 3200.0)[k], order=3)


def glacier_ram_attack(b: BiomeBed, k: int) -> None:
    """Frost-cracking alpine horn bellow echoing off glacier walls."""
    d = (0.68, 0.78, 0.60, 0.72)[k]
    f0 = (96.0, 84.0, 108.0, 90.0)[k]
    b.formant_voice(
        0.0, d, [(0.0, f0 * 0.90), (0.24, f0 * 1.32), (0.64, f0 * 1.04), (1.0, f0 * 0.74)],
        [(235.0, 0.94, 2.4), (660.0, 0.80, 3.0), (1440.0, 0.42, 3.8)],
        [(185.0, 0.90, 2.6), (480.0, 0.64, 3.2), (1040.0, 0.26, 4.0)],
        0.92, breath=0.58, fry=0.40, trem_hz=15.0, trem_depth=0.22,
    )
    b.hit(0.03, "ice_mass", (245.0, 212.0, 280.0, 228.0)[k], 0.068, 0.54, bend=0.10)
    b.grit(0.04, d * 0.72, (14, 18, 12, 16)[k], (1100.0, 3400.0), 0.008, 0.36)
    b.early_echo((0.072, 0.165), (0.28, 0.14), cutoff_hz=1900.0)
    b.muffle(3400.0, order=3)


def glacier_ram_death(b: BiomeBed, k: int) -> None:
    """Icy avalanche collapse: falling glacial beast groan + snowpack impact & ice tumble."""
    d = (1.06, 1.20, 0.94, 1.12)[k]
    b.formant_voice(
        0.0, d * 0.74, [(0.0, 114.0), (0.26, 86.0), (0.68, 56.0), (1.0, 40.0)],
        [(240.0, 0.92, 2.5), (620.0, 0.74, 3.0)],
        [(165.0, 0.88, 2.8), (390.0, 0.48, 3.6)],
        0.86, breath=0.62, fry=0.42,
        env_points=[(0.0, 0.0), (0.08, 1.0), (0.48, 0.66), (1.0, 0.0)],
    )
    fall = (0.34, 0.40, 0.28, 0.36)[k]
    b.sub_drop(fall, 0.46, (98.0, 86.0, 110.0, 92.0)[k], (34.0, 30.0, 38.0, 32.0)[k], 0.88, bend_tau=0.075)
    b.hit(fall, "ice_mass", (195.0, 168.0, 224.0, 182.0)[k], 0.12, 0.72, bend=0.12)
    b.rub(fall, 0.66, (220.0, 1280.0, 380.0), 0.56, apex=0.18, width=2.0, rough=125)
    b.shard_cascade(fall + 0.03, 0.62, (10, 13, 8, 11)[k], 1250.0, 3200.0, 0.44, bounces=2)
    b.early_echo((0.078, 0.175), (0.28, 0.14), cutoff_hz=1900.0)
    b.muffle(3400.0, order=3)


def frost_valkyrie_attack(b: BiomeBed, k: int) -> None:
    """Ethereal icy crystalline choir-shriek (luminous minor harmony, cleanly muffled ~3.7 kHz)."""
    d = (0.66, 0.78, 0.58, 0.72)[k]
    f0 = (370.0, 330.0, 415.0, 350.0)[k]
    b.formant_voice(
        0.0, d, [(0.0, f0 * 0.90), (0.26, f0 * 1.26), (0.64, f0 * 1.12), (1.0, f0 * 0.88)],
        [(480.0, 0.76, 3.0), (1240.0, 0.88, 3.6), (2280.0, 0.48, 4.2)],
        [(390.0, 0.72, 3.2), (980.0, 0.76, 3.8), (1850.0, 0.36, 4.4)],
        0.86, breath=0.88, fry=0.10, tone_mix=0.58, tone_ratios=(1.0, 1.189, 1.498, 2.0),
        trem_hz=7.5, trem_depth=0.16,
    )
    b.hit(0.02, "prism", f0 * 2.98, 0.18, 0.38, bend=0.008, max_dur=0.56)
    b.rub(0.02, d * 0.90, (780.0, 2550.0, 1280.0), 0.38, apex=0.34, width=1.6, rough=58)
    b.early_echo((0.075, 0.170, 0.295), (0.34, 0.20, 0.10), cutoff_hz=2400.0)
    b.muffle(3700.0, order=3)


def frost_valkyrie_death(b: BiomeBed, k: int) -> None:
    """Shattering glass-prism collapse & descending ethereal ice-choir sigh."""
    d = (1.12, 1.28, 0.98, 1.20)[k]
    f0 = (392.0, 350.0, 440.0, 370.0)[k]
    b.formant_voice(
        0.0, d * 0.82, [(0.0, f0), (0.24, f0 * 0.82), (0.64, f0 * 0.56), (1.0, f0 * 0.42)],
        [(460.0, 0.76, 3.0), (1180.0, 0.82, 3.6), (2120.0, 0.40, 4.2)],
        [(300.0, 0.70, 3.4), (720.0, 0.54, 4.0), (1340.0, 0.22, 4.6)],
        0.84, breath=0.95, fry=0.12, tone_mix=0.54, tone_ratios=(1.0, 1.189, 1.498),
        env_points=[(0.0, 0.0), (0.08, 1.0), (0.42, 0.76), (0.82, 0.32), (1.0, 0.0)],
    )
    b.hit(0.06, "prism", f0 * 2.52, 0.24, 0.68, bend=0.015, max_dur=0.72)
    b.grain(0.06, 0.020, 1100.0, 4200.0, 0.76)
    b.shard_cascade(0.08, d * 0.82, (16, 20, 14, 18)[k], 1350.0, 3500.0, 0.56, bounces=3)
    b.early_echo((0.080, 0.180, 0.315), (0.34, 0.19, 0.10), cutoff_hz=2300.0)
    b.muffle(3700.0, order=3)


def glacier_sovereign_attack(b: BiomeBed, k: int) -> None:
    """Regal booming sub-zero frozen warlord roar (commanding sub-bass + ice-cathedral resonance, ~3.6 kHz)."""
    d = (0.94, 1.06, 0.84, 0.98, 0.90)[k]
    f0 = (72.0, 62.0, 82.0, 66.0, 76.0)[k]
    f_curves = (
        [(0.0, f0 * 0.92), (0.20, f0 * 1.48), (0.56, f0 * 1.24), (1.0, f0 * 0.78)],
        [(0.0, f0 * 0.88), (0.28, f0 * 1.40), (0.66, f0 * 1.12), (1.0, f0 * 0.72)],
        [(0.0, f0 * 1.04), (0.18, f0 * 1.52), (0.52, f0 * 1.18), (1.0, f0 * 0.80)],
        [(0.0, f0 * 0.86), (0.24, f0 * 1.38), (0.62, f0 * 1.08), (1.0, f0 * 0.74)],
        [(0.0, f0 * 0.96), (0.22, f0 * 1.44), (0.58, f0 * 1.16), (1.0, f0 * 0.76)],
    )[k]
    b.sub_drop(0.02, 0.62, f0 * 1.45, f0 * 0.62, 0.68, bend_tau=0.16)
    b.formant_voice(
        0.0, d, f_curves,
        [(210.0, 0.98, 2.3), (620.0, 0.84, 2.8), (1460.0, 0.48, 3.6)],
        [(165.0, 0.94, 2.6), (440.0, 0.68, 3.2), (1040.0, 0.30, 4.0)],
        0.96, breath=0.62, fry=0.40, tone_mix=0.22, tone_ratios=(0.5, 1.0, 1.498),
        trem_hz=11.0, trem_depth=0.16,
    )
    # Sub-zero crystalline frost crackle & glacial wind aura behind the warlord's voice
    b.hit(0.04, "prism", (520.0, 460.0, 580.0, 490.0, 550.0)[k], 0.24, 0.32, bend=0.01, max_dur=0.72)
    b.rub(0.02, d * 0.92, (280.0, 1680.0, 620.0), 0.42, apex=0.30, width=1.8, rough=92)
    b.grit(0.05, d * 0.80, (14, 18, 12, 16, 14)[k], (1400.0, 3500.0), 0.007, 0.30)
    b.early_echo((0.082, 0.185, 0.325), (0.34, 0.19, 0.10), cutoff_hz=2100.0)
    b.muffle(3600.0, order=3)


def glacier_sovereign_death(b: BiomeBed, k: int) -> None:
    """Colossal descending sub-zero warlord death roar shattering into a crystal-crown avalanche."""
    d = (1.76, 1.92, 1.62, 1.84)[k]
    b.formant_voice(
        0.0, d * 0.84, [(0.0, 104.0), (0.14, 118.0), (0.44, 72.0), (0.78, 46.0), (1.0, 34.0)],
        [(240.0, 0.96, 2.4), (680.0, 0.82, 3.0), (1540.0, 0.44, 3.8)],
        [(155.0, 0.92, 2.8), (380.0, 0.54, 3.4), (860.0, 0.22, 4.2)],
        0.96, breath=0.74, fry=0.44, tone_mix=0.24, tone_ratios=(0.5, 1.0, 1.498),
        env_points=[(0.0, 0.0), (0.06, 1.0), (0.30, 0.92), (0.66, 0.56), (1.0, 0.0)],
    )
    # Regal crystal-crown fracture & glacial avalanche shatter
    crown = (0.28, 0.34, 0.24, 0.31)[k]
    b.sub_drop(crown, 0.78, (108.0, 94.0, 118.0, 100.0)[k], (30.0, 27.0, 33.0, 28.0)[k], 0.92, bend_tau=0.12)
    b.hit(crown, "prism", (1046.0, 932.0, 1175.0, 988.0)[k], 0.36, 0.78, bend=0.015, max_dur=0.95)
    b.hit(crown + 0.025, "prism", (1568.0, 1396.0, 1760.0, 1480.0)[k], 0.30, 0.60, bend=0.01, max_dur=0.86)
    b.hit(crown + 0.008, "ice_mass", (175.0, 152.0, 198.0, 164.0)[k], 0.24, 0.76, bend=0.12, max_dur=0.88)
    b.grain(crown, 0.036, 520.0, 3800.0, 0.86)
    b.shard_cascade(crown + 0.04, 1.24, (22, 26, 18, 24)[k], 1250.0, 3450.0, 0.58, bounces=3)
    b.rub(crown + 0.06, 1.22, (160.0, 1150.0, 340.0), 0.56, apex=0.18, width=2.1, rough=110)
    b.early_echo((0.092, 0.205, 0.360, 0.520), (0.36, 0.22, 0.13, 0.07), cutoff_hz=2000.0)
    b.muffle(3600.0, order=3)


# =============================================================================
# 8. SEAMLESS LOOPING BIOME AMBIENT BEDS (10.0 s equal-power circular crossfade)
# =============================================================================

def _make_seamless_loop(raw: np.ndarray, loop_seconds: float, xfade_seconds: float = 1.5) -> np.ndarray:
    """Fold tail into head with equal-power Hann crossfade for click-free looping."""
    n_loop = round(SR * loop_seconds)
    n_xf = round(SR * xfade_seconds)
    assert len(raw) >= n_loop + n_xf
    head = raw[:n_loop].copy()
    tail = raw[n_loop : n_loop + n_xf]
    w = 0.5 - 0.5 * np.cos(np.pi * np.linspace(0.0, 1.0, n_xf, endpoint=False))
    # Fade tail out as head fades in across [0 .. n_xf)
    head[:n_xf] = head[:n_xf] * np.sqrt(w) + tail * np.sqrt(1.0 - w)
    # Remove any DC offset
    head -= np.mean(head)
    return head


def _ambient_band(rng: np.random.Generator, n: int, lo_hz: float, hi_hz: float) -> np.ndarray:
    noise = rng.standard_normal(n)
    sos = signal.butter(3, [max(18.0, lo_hz), min(SR * 0.44, hi_hz)], "bandpass", fs=SR, output="sos")
    return unit(signal.sosfilt(sos, noise))


def _ambient_lfo(n: int, cycles: float, phase: float = 0.0) -> np.ndarray:
    t = np.linspace(0.0, 1.0, n, endpoint=False)
    return 0.5 + 0.5 * np.sin(TAU * cycles * t + phase)


def build_ambient_bed(biome: str, seed: int, loop_seconds: float = 10.0) -> np.ndarray:
    rng = np.random.default_rng(seed)
    xf = 1.6
    n = round(SR * (loop_seconds + xf))
    t = np.arange(n) / SR
    x = np.zeros(n)

    if biome == "pale_gorge":
        # High-altitude cold glacier canyon wind + hollow ravine whistle + subtle sub-glacial hum
        low_wind = _ambient_band(rng, n, 55.0, 260.0) * (0.55 + 0.45 * _ambient_lfo(n, 1.0, 0.3))
        mid_wind = _ambient_band(rng, n, 240.0, 920.0) * (0.45 + 0.55 * _ambient_lfo(n, 2.0, 1.4))
        whistle = _ambient_band(rng, n, 680.0, 1450.0) * (0.25 + 0.75 * _ambient_lfo(n, 1.0, 2.7))
        sub_ice = np.sin(TAU * 48.0 * t + 0.5 * np.sin(TAU * 0.2 * t)) * 0.14
        x = 0.52 * low_wind + 0.38 * mid_wind + 0.18 * whistle + sub_ice
    elif biome == "drowned_causeway":
        # Steady dark coastal sea-fort swell + distant rolling tide wash + wet misty breeze
        swell_lfo = 0.38 + 0.62 * _ambient_lfo(n, 2.0, 0.5)
        low_surf = _ambient_band(rng, n, 42.0, 220.0) * swell_lfo
        foam = _ambient_band(rng, n, 220.0, 1280.0) * (0.30 + 0.70 * _ambient_lfo(n, 2.0, 1.2))
        mist = _ambient_band(rng, n, 900.0, 2600.0) * (0.40 + 0.60 * _ambient_lfo(n, 1.0, 2.4))
        x = 0.56 * low_surf + 0.36 * foam + 0.14 * mist
    elif biome == "wilderness":
        # Nocturnal dark forest canopy wind + soft distant foliage air
        canopy_lo = _ambient_band(rng, n, 70.0, 320.0) * (0.50 + 0.50 * _ambient_lfo(n, 1.0, 0.8))
        leaves = _ambient_band(rng, n, 380.0, 1850.0) * (0.38 + 0.62 * _ambient_lfo(n, 2.0, 2.1))
        night_air = _ambient_band(rng, n, 1400.0, 3200.0) * 0.10
        x = 0.50 * canopy_lo + 0.34 * leaves + night_air
    elif biome == "caves":
        # Deep hollow subterranean cavern draft + dark resonant earth-hum
        draft = _ambient_band(rng, n, 45.0, 210.0) * (0.55 + 0.45 * _ambient_lfo(n, 1.0, 0.4))
        tunnel = _ambient_band(rng, n, 180.0, 620.0) * (0.42 + 0.58 * _ambient_lfo(n, 2.0, 1.9))
        hum = (0.14 * np.sin(TAU * 58.0 * t) + 0.08 * np.sin(TAU * 87.0 * t + 0.7))
        x = 0.58 * draft + 0.34 * tunnel + hum
    elif biome == "sanctuary":
        # Molten caldera magma rumble + deep volcanic cathedral furnace airflow
        magma = _ambient_band(rng, n, 34.0, 155.0) * (0.62 + 0.38 * _ambient_lfo(n, 1.0, 1.1))
        furnace = _ambient_band(rng, n, 160.0, 740.0) * (0.45 + 0.55 * _ambient_lfo(n, 2.0, 0.2))
        ash_air = _ambient_band(rng, n, 680.0, 2100.0) * 0.12
        drone = 0.12 * np.sin(TAU * 52.0 * t + 0.3 * np.sin(TAU * 0.3 * t))
        x = 0.58 * magma + 0.34 * furnace + ash_air + drone
    elif biome == "arena":
        # Ominous Blood Pit amphitheatre wind + distant warm torch roar
        pit_wind = _ambient_band(rng, n, 52.0, 240.0) * (0.52 + 0.48 * _ambient_lfo(n, 1.0, 0.6))
        torch_air = _ambient_band(rng, n, 240.0, 1150.0) * (0.45 + 0.55 * _ambient_lfo(n, 3.0, 1.5))
        x = 0.58 * pit_wind + 0.36 * torch_air
    else:  # town
        # Calm Hearthstead breeze + subtle warm distant hearth-air
        breeze = _ambient_band(rng, n, 80.0, 380.0) * (0.55 + 0.45 * _ambient_lfo(n, 1.0, 0.2))
        air = _ambient_band(rng, n, 380.0, 1400.0) * (0.42 + 0.58 * _ambient_lfo(n, 2.0, 1.8))
        x = 0.55 * breeze + 0.28 * air

    # Warm master low-pass so ambient beds sit softly beneath music & combat
    sos = signal.butter(2, 2400.0 if biome in ("caves", "sanctuary") else 3200.0, "lowpass", fs=SR, output="sos")
    x = signal.sosfilt(sos, x)
    looped = _make_seamless_loop(x, loop_seconds, xf)
    # Normalize softly to -16 dBFS peak so ambient beds have huge headroom and zero clipping
    peak = float(np.max(np.abs(looped))) + 1e-9
    return (looped * (10.0 ** (-12.0 / 20.0) / peak)).astype("<f4")


BANK = (
    # Drowned Causeway (5 takes per combat cue + 4 takes per ambient one-shot)
    (anchor_slam, -4.0, (
        "heavy iron anchor drop / wide splash",
        "deep cavernous clang / long chain settle",
        "sharp fluke impact / tight shockwave",
        "muffled wet-stone distant anchor slam",
        "warm echoey sea-wall fluke impact",
    )),
    (fin_lunge, -5.5, (
        "ripping surf breach / wet snap-hiss",
        "deep churning breach / raspy lunge",
        "fast whip breach / razor snap",
        "muffled tide-crest breach lunge",
        "warm low splash breach snap",
    )),
    (acid_lob, -6.0, (
        "pressurized chitin siphon belch",
        "deep hollow gulping lob",
        "snappy tight acid spit",
        "muffled wet carapace siphon",
        "low viscous pressurized lob",
    )),
    (acid_burst, -4.5, (
        "thick viscous splat / bright sizzle",
        "heavy spreading glob / long corrosive hiss",
        "compact wet pop / crisp fizz",
        "muffled heavy caustic splat",
        "warm bubbling acid splatter",
    )),
    (surge_warn, -5.5, (
        "deep D2 sea-fort foghorn / swelling undertow",
        "low C2 ominous diaphone / heavy swell",
        "piercing E2 harbour horn / brisk undertow",
        "muffled distant sea-mist foghorn",
    )),
    (surge_crash, -4.0, (
        "massive ocean wave break / whitewater roar",
        "colossal deep surf wall / long foam rush",
        "fast crashing comber / sharp spray",
        "muffled heavy sea-wall comber",
    )),
    (tide_lap, -10.0, (
        "distant sea-wall wave lap",
        "low hollow tide slap",
        "brisk foam wash against masonry",
        "muffled dark harbor swell",
    )),
    (hull_creak, -10.0, (
        "waterlogged hull timber groan",
        "deep sunken ship beam creak",
        "tight wet plank shift",
        "muffled distant wreck groan",
    )),
    (harbor_chain, -10.5, (
        "distant iron harbor chain sway",
        "heavy mooring links clink",
        "short damp chain rattle",
        "muffled sea-fort chain shift",
    )),
    (crab_pinch, -4.0, (
        "heavy snappy serrated crab pincer clack-crunch / brine spray",
        "deep massive crusher-claw snap / heavy double-clamp crunch",
        "fast vicious twin-snap pincer clack / locking serrated bite",
    )),
    (crab_shell_clank, -4.5, (
        "dense armored crab-carapace deflection knock / glancing blade ring",
        "heavy plated-shell mineral thud / warm ceramic-chitin resonance",
        "sharp ribbed-carapace edge skitter / bright calcified deflection ping",
    )),
    # Rotten Sea Captain Boss (Drowned Causeway)
    (captain_whistle, -5.0, (
        "cracked brass boatswain call / rising-falling sea-cave trill",
        "ghostly double-trill bosun pipe / deep cavern echo",
        "sharp summoning maritime whistle / airy pea-flutter",
    )),
    (captain_cannon, -3.0, (
        "booming spectral broadside cannon / timber gunport & chain recoil",
        "deep low-bore harbor cannon blast / heavy chain whip",
        "sharp oak-slap cannon fire / crisp iron breeching rattle",
        "muffled sea-mist broadside thunder / heavy sub punch",
    )),
    (captain_cannon_lock, -5.5, (
        "tense 1.1s metallic targeting hum / sharp brass lock-on click",
        "low haunted sextant whine / crisp iron detent snap",
        "climbing steel sight-whine / brisk mechanical latch",
    )),
    (captain_mine_bounce, -4.5, (
        "heavy hollow rusted-iron mine ricochet clang / surf splash",
        "deep riveted sea-mine ring / wide causeway splash burst",
        "tight iron-horn mine skip / muffled metallic ping",
        "warm wet-stone mine tumble clang / foam spray",
    )),
    (captain_mine_blast, -2.8, (
        "massive submerged depth-charge mine blast / shrapnel spray",
        "deep abyssal shockwave detonation / towering water plume",
        "sharp shallow-water naval mine explosion / iron fragments",
        "muffled heavy sea-floor depth-charge boom / rubble splash",
    )),
    (captain_chain_yank, -4.0, (
        "taut iron anchor-chain harp pluck / cyan sea-lightning snap",
        "deep tensioned chain whip / heavy metallic rattle & arc",
        "sharp steel-link yank twang / crisp crackling sea-bolt",
        "muffled wet anchor-chain lash / sizzling lightning discharge",
    )),
    (captain_maelstrom, -3.5, (
        "roaring oceanic whirlpool turbine surge / creaking hull & gale",
        "deep swirling abyssal maelstrom / groaning timbers & howl",
        "fierce churning vortex water surge / cyclonic sea-wind",
    )),
    (captain_emerge, -3.0, (
        "treasure-mound ambush burst / gold coin shower & admiral roar",
        "erupting seawater hoard breach / bullion cascade & sea-cave bellow",
    )),
    # Pale Gorge (5 takes per combat cue w/ muffled variations + 4 takes per ambient cue)
    (ram_skid, -5.0, (
        "beast snort-bellow / grinding ice skid",
        "low guttural roar / long jagged ice scrape",
        "sharp huff / high glacial skid",
        "muffled snowpack ram charge skid",
        "deep sub-glacial hoof scrape bellow",
    )),
    (shard_shatter, -5.0, (
        "crisp ice-glass burst / crystal rain",
        "wide crystalline smash / tumbling shards",
        "tight high-pitch shatter / quick tinkle",
        "muffled hollow frost-pop burst",
        "warm snow-damped ice shatter",
    )),
    (lance_throw, -6.5, (
        "razor frost-lance wind-whistle whoosh",
        "deep sweeping glacial javelin pass",
        "fast high-whistling icicle whip",
        "muffled cold-air spear whoosh",
        "warm arctic gust javelin fling",
    )),
    (lance_pin, -4.5, (
        "violent ice-impale crack / resonant chime-thud",
        "deep glacier spike drive / hollow ring",
        "sharp crystalline skewer / bright cleave",
        "muffled deep sub-ice lance thud",
        "warm glacial crack & muted chime",
    )),
    (monolith_shatter, -3.5, (
        "colossal glacier fracture / multi-layer shrapnel",
        "seismic ice-shelf collapse / crystal deluge",
        "explosive monolith burst / fast shard shower",
        "muffled subterranean ice-wall collapse",
        "deep canyon-echoing glacier shatter",
    )),
    (ice_sling, -6.0, (
        "sleek skate-blade carve / shimmering glide",
        "long accelerating ice-sling / crystalline arc",
        "fast high-edge skate flick / bright frost trail",
        "muffled powder-carve ice dash",
        "warm swift glacial skate slide",
    )),
    (glacier_creak, -9.5, (
        "distant deep glacier shelf groan",
        "low sub-glacial ice tension creak",
        "hollow chasm fissure groan",
        "muffled frost-wall stress shift",
    )),
    (chasm_gust, -10.5, (
        "distant icy ravine wind gust",
        "low hollow gorge draft",
        "cold alpine cliff whistle gust",
        "muffled snowfield wind sweep",
    )),
    (crystal_shift, -11.0, (
        "distant frost needles settling",
        "soft ice-shelf crystal tinkle",
        "sparse muffled icicle shift",
        "gentle glacial shimmer drop",
    )),
    (rime_whip, -4.5, (
        "razor crystalline ice-whip lash snap",
        "deep sweeping frost-tendril whip crack",
        "fast twin-cord glacial whip flick",
        "muffled snow-damped ice-whip lash",
        "warm canyon-echoing frost whip",
    )),
    (rime_swipe, -6.0, (
        "frozen-timber claw swipe snap",
        "low gnarled ice-knuckle hook",
        "muffled glacial bark backhand",
        "brittle crystalline claw slash",
    )),
    # Glacier Sovereign Boss (Pale Gorge)
    (sovereign_spear_rise, -4.0, (
        "40 jagged icicle spears ripping violently out of chasm ice walls",
        "deep sub-glacial spear-wall eruption / crystalline fracture wave",
        "fast surging ice-spear chorus tearing from canyon cliffs",
        "muffled heavy frost-wall spear upheaval / canyon echo",
    )),
    (sovereign_spear_lock, -5.0, (
        "tense 1.0s crystalline harmonic hum / razor prism lock-on snap",
        "low glacial chord lock climb / crisp crystal-chime detent",
        "high-shimmer frost-sighting lock hum / sharp ice latch",
    )),
    (sovereign_spear_fire, -3.0, (
        "supersonic crystalline lance volley / thunderous ice-pillar impale",
        "four-lance glacial barrage whoosh / heavy shattering impact",
        "rapid jagged icicle-spear salvo / crisp frost-pillar strike",
        "muffled storm-wind spear volley / deep sub-glacial slam",
    )),
    (sovereign_monolith_roll, -3.0, (
        "grinding tumbling ice-block roar / explosive shrapnel shotgun blast",
        "heavy seismic glacier boulder roll / shattering crystal detonation",
        "fast rumbling ice-monolith tumble / sharp ice-buckshot burst",
        "muffled snow-packed monolith crash / wide glacial shrapnel spray",
    )),
    (sovereign_black_ice, -3.8, (
        "arena-wide black-ice flash-freeze crackle / crystalline buzzsaw whirr",
        "deep sub-zero mirror-floor freeze wave / spinning ice-disc buzz",
        "fast brittle frost-lattice sweep / razor crystalline saw whirr",
    )),
    (sovereign_chakram_bounce, -4.5, (
        "razor spinning ice-chakram ricochet ping / Doppler blade whir",
        "deep crystal-steel chakram wall bounce / frost chip spray",
        "high singing glacier-disc deflection ping / tight canyon echo",
        "muffled snow-bank chakram ricochet / metallic crystal hum",
    )),
    (sovereign_chasm_split, -2.5, (
        "colossal 60ft crystal blade cleave / chasm tearing roar & tectonic slam-shut",
        "seismic glacier-rending slash / abyssal split & earth-shattering close",
        "swift colossal frost-cleave / ripping canyon fissure & heavy slam",
    )),
    (sovereign_prism_core, -2.8, (
        "magnetic crystal vortex pull / refracted prism frost-beam & whiteout detonation",
        "deep glacial core suction / radiant harmonic beam & blinding shatter",
        "rapid crystal-vortex convergence / piercing-free prism beam & blast",
    )),
    # Briarwood (Wilderness)
    (timber_creak, -10.0, (
        "ancient deadwood bough groan",
        "low forest trunk wind creak",
        "dry canopy branch twist",
        "muffled nocturnal timber shift",
    )),
    (briar_rustle, -11.0, (
        "thorny bramble wind rustle",
        "dead forest leaves brushing",
        "crisp dry briar stir",
        "muffled thicket movement",
    )),
    (wood_call, -11.5, (
        "distant hollow night-owl call",
        "low muffled forest echo coo",
        "faint nocturnal canopy hoot",
        "deep distant briarwood call",
    )),
    (root_slam, -4.5, (
        "heavy gnarled gallowsroot timber slam",
        "deep hollow deadwood ground impact",
        "muffled root-knuckle earth thud",
        "warm splintering timber crash",
    )),
    (warden_scrape, -7.5, (
        "hollow warden deadwood & lantern scrape",
        "low eerie bark-and-iron telegraph",
        "dry hollow staff drag",
        "muffled warden cage rattle",
    )),
    (stalker_hiss, -7.5, (
        "ossuary stalker dry bone-rush hiss",
        "rattling rib-lunge air snap",
        "fast hollow stalker strike hiss",
        "muffled dry-bone dash hiss",
    )),
    # Hollow Beneath (Caves)
    (cave_drip, -10.5, (
        "echoing cavern water drip",
        "double subterranean stone droplet",
        "bright hollow stalactite plop",
        "low deep pool drip echo",
        "muffled distant cave drip",
    )),
    (rock_tumble, -10.5, (
        "distant cavern shale pebble tumble",
        "shifting dark stone gravel slide",
        "sparse echoing rock clatter",
        "muffled tunnel scree settle",
    )),
    (cave_moan, -10.5, (
        "hollow subterranean tunnel draft sigh",
        "low cavern arch wind moan",
        "eerie deep stone chamber exhale",
        "muffled underground fissure draft",
    )),
    (ocular_chitter, -7.0, (
        "ocular spider chitin mandible chitter",
        "rapid hollow carapace click burst",
        "short sharp spider jaw snap",
        "muffled subterranean chitin rattle",
        "warm low carapace clack",
    )),
    (ocular_gaze, -6.5, (
        "ocular spider resonant optic beam hum",
        "deep pulsing gaze charge thrum",
        "tight focused arcane eye-lock",
        "muffled hollow gaze resonance",
    )),
    (ocular_leap, -6.5, (
        "ocular spider elastic launch thump",
        "heavy chitin spring jump",
        "fast spiderling pounce thump",
        "muffled damp-stone leap",
    )),
    (demon_snarl, -7.5, (
        "low cavern demon guttural snarl",
        "deep muffled subterranean growl",
        "raspy sulfur-throat windup snarl",
        "warm distant cavern demon rumble",
        "hollow dark-stone demon hiss-growl",
    )),
    # Black Sanctuary (Volcanic Cathedral)
    (magma_bubble, -9.5, (
        "thick molten lava blister pop",
        "heavy slow caldera bubble burst",
        "compact glowing magma plop",
        "muffled distant lava pool swell",
        "warm deep slag vent bubble",
    )),
    (obsidian_crack, -9.5, (
        "thermal stress obsidian pillar crack",
        "deep volcanic glass fracture",
        "sharp cooled-magma split",
        "muffled distant basalt crack",
    )),
    (sanctuary_toll, -9.5, (
        "distant muffled obsidian cathedral bell",
        "deep low volcanic sanctuary gong",
        "eerie hollow iron-stone chime",
        "warm distant altar toll tremor",
    )),
    (brimstone_charge, -5.0, (
        "brimstone ram volcanic snort & slag skid",
        "deep molten-hoof charge scrape",
        "fierce cinder-dust ram rush",
        "muffled heavy caldera charge",
    )),
    (magma_erupt, -5.0, (
        "pressurized caldera vent eruption",
        "deep roaring lava plume burst",
        "fast volcanic slag breach",
        "muffled subterranean magma surge",
    )),
    (salamander_hiss, -7.5, (
        "magma salamander steam-sizzle hiss",
        "hot volcanic scalding lunge",
        "sharp ember-vapor snap hiss",
        "muffled sulfurous steam dart",
    )),
    # Blood Pit (Arena)
    (chain_rattle, -10.0, (
        "suspended iron pit chains clink",
        "heavy arena shackle sway",
        "short damp gate chain rattle",
        "muffled amphitheatre iron links",
    )),
    (pit_draft, -10.5, (
        "low stone amphitheatre wind swirl",
        "ominous blood-pit corridor draft",
        "hollow wall-ring air sweep",
        "muffled sunken arena wind",
    )),
    (brazier_pop, -11.0, (
        "iron torch-bowl ember crackle",
        "warm oil-brazier flame puff",
        "sharp dry cinder pop",
        "muffled distant pit fire crackle",
    )),
    (arena_horn, -6.5, (
        "grim low blood-pit iron warhorn",
        "deep ominous amphitheatre horn",
        "resonant iron-bore arena blast",
    )),
)

FROST_HOUND_VOICE_BANK = (
    ("snarl", frost_hound_snarl, -7.5, (
        "muffled frost-jaw crystalline chitter",
        "low cold-breath hound snarl",
        "brittle ice-fang warning snap",
        "hollow glacial throat click",
        "warm snow-muffled hound hiss",
    )),
    ("death", frost_hound_death, -7.0, (
        "muted brittle frost-snuff crack",
        "hollow icy shatter exhale",
        "short cold crystal collapse",
        "damped snowpack ice pop",
        "low muffled frost-core break",
    )),
)

RIME_SAPLING_VOICE_BANK = (
    ("chatter", rime_sapling_chatter, -7.5, (
        "hollow frozen-wood rattle chatter",
        "low creaking ice-bark warning",
        "brittle twig-jaw frost click",
        "muffled glacial sapling snarl",
        "eerie hollow crystalline wood rasp",
    )),
    ("death", rime_sapling_death, -6.5, (
        "hollow frozen-sapling crack collapse",
        "splintering ice-bark tumble",
        "short brittle frost-trunk snap",
        "muffled glacier root shatter",
        "warm resonant ice-wood fall",
    )),
)

SEA_CAPTAIN_VOICE_BANK = (
    ("attack", sea_captain_attack, -5.0, (
        "deep brine-soaked undead pirate war-snarl",
        "double-syllable raspy deck-command bark",
        "low guttural drowned-admiral lunge growl",
        "explosive wet-lung pirate battle shout",
        "cavernous brine-choked admiral bellow",
    )),
    ("death", sea_captain_death, -4.5, (
        "dramatic hollow collapsing drowned-admiral death groan / bubbling water",
        "deep sinking pirate-captain death rattle / dark surf bubbles",
        "raspy stunned admiral collapse / fading underwater bubbles",
        "cavernous brine-logged death exhale / rising sea-foam bubbles",
    )),
)

# All 20 creature & boss spatial voice banks:
# (voice_id, seed_prefix, buffer_seconds, bank_tuple)
ALL_VOICE_BANKS = (
    ("frost_hound", "voice-frost-hound", 1.2, FROST_HOUND_VOICE_BANK),
    ("rime_sapling", "voice-rime-sapling", 1.2, RIME_SAPLING_VOICE_BANK),
    ("sea_captain", "voice-sea-captain", 2.8, SEA_CAPTAIN_VOICE_BANK),
    ("hollow_warden", "voice-hollow-warden", 2.2, (
        ("attack", hollow_warden_attack, -6.5, (
            "hollow creaking ironwood timber groan",
            "deep deadwood warden rasp-creak",
            "tight dry ironwood bark snarl",
            "muffled lantern-bearer wood rattle",
        )),
        ("death", hollow_warden_death, -6.0, (
            "dry splintering ironwood collapse",
            "hollow rattling deadwood & bone fall",
            "sharp cracked timber warden death",
            "muffled collapsing ossuary wood groan",
        )),
    )),
    ("the_lich", "voice-the-lich", 2.6, (
        ("attack", the_lich_attack, -5.0, (
            "cavernous bone-chilling spectral hiss",
            "low echoing lich whisper-incantation",
            "icy ghostly crypt-lord snarl-hiss",
            "deep undead phylactery chant hiss",
            "hollow bone-rattling spectral command",
        )),
        ("death", the_lich_death, -4.5, (
            "shattering phylactery collapse / hollow lich death-sigh",
            "deep fractured soul-vessel implosion / crypt fade",
            "crisp crystalline phylactery break / bone scatter",
            "cavernous unraveling lich spirit exhale",
        )),
    )),
    ("hell_goat", "voice-hell-goat", 2.2, (
        ("attack", hell_goat_attack, -6.5, (
            "guttural volcanic cloven-beast snarl-bleat",
            "deep tremolo cinder-devil snarl",
            "sharp raspy hell-goat horn bark",
            "muffled sulfurous cloven-beast growl",
        )),
        ("death", hell_goat_death, -6.0, (
            "falling demon-goat groan / cinder crumble",
            "deep volcanic beast collapse / ash puff",
            "short guttural cinder-devil death bleat",
            "muffled sizzling ember-goat collapse",
        )),
    )),
    ("succubus", "voice-succubus", 2.2, (
        ("attack", succubus_attack, -6.5, (
            "eerie dark-fantasy demonic whisper-wail",
            "low haunted shadow-harmonic whisper",
            "breathy ominous demonic chant-wail",
            "muffled echoing dark whisper-lure",
        )),
        ("death", succubus_death, -6.0, (
            "hollow dissipating demonic sigh",
            "falling breathy minor shadow exhale",
            "evaporating dark-cavern spirit sigh",
            "muffled ghostly fading whisper-death",
        )),
    )),
    ("spawn", "voice-spawn", 2.0, (
        ("attack", spawn_attack, -7.0, (
            "sizzling imp steam hiss-chitter",
            "rapid scalding salamander click-hiss",
            "sharp cinder-imp warning hiss",
            "muffled sulfurous spawn chitter",
        )),
        ("death", spawn_death, -6.5, (
            "bubbling molten melt-fizz",
            "sizzling steam exhale / magma pop",
            "short scalding imp dissolve",
            "muffled bubbling lava-spawn collapse",
        )),
    )),
    ("beast", "voice-beast", 2.4, (
        ("attack", beast_attack, -5.5, (
            "thunderous sub-bass horned demon bellow",
            "deep seismic volcanic beast roar",
            "fierce chest-rumbling brimstone bellow",
            "muffled cavernous bull-demon snarl",
        )),
        ("death", beast_death, -5.0, (
            "heavy seismic horned-beast collapse",
            "deep descending demon groan / rock thud",
            "crushing volcanic brute fall",
            "muffled earth-shaking beast death",
        )),
    )),
    ("gargoyle", "voice-gargoyle", 2.2, (
        ("attack", gargoyle_attack, -6.5, (
            "grinding stone-jaw gargoyle screech",
            "deep scraping granite throat rasp",
            "sharp lithic stone-fang snarl",
            "muffled cathedral basalt growl",
        )),
        ("death", gargoyle_death, -5.5, (
            "crumbling granite gargoyle shatter",
            "heavy hollow basalt fracture / rock tumble",
            "sharp stone-wing collapse / gravel cascade",
            "muffled cavernous granite crumble",
        )),
    )),
    ("screech_bat", "voice-screech-bat", 2.0, (
        ("attack", screech_bat_attack, -7.5, (
            "subterranean echolocation sonar chitter",
            "rapid muffled cave-bat click burst",
            "short hollow sonar pulse & wing puff",
            "warm echoing cavern bat chitter",
        )),
        ("death", screech_bat_death, -7.0, (
            "muted falling sonar squeak / wing flutter",
            "tumbling leather-wing bat collapse",
            "short dark-cave bat snuff & flutter",
            "muffled descending cavern bat drop",
        )),
    )),
    ("ocular", "voice-ocular", 2.0, (
        ("attack", ocular_attack, -7.0, (
            "chitinous mandible click-hiss",
            "rapid hollow arachnid jaw snap",
            "tight subterranean spider hiss",
            "muffled dark-stone chitin clack",
        )),
        ("death", ocular_death, -6.5, (
            "wet arachnid shell pop / ichor burst",
            "heavy chitin rupture / shrinking leg rattle",
            "short crisp spiderling splat-collapse",
            "muffled damp-cavern arachnid burst",
        )),
    )),
    ("blood_spawn", "voice-blood-spawn", 2.2, (
        ("attack", blood_spawn_attack, -6.5, (
            "wet visceral pulsing squelch-hiss",
            "heavy fleshy maw-matriarch gurgle",
            "quick slick crimson-spawn lunge hiss",
            "muffled organic pulsing throat squelch",
        )),
        ("death", blood_spawn_death, -6.0, (
            "viscous crimson membrane rupture",
            "heavy wet blood-sac pop / bubbling sigh",
            "tight organic splatter collapse",
            "muffled deflating flesh-spawn burst",
        )),
    )),
    ("anchor_brute", "voice-anchor-brute", 2.4, (
        ("attack", anchor_brute_attack, -5.5, (
            "deep waterlogged diver-bell groan",
            "hollow brass-helmet barnacle bellow",
            "heavy iron-clad harbor brute snarl",
            "muffled sunken diver cavity roar",
        )),
        ("death", anchor_brute_death, -5.0, (
            "waterlogged diver-suit collapse / anchor splash",
            "deep sinking bell-groan / heavy chain slump",
            "crashing barnacle-iron fall into surf",
            "muffled drowned brute submerge",
        )),
    )),
    ("fin_stalker", "voice-fin-stalker", 2.0, (
        ("attack", fin_stalker_attack, -6.5, (
            "wet amphibious gill-snarl / tide rasp",
            "deep slithering surf-stalker hiss",
            "sharp lunging sea-fin snap bark",
            "muffled wet-scale coastal stalker snarl",
        )),
        ("death", fin_stalker_death, -6.0, (
            "wet choking amphibious gasp / foaming splash",
            "sinking gill-bubble death rattle",
            "short surf-collapsed fin-stalker rasp",
            "muffled tidal amphibious exhale",
        )),
    )),
    ("abyssal_mortar", "voice-abyssal-mortar", 2.2, (
        ("attack", abyssal_mortar_attack, -6.0, (
            "hollow armored crustacean clack / acid belch",
            "deep pressurized sea-carapace siphon gulp",
            "sharp pincer-shell snap / corrosive belch",
            "muffled abyssal crustacean gorge snarl",
        )),
        ("death", abyssal_mortar_death, -5.5, (
            "cracking crustacean carapace / fizzing acid rupture",
            "heavy armored shell collapse / caustic bubbles",
            "sharp mortar-sac split / sizzling hiss",
            "muffled sunken carapace dissolve",
        )),
    )),
    ("reef_crab", "voice-reef-crab", 2.4, (
        ("alert", reef_crab_alert, -6.5, (
            "rapid aggressive mandible clicking rattle / wet gill-foam hiss",
            "double-burst territorial crab chatter / frothy sea-foam snort-hiss",
        )),
        ("attack", reef_crab_attack, -6.0, (
            "ferocious snapping claw clack / guttural hollow crustacean click",
            "savage twin-claw clack ambush / deep carapace stridulation click",
        )),
        ("hurt", reef_crab_hurt, -6.5, (
            "brittle cracking chitin yelp / muffled domed carapace thud",
            "cracking shell-plate knock / startled crustacean stridulation yelp",
        )),
        ("death", reef_crab_death, -5.5, (
            "shattering crab shell collapse / bubbling tidewater deflate",
            "heavy split-carapace cave-in / slowing frothy tide-bubble deflate",
        )),
        ("idle", reef_crab_idle, -8.5, (
            "quiet sideways skittering leg ticks / subtle mouthpart foam bubbles",
            "cautious tidal-stone crab scurry / faint bubbling gill clicks",
        )),
    )),
    ("glacier_ram", "voice-glacier-ram", 2.4, (
        ("attack", glacier_ram_attack, -5.5, (
            "frost-cracking alpine horn bellow",
            "deep glacier-wall mountain ram roar",
            "sharp icy tusk-snort bellow",
            "muffled snowfield alpine horn snarl",
        )),
        ("death", glacier_ram_death, -5.0, (
            "icy avalanche ram collapse / snowpack thud",
            "deep falling frost-beast groan / ice tumble",
            "heavy glacial horn crash / shard slide",
            "muffled frozen canyon ram death",
        )),
    )),
    ("frost_valkyrie", "voice-frost-valkyrie", 2.4, (
        ("attack", frost_valkyrie_attack, -6.0, (
            "ethereal icy crystalline choir-shriek",
            "haunted minor-chord glacial valkyrie call",
            "bright shimmering frost-choir war-cry",
            "muffled cold-wind valkyrie harmony",
        )),
        ("death", frost_valkyrie_death, -5.5, (
            "shattering glass-prism valkyrie collapse",
            "descending ethereal ice-choir crystal shatter",
            "luminous fractured prism sigh / shard rain",
            "muffled glacial wing-glass dissolve",
        )),
    )),
    ("glacier_sovereign", "voice-glacier-sovereign", 2.6, (
        ("attack", glacier_sovereign_attack, -4.5, (
            "regal booming sub-zero frozen warlord roar",
            "deep ice-cathedral sovereign battle bellow",
            "commanding glacial-throne frost snarl",
            "cavernous sub-zero warlord proclamation roar",
            "thunderous frosted-iron sovereign bellow",
        )),
        ("death", glacier_sovereign_death, -4.0, (
            "colossal warlord groan / shattering crystal-crown death",
            "deep descending sovereign collapse / glacial crown avalanche",
            "regal fractured ice-crown shatter / canyon fade",
            "cavernous sub-zero monarch death roar / prism deluge",
        )),
    )),
)

AMBIENT_BIOMES = (
    "pale_gorge",
    "drowned_causeway",
    "wilderness",
    "caves",
    "sanctuary",
    "arena",
    "town",
)


def audition(entries) -> None:
    markers = ["start_s\tfile"]
    with wave.open(str(QA / "audition.wav"), "wb") as wav:
        wav.setparams((1, 2, SR, 0, "NONE", "not compressed"))
        for name, k, x in entries:
            markers.append(f"{wav.getnframes() / SR:.4f}\t{name}")
            wav.writeframesraw(np.rint(x * 32767).astype("<i2").tobytes())
            wav.writeframesraw(bytes(round(SR * (0.45 if k == 0 else 0.16)) * 2))
    (QA / "audition.tsv").write_text("\n".join(markers) + "\n", encoding="utf-8")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--mosaic", action="store_true", help="Also sequence decoded takes under .runtime/biome-audio/")
    args = parser.parse_args()
    QA.mkdir(parents=True, exist_ok=True)
    mosaic = []
    manifest = {
        "source": "tools/build_biome_audio.py",
        "license": "CC BY-NC-SA 4.0 (LICENSE.md section 3)",
        "inputs": "Original seeded synthesis only; no recordings, model weights or sample libraries.",
        "seed_scheme": "little-endian first 8 bytes of SHA-256(UTF-8 biome-v2/<stem_NN>), PCG64",
        "format": "48 kHz mono Ogg Vorbis q6",
        "toolchain": {
            "numpy": np.__version__,
            "scipy": scipy.__version__,
            "ffmpeg": command(["ffmpeg", "-version"]).decode(errors="replace").splitlines()[0],
        },
        "cues": [],
        "voices": [],
        "ambient": [],
    }
    with tempfile.TemporaryDirectory(prefix="biome-render-", dir=QA) as stage_str:
        stage = Path(stage_str)
        workers = min(10, max(4, (os.cpu_count() or 8) // 2))

        def _render_foley(recipe, target, k, label, out_path):
            stem = recipe.__name__
            key = f"{stem}_{k + 1:02d}"
            seed = int.from_bytes(hashlib.sha256(f"biome-v2/{key}".encode()).digest()[:8], "little")
            bed = BiomeBed(seed)
            recipe(bed, k)
            decoded, metrics = encode_and_measure(out_path, master(bed.x, target))
            row = {
                "stem": stem, "take": k + 1, "cue": label, "file": out_path.name,
                "seed_hex": f"{seed:016x}", **metrics,
            }
            return row, (out_path.name, k, decoded) if args.mosaic else None

        def _render_voice(voice_id, seed_prefix, seconds, stem, recipe, target, k, label, out_path):
            key = f"{stem}_{k + 1:02d}"
            seed = int.from_bytes(hashlib.sha256(f"{seed_prefix}/{key}".encode()).digest()[:8], "little")
            bed = BiomeBed(seed, seconds=seconds)
            recipe(bed, k)
            decoded, metrics = encode_and_measure(out_path, master(bed.x, target))
            row = {
                "voice": voice_id, "stem": stem, "take": k + 1, "cue": label,
                "file": out_path.name, "seed_hex": f"{seed:016x}", **metrics,
            }
            return row, (f"{voice_id}/{out_path.name}", k, decoded) if args.mosaic else None

        def _render_ambient(biome, out_path):
            key = f"amb_{biome}"
            seed = int.from_bytes(hashlib.sha256(f"ambient-v1/{key}".encode()).digest()[:8], "little")
            loop_pcm = build_ambient_bed(biome, seed, loop_seconds=10.0)
            _decoded, metrics = encode_and_measure(out_path, loop_pcm)
            return {"biome": biome, "file": out_path.name, "seed_hex": f"{seed:016x}", **metrics}

        voice_stages: dict[str, Path] = {}
        for voice_id, _sp, _sec, _bank in ALL_VOICE_BANKS:
            vdir = stage / f"voice_{voice_id}"
            vdir.mkdir()
            voice_stages[voice_id] = vdir
        amb_stage = stage / "ambient"
        amb_stage.mkdir()

        with concurrent.futures.ThreadPoolExecutor(max_workers=workers) as pool:
            foley_futs = []
            for recipe, target, labels in BANK:
                stem = recipe.__name__
                for k, label in enumerate(labels):
                    path = stage / f"{stem}_{k + 1:02d}.ogg"
                    foley_futs.append(pool.submit(_render_foley, recipe, target, k, label, path))

            voice_futs = []
            for voice_id, seed_prefix, seconds, bank in ALL_VOICE_BANKS:
                vdir = voice_stages[voice_id]
                for stem, recipe, target, labels in bank:
                    for k, label in enumerate(labels):
                        path = vdir / f"{stem}_{k + 1:02d}.ogg"
                        voice_futs.append(pool.submit(
                            _render_voice, voice_id, seed_prefix, seconds, stem, recipe, target, k, label, path
                        ))

            amb_futs = []
            for biome in AMBIENT_BIOMES:
                path = amb_stage / f"amb_{biome}.ogg"
                amb_futs.append(pool.submit(_render_ambient, biome, path))

            for fut in foley_futs:
                row, m_item = fut.result()
                manifest["cues"].append(row)
                if m_item is not None:
                    mosaic.append(m_item)
            for fut in voice_futs:
                row, m_item = fut.result()
                manifest["voices"].append(row)
                if m_item is not None:
                    mosaic.append(m_item)
            for fut in amb_futs:
                manifest["ambient"].append(fut.result())

        (stage / "manifest.json").write_text(json.dumps(manifest, indent=2, allow_nan=False) + "\n", encoding="utf-8")
        OUT.mkdir(parents=True, exist_ok=True)
        for row in manifest["cues"]:
            (stage / row["file"]).replace(OUT / row["file"])
        (stage / "manifest.json").replace(OUT / "manifest.json")

        for voice_id, vdir in voice_stages.items():
            (VOICE_ROOT / voice_id).mkdir(parents=True, exist_ok=True)
        for row in manifest["voices"]:
            voice_id = row["voice"]
            (voice_stages[voice_id] / row["file"]).replace(VOICE_ROOT / voice_id / row["file"])

        AMB_OUT.mkdir(parents=True, exist_ok=True)
        for row in manifest["ambient"]:
            (amb_stage / row["file"]).replace(AMB_OUT / row["file"])

    if args.mosaic:
        audition(mosaic)
        print(f"Audition: {QA / 'audition.wav'} (seek points in audition.tsv)")
    print(
        f"Wrote {len(manifest['cues'])} biome foley takes -> {OUT}, "
        f"{len(manifest['voices'])} creature/boss voices ({len(ALL_VOICE_BANKS)} families) -> {VOICE_ROOT}, "
        f"{len(manifest['ambient'])} seamless ambient beds -> {AMB_OUT}"
    )


if __name__ == "__main__":
    main()
