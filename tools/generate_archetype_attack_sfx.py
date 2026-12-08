"""Generate custom synthesized attack sound effects for all 6 Infinite Tower archetypes.

Each archetype has 3 bespoke combat attack tiers matching ArchetypeCombatSkills.luau
and SkillVfxCatalog.luau (18 cues total):

    Vanguard  (Sword & Shield): vanguard_basic, vanguard_special, vanguard_skill
    Striker   (Daggers):        striker_basic,  striker_special,  striker_skill
    Marksman  (Bow):            marksman_basic, marksman_special, marksman_skill
    Berserker (Greataxe):       berserker_basic, berserker_special, berserker_skill
    Healer    (Tome):           healer_basic,   healer_special,   healer_skill
    Scholar   (Staff):          scholar_basic,  scholar_special,  scholar_skill

Every sound is synthesized deterministically from scratch (no external samples) in
48 kHz 16-bit stereo PCM WAV format with zero leading silence, matching the project's
audio pipeline.

Usage (needs numpy):
    python3 tools/generate_archetype_attack_sfx.py
    python3 tools/generate_archetype_attack_sfx.py --only vanguard scholar
    python3 tools/generate_archetype_attack_sfx.py --out assets/audio/archetype_attacks

Output:
    assets/audio/archetype_attacks/<archetype>_<tier>.wav
    assets/audio/archetype_attacks/manifest.json
"""

from __future__ import annotations

import argparse
import json
import math
import os
import wave
from dataclasses import dataclass
from typing import Callable

import numpy as np

SR = 48000


# =============================================================================
# Core DSP Primitives
# =============================================================================


def db_to_lin(db: float) -> float:
    return 10.0 ** (db / 20.0)


def lin_to_db(x: float) -> float:
    return 20.0 * math.log10(max(x, 1e-12))


def midi_hz(note: float) -> float:
    return 440.0 * (2.0 ** ((note - 69.0) / 12.0))


def pan_gains(pan: float) -> tuple[float, float]:
    """Equal-power stereo pan in [-1, 1]."""
    p = float(np.clip(pan, -1.0, 1.0))
    angle = (p + 1.0) * (math.pi / 4.0)
    return math.cos(angle), math.sin(angle)


def shape_fft(sig: np.ndarray, curve: Callable[[np.ndarray], np.ndarray]) -> np.ndarray:
    """Zero-phase spectral shaping via real FFT."""
    n = len(sig)
    if n == 0:
        return sig
    spec = np.fft.rfft(sig)
    f = np.fft.rfftfreq(n, 1.0 / SR)
    return np.fft.irfft(spec * curve(f), n=n)


def lowpass(sig: np.ndarray, cutoff: float, order: int = 4) -> np.ndarray:
    c = max(cutoff, 1.0)
    return shape_fft(sig, lambda f: 1.0 / np.sqrt(1.0 + (f / c) ** (2 * order)))


def highpass(sig: np.ndarray, cutoff: float, order: int = 4) -> np.ndarray:
    c = max(cutoff, 1.0)
    return shape_fft(sig, lambda f: 1.0 / np.sqrt(1.0 + (c / np.maximum(f, 1e-3)) ** (2 * order)))


def bandpass(sig: np.ndarray, lo: float, hi: float, order: int = 3) -> np.ndarray:
    lo_c = max(lo, 1.0)
    hi_c = max(hi, lo_c + 1.0)
    return shape_fft(
        sig,
        lambda f: (1.0 / np.sqrt(1.0 + (lo_c / np.maximum(f, 1e-3)) ** (2 * order)))
        * (1.0 / np.sqrt(1.0 + (f / hi_c) ** (2 * order))),
    )


def resonant_peak(sig: np.ndarray, center: float, q: float = 4.0, gain: float = 2.0) -> np.ndarray:
    c = max(center, 1.0)
    bw = c / max(q, 0.25)
    return shape_fft(sig, lambda f: 1.0 + (gain - 1.0) / (1.0 + ((f - c) / bw) ** 2))


def swept_bandpass_noise(
    duration: float,
    f_start: float,
    f_end: float,
    q: float,
    rng: np.random.Generator,
    curve_pow: float = 1.0,
) -> np.ndarray:
    """Smooth time-varying resonant bandpass noise via STFT overlap-add (75% overlap)."""
    n = max(64, int(round(duration * SR)))
    noise = rng.standard_normal(n)
    win_size = 512
    hop = win_size // 4
    win = np.hanning(win_size)
    freqs = np.fft.rfftfreq(win_size, 1.0 / SR)

    padded = np.pad(noise, (win_size, win_size))
    out = np.zeros_like(padded)
    norm = np.zeros_like(padded)

    n_frames = (len(padded) - win_size) // hop + 1
    for i in range(n_frames):
        pos = i * hop
        center_sample = pos + win_size // 2 - win_size
        alpha = float(np.clip(center_sample / max(n - 1, 1), 0.0, 1.0)) ** curve_pow
        fc = f_start * ((f_end / max(f_start, 1.0)) ** alpha)
        bw = max(fc / max(q, 0.35), 25.0)
        resp = 1.0 / np.sqrt(1.0 + ((freqs - fc) / bw) ** 2)
        # Keep DC suppressed
        resp[0] = 0.0
        frame = padded[pos : pos + win_size] * win
        filt = np.fft.irfft(np.fft.rfft(frame) * resp, n=win_size) * win
        out[pos : pos + win_size] += filt
        norm[pos : pos + win_size] += win * win

    result = out[win_size : win_size + n] / np.maximum(norm[win_size : win_size + n], 1e-6)
    rms = float(np.sqrt(np.mean(result * result))) + 1e-12
    return result / rms


def env_ad(n: int, attack_s: float, decay_s: float) -> np.ndarray:
    t = np.arange(n, dtype=np.float64) / SR
    att = np.clip(t / max(attack_s, 1e-4), 0.0, 1.0)
    dec = np.exp(-t / max(decay_s, 1e-4))
    return att * dec


def env_asr(n: int, attack_s: float, sustain_s: float, release_s: float) -> np.ndarray:
    t = np.arange(n, dtype=np.float64) / SR
    env = np.ones(n, dtype=np.float64)
    a_end = max(attack_s, 1e-4)
    r_start = attack_s + max(sustain_s, 0.0)
    r_dur = max(release_s, 1e-4)
    rel_t = np.maximum(t - r_start, 0.0)
    env = np.where(t < a_end, t / a_end, env)
    env = np.where(t > r_start, np.exp(-((rel_t) / (r_dur * 0.45)) ** 1.3), env)
    return np.clip(env, 0.0, 1.0)


def pitch_sweep_tone(
    duration: float,
    f_start: float,
    f_end: float,
    tau_s: float,
    decay_s: float,
    attack_s: float = 0.002,
    sat: float = 1.0,
    phase0: float = 0.0,
) -> np.ndarray:
    """Exponentially decaying frequency sweep (impacts, punches, drops, zaps)."""
    n = max(16, int(round(duration * SR)))
    t = np.arange(n, dtype=np.float64) / SR
    tau = max(tau_s, 1e-4)
    # Integral of f_end + (f_start - f_end) * exp(-t/tau)
    phase = 2.0 * math.pi * (f_end * t + (f_start - f_end) * tau * (1.0 - np.exp(-t / tau))) + phase0
    sig = np.sin(phase)
    if sat > 1.0:
        sig = np.tanh(sig * sat) / math.tanh(sat)
    return sig * env_ad(n, attack_s, decay_s)


def modal_ring(
    duration: float,
    modes: list[tuple[float, float, float]],
    attack_s: float = 0.0015,
    pitch_bend_ratio: float = 1.0,
    bend_tau: float = 0.03,
    fm_depth: float = 0.0,
    fm_freq: float = 180.0,
) -> np.ndarray:
    """Inharmonic damped modal resonator (steel blades, shields, crystals, bells)."""
    n = max(16, int(round(duration * SR)))
    t = np.arange(n, dtype=np.float64) / SR
    att = np.clip(t / max(attack_s, 1e-4), 0.0, 1.0)
    mod = fm_depth * np.sin(2.0 * math.pi * fm_freq * t) * np.exp(-t / max(bend_tau, 0.015))
    out = np.zeros(n, dtype=np.float64)
    for freq, amp, dec in modes:
        if pitch_bend_ratio != 1.0:
            f0 = freq * pitch_bend_ratio
            phase = 2.0 * math.pi * (freq * t + (f0 - freq) * bend_tau * (1.0 - np.exp(-t / bend_tau)))
        else:
            phase = 2.0 * math.pi * freq * t
        out += amp * np.sin(phase + mod) * np.exp(-t / max(dec, 1e-4))
    out *= att
    peak = float(np.max(np.abs(out))) + 1e-12
    return out / peak


def karplus_pluck(
    freq: float,
    duration: float,
    rng: np.random.Generator,
    damp: float = 0.992,
    brightness: float = 0.5,
    bend_semitones: float = 0.0,
) -> np.ndarray:
    """Karplus-Strong plucked string synthesis (bowstrings, harps, taut twangs)."""
    n = max(64, int(round(duration * SR)))
    period = max(4, int(round(SR / max(freq, 25.0))))
    # Initial burst shaped by brightness
    init = rng.standard_normal(period)
    if brightness < 0.99:
        init = lowpass(init, max(400.0, freq * (2.0 + 14.0 * brightness)), order=2)
    init -= np.mean(init)
    buf = np.zeros(n, dtype=np.float64)
    buf[:period] = init
    b0 = 0.5 + 0.45 * np.clip(brightness, 0.0, 1.0)
    b1 = 1.0 - b0
    # Tight loop over short duration (~0.2-0.5s) is fast enough or block-stepped by period
    idx = period
    while idx < n:
        step = min(period, n - idx)
        prev = buf[idx - period : idx - period + step]
        prev_shift = np.empty_like(prev)
        prev_shift[0] = buf[idx - period - 1] if (idx - period - 1) >= 0 else 0.0
        if step > 1:
            prev_shift[1:] = prev[:-1]
        buf[idx : idx + step] = damp * (b0 * prev + b1 * prev_shift)
        idx += step
    if abs(bend_semitones) > 0.01:
        # Subtle downward tension bend via resampling
        t = np.arange(n, dtype=np.float64) / SR
        rate = 2.0 ** (bend_semitones * np.exp(-t / 0.04) / 12.0)
        pos = np.cumsum(rate)
        pos = np.clip(pos, 0.0, n - 1.001)
        buf = np.interp(pos, np.arange(n, dtype=np.float64), buf)
    peak = float(np.max(np.abs(buf))) + 1e-12
    return buf / peak


def fm_bell(
    freq: float,
    duration: float,
    ratio: float = 2.0,
    mod_index: float = 2.4,
    mod_decay: float = 0.22,
    amp_decay: float = 0.45,
    attack_s: float = 0.003,
) -> np.ndarray:
    """Luminous FM bell / celesta chime."""
    n = max(16, int(round(duration * SR)))
    t = np.arange(n, dtype=np.float64) / SR
    index = mod_index * np.exp(-t / max(mod_decay, 1e-4))
    mod = index * np.sin(2.0 * math.pi * (freq * ratio) * t)
    sig = np.sin(2.0 * math.pi * freq * t + mod)
    return sig * env_ad(n, attack_s, amp_decay)


def brass_chord(
    freqs: list[float],
    duration: float,
    attack_s: float,
    decay_s: float,
    brightness: float = 1.0,
) -> np.ndarray:
    """Rich harmonic horn/brass swell with dynamic lowpass brightness envelope."""
    n = max(16, int(round(duration * SR)))
    t = np.arange(n, dtype=np.float64) / SR
    out = np.zeros(n, dtype=np.float64)
    for idx, f0 in enumerate(freqs):
        # Slight detune per voice for heroic width
        for det in (-0.0025, 0.0, 0.0025):
            f = f0 * (1.0 + det)
            for h in range(1, 9):
                if f * h >= SR * 0.42:
                    break
                # Saw-brass harmonic tilt
                h_amp = (1.0 / (h ** 1.15)) * (brightness if h > 2 else 1.0)
                h_env = np.exp(-t / max(decay_s * (1.15 - 0.07 * h), 0.08))
                out += h_amp * np.sin(2.0 * math.pi * f * h * t + idx * 0.7) * h_env
    att = np.clip(t / max(attack_s, 0.01), 0.0, 1.0) ** 1.3
    out *= att * np.exp(-t / max(decay_s, 0.1))
    out = lowpass(out, 2400.0 * brightness, order=2)
    out = resonant_peak(out, 620.0, q=1.8, gain=1.6)
    peak = float(np.max(np.abs(out))) + 1e-12
    return out / peak


def choir_pad(
    freqs: list[float],
    duration: float,
    attack_s: float,
    release_s: float,
) -> np.ndarray:
    """Warm celestial vowel-formant pad (Ah/Ooh) for divine sanctuary heals."""
    n = max(16, int(round(duration * SR)))
    t = np.arange(n, dtype=np.float64) / SR
    out = np.zeros(n, dtype=np.float64)
    for i, f0 in enumerate(freqs):
        vib = 1.0 + 0.003 * np.sin(2.0 * math.pi * (4.8 + 0.3 * i) * t + i)
        for det in (-0.003, 0.003):
            phase = 2.0 * math.pi * f0 * (1.0 + det) * np.cumsum(vib) / SR
            for h in range(1, 7):
                out += (1.0 / (h ** 1.45)) * np.sin(h * phase)
    # Soft choral formants around 650 Hz, 1150 Hz, 2700 Hz
    out = shape_fft(
        out,
        lambda f: (
            0.35
            + 1.3 / (1.0 + ((f - 650.0) / 220.0) ** 2)
            + 0.85 / (1.0 + ((f - 1150.0) / 300.0) ** 2)
            + 0.45 / (1.0 + ((f - 2700.0) / 520.0) ** 2)
        )
        / np.sqrt(1.0 + (f / 4200.0) ** 6),
    )
    out *= env_asr(n, attack_s, max(0.0, duration - attack_s - release_s), release_s)
    peak = float(np.max(np.abs(out))) + 1e-12
    return out / peak


def crackle_burst(
    duration: float,
    impulses: int,
    rng: np.random.Generator,
    lo_hz: float = 1200.0,
    hi_hz: float = 9500.0,
    decay_power: float = 1.6,
) -> np.ndarray:
    """Stochastic crackle/spark/debris impulse train (lightning, rock shards, fire)."""
    n = max(32, int(round(duration * SR)))
    sig = np.zeros(n, dtype=np.float64)
    # Concentrate impulses early if decay_power > 1
    u = rng.random(impulses) ** decay_power
    positions = np.clip((u * (n - 32)).astype(int), 0, n - 32)
    amps = rng.uniform(0.35, 1.0, size=impulses) * rng.choice([-1.0, 1.0], size=impulses)
    amps *= np.exp(-2.2 * u)
    for pos, amp in zip(positions, amps):
        width = int(rng.integers(4, 22))
        seg = rng.standard_normal(width) * np.exp(-np.arange(width) / max(width * 0.35, 1.0))
        sig[pos : pos + width] += seg * amp
    sig = bandpass(sig, lo_hz, hi_hz, order=2)
    peak = float(np.max(np.abs(sig))) + 1e-12
    return sig / peak


class SfxCanvas:
    """Stereo 48 kHz sound effect synthesizer buffer."""

    def __init__(self, seconds: float, seed: int):
        self.seconds = seconds
        self.n = int(round(seconds * SR))
        self.buf = np.zeros((2, self.n), dtype=np.float64)
        self.rng = np.random.default_rng(seed)

    def place(self, sig: np.ndarray, start_s: float = 0.0, pan: float = 0.0, gain: float = 1.0) -> None:
        i0 = int(round(start_s * SR))
        if i0 >= self.n:
            return
        if sig.ndim == 1:
            src_start = max(0, -i0)
            dst_start = max(0, i0)
            length = min(len(sig) - src_start, self.n - dst_start)
            if length <= 0:
                return
            gl, gr = pan_gains(pan)
            chunk = sig[src_start : src_start + length] * gain
            self.buf[0, dst_start : dst_start + length] += chunk * gl
            self.buf[1, dst_start : dst_start + length] += chunk * gr
        else:
            src_start = max(0, -i0)
            dst_start = max(0, i0)
            length = min(sig.shape[1] - src_start, self.n - dst_start)
            if length <= 0:
                return
            self.buf[:, dst_start : dst_start + length] += sig[:, src_start : src_start + length] * gain

    def add_reverb(self, decay_s: float, mix: float, damp_hz: float = 5500.0, predelay_s: float = 0.012) -> None:
        """Lush stereo FFT convolution reverb tail."""
        if mix <= 0.0 or decay_s <= 0.0:
            return
        ir_len = min(int(decay_s * SR), self.n)
        pre = int(predelay_s * SR)
        fft_len = 1 << (self.n + ir_len + pre - 1).bit_length()
        freqs = np.fft.rfftfreq(fft_len, 1.0 / SR)
        damp_curve = 1.0 / np.sqrt(1.0 + (freqs / max(damp_hz, 200.0)) ** 2)
        hp_curve = 1.0 / np.sqrt(1.0 + (120.0 / np.maximum(freqs, 1.0)) ** 2)

        wet = np.zeros_like(self.buf)
        for ch in range(2):
            ir = self.rng.standard_normal(ir_len) * np.exp(-6.9 * np.arange(ir_len) / max(ir_len, 1))
            ir = np.concatenate([np.zeros(pre), ir])
            ir_f = np.fft.rfft(ir, n=fft_len) * damp_curve * hp_curve
            sig_f = np.fft.rfft(self.buf[ch], n=fft_len)
            conv = np.fft.irfft(sig_f * ir_f, n=fft_len)[: self.n]
            wet[ch] = conv

        dry_rms = float(np.sqrt(np.mean(self.buf * self.buf))) + 1e-12
        wet_rms = float(np.sqrt(np.mean(wet * wet))) + 1e-12
        self.buf = self.buf * (1.0 - mix * 0.35) + wet * (dry_rms / wet_rms) * mix

    def master(self, target_rms_db: float, ceiling_db: float = -0.8, drive: float = 1.15) -> np.ndarray:
        """DC removal, gentle saturation, target RMS normalization, peak limiting, crisp fades."""
        x = self.buf - np.mean(self.buf, axis=1, keepdims=True)
        for ch in range(2):
            x[ch] = highpass(x[ch], 26.0, order=2)

        # Measure active RMS (frames above -35 dB of peak) so long tails don't over-boost transients
        peak0 = float(np.max(np.abs(x))) + 1e-12
        mono_abs = np.max(np.abs(x), axis=0)
        active = mono_abs > (peak0 * db_to_lin(-32.0))
        if np.any(active):
            rms = float(np.sqrt(np.mean(x[:, active] ** 2))) + 1e-12
        else:
            rms = float(np.sqrt(np.mean(x ** 2))) + 1e-12

        x *= db_to_lin(target_rms_db) / rms
        if drive > 1.0:
            x = np.tanh(x * drive) / math.tanh(drive)

        ceiling = db_to_lin(ceiling_db)
        peak = float(np.max(np.abs(x)))
        if peak > ceiling:
            x *= ceiling / peak

        # 2 ms anti-click onset fade and 35 ms tail fade
        fade_in = min(int(0.002 * SR), self.n // 8)
        if fade_in > 1:
            x[:, :fade_in] *= np.linspace(0.0, 1.0, fade_in)
        fade_out = min(int(0.04 * SR), self.n // 4)
        if fade_out > 1:
            x[:, -fade_out:] *= np.linspace(1.0, 0.0, fade_out) ** 1.4
        return x


# =============================================================================
# 1. VANGUARD (Sword & Shield) — Steel, Iron Tower-Shield & Noble Fortress Ward
# =============================================================================


def synth_vanguard_basic() -> np.ndarray:
    """Shield Strike: crisp weighty broadsword slash with steel shimmer and solid punch."""
    c = SfxCanvas(0.48, seed=101)
    # 1. Broadsword air cleave (mid-high sweeping down)
    whoosh = swept_bandpass_noise(0.24, 2900.0, 480.0, q=2.2, rng=c.rng, curve_pow=0.85)
    whoosh *= env_ad(len(whoosh), 0.014, 0.065)
    c.place(whoosh, 0.0, pan=-0.12, gain=0.95)

    # 2. Steel edge shimmer (tight metallic overtone cut)
    steel = modal_ring(
        0.30,
        [(1820.0, 0.7, 0.075), (2790.0, 1.0, 0.09), (4120.0, 0.65, 0.065), (5680.0, 0.35, 0.045)],
        attack_s=0.002,
        pitch_bend_ratio=1.12,
        bend_tau=0.025,
    )
    c.place(steel, 0.015, pan=0.14, gain=0.42)

    # 3. Solid melee hit punch
    thump = pitch_sweep_tone(0.22, 165.0, 52.0, tau_s=0.028, decay_s=0.065, attack_s=0.002, sat=1.6)
    c.place(thump, 0.022, pan=0.0, gain=0.90)

    # 4. Crisp armor bite transient
    bite = bandpass(c.rng.standard_normal(int(0.07 * SR)), 1200.0, 6200.0, order=2)
    bite *= env_ad(len(bite), 0.001, 0.015)
    c.place(bite, 0.022, pan=0.06, gain=0.55)

    c.add_reverb(0.25, mix=0.14, damp_hz=4800.0)
    return c.master(target_rms_db=-14.5, ceiling_db=-1.2, drive=1.2)


def synth_vanguard_special() -> np.ndarray:
    """Shield Bash: heavy iron tower-shield slam, metallic plate clang, stagger shockwave."""
    c = SfxCanvas(0.82, seed=102)
    # 1. Heavy forward shield heave
    heave = swept_bandpass_noise(0.14, 720.0, 260.0, q=1.5, rng=c.rng)
    heave *= env_ad(len(heave), 0.018, 0.04)
    c.place(heave, 0.0, pan=-0.1, gain=0.65)

    # 2. Colossal iron shield slam sub punch
    slam = pitch_sweep_tone(0.45, 195.0, 42.0, tau_s=0.032, decay_s=0.14, attack_s=0.0015, sat=2.1)
    c.place(slam, 0.025, pan=0.0, gain=1.35)

    # 3. Stiff tower-shield plate clang (resonant iron modes)
    clang = modal_ring(
        0.65,
        [
            (385.0, 0.9, 0.22),
            (790.0, 1.0, 0.20),
            (1340.0, 0.85, 0.16),
            (2180.0, 0.60, 0.12),
            (3390.0, 0.35, 0.085),
        ],
        attack_s=0.001,
        pitch_bend_ratio=1.06,
        bend_tau=0.018,
        fm_depth=1.2,
        fm_freq=310.0,
    )
    c.place(clang, 0.026, pan=0.12, gain=0.72)

    # 4. Impact shock burst (cone stagger wave)
    shock = swept_bandpass_noise(0.42, 2400.0, 220.0, q=1.3, rng=c.rng, curve_pow=0.7)
    shock *= env_ad(len(shock), 0.002, 0.11)
    c.place(shock, 0.028, pan=-0.15, gain=0.75)

    # 5. Resonant metallic ring tail on opposite side for stereo width
    ring2 = modal_ring(
        0.55,
        [(520.0, 0.6, 0.25), (1055.0, 0.7, 0.18), (1920.0, 0.4, 0.13)],
        attack_s=0.005,
    )
    c.place(ring2, 0.035, pan=-0.22, gain=0.35)

    c.add_reverb(0.42, mix=0.22, damp_hz=4500.0)
    return c.master(target_rms_db=-12.5, ceiling_db=-0.9, drive=1.3)


def synth_vanguard_skill() -> np.ndarray:
    """Fortress Aegis: shield plant, noble brass battle-horn fifth, golden barrier dome lock-in."""
    c = SfxCanvas(1.85, seed=103)
    # 1. Heavy shield-plant slam at start
    plant = pitch_sweep_tone(0.55, 165.0, 34.0, tau_s=0.045, decay_s=0.20, attack_s=0.002, sat=2.0)
    c.place(plant, 0.002, pan=0.0, gain=1.25)

    # 2. Steel-shield ground-ring
    shield_clang = modal_ring(
        0.85,
        [(293.66, 0.8, 0.34), (587.33, 0.9, 0.28), (1175.0, 0.7, 0.20), (2217.0, 0.45, 0.14)],
        attack_s=0.002,
        fm_depth=0.9,
        fm_freq=220.0,
    )
    c.place(shield_clang, 0.004, pan=-0.15, gain=0.68)

    # 3. Resounding heroic war-horn / brass fifth (D2, A2, D3, A3) — taunt roar feel
    horn = brass_chord(
        [midi_hz(38), midi_hz(45), midi_hz(50), midi_hz(57)],
        duration=1.45,
        attack_s=0.08,
        decay_s=0.58,
        brightness=1.15,
    )
    c.place(horn, 0.05, pan=0.0, gain=0.95)

    # 4. Expanding golden fortress ward dome (rising harmonic bell chord D4, A4, D5, F#5, A5)
    ward_notes = [midi_hz(62), midi_hz(69), midi_hz(74), midi_hz(78), midi_hz(81)]
    for i, hz in enumerate(ward_notes):
        bell = fm_bell(hz, duration=1.3, ratio=2.0, mod_index=2.2, mod_decay=0.28, amp_decay=0.58, attack_s=0.010)
        c.place(bell, 0.16 + i * 0.045, pan=(i - 2) * 0.28, gain=0.56)

    # 5. Expanding energy barrier whoosh
    dome_sweep = swept_bandpass_noise(0.75, 420.0, 4200.0, q=2.2, rng=c.rng, curve_pow=0.9)
    dome_sweep *= env_asr(len(dome_sweep), 0.12, 0.18, 0.45)
    c.place(dome_sweep, 0.10, pan=0.18, gain=0.58)

    c.add_reverb(0.75, mix=0.30, damp_hz=5200.0)
    return c.master(target_rms_db=-10.8, ceiling_db=-0.6, drive=1.2)


# =============================================================================
# 2. STRIKER (Daggers) — Razor Speed, Twin Slices, Omni-Directional Blade Cyclone
# =============================================================================


def _dagger_slice(rng: np.random.Generator, pitch_mult: float = 1.0, dur: float = 0.22) -> np.ndarray:
    """Single ultra-tight razor dagger slash."""
    w = swept_bandpass_noise(dur, 5800.0 * pitch_mult, 1350.0 * pitch_mult, q=3.2, rng=rng, curve_pow=0.75)
    w *= env_ad(len(w), 0.004, 0.042)
    glint = modal_ring(
        dur,
        [
            (3400.0 * pitch_mult, 0.75, 0.045),
            (5350.0 * pitch_mult, 1.0, 0.055),
            (7800.0 * pitch_mult, 0.55, 0.035),
        ],
        attack_s=0.001,
        pitch_bend_ratio=1.18,
        bend_tau=0.015,
    )
    snap = pitch_sweep_tone(0.07, 420.0 * pitch_mult, 120.0, tau_s=0.012, decay_s=0.022, attack_s=0.001, sat=1.3)
    out = np.zeros(int(round(dur * SR)), dtype=np.float64)
    out[: len(w)] += w * 0.85
    out[: len(glint)] += glint * 0.48
    out[: len(snap)] += snap * 0.45
    return out


def synth_striker_basic() -> np.ndarray:
    """Twin Slash: lightning-fast left-right twin-dagger flick."""
    c = SfxCanvas(0.36, seed=201)
    c.place(_dagger_slice(c.rng, pitch_mult=0.96, dur=0.22), 0.0, pan=-0.30, gain=0.95)
    c.place(_dagger_slice(c.rng, pitch_mult=1.14, dur=0.24), 0.072, pan=0.32, gain=1.0)
    c.add_reverb(0.18, mix=0.12, damp_hz=7200.0)
    return c.master(target_rms_db=-14.5, ceiling_db=-1.2, drive=1.15)


def synth_striker_special() -> np.ndarray:
    """Flurry Cross: rapid critical X-cross combo topped by a piercing steel shing."""
    c = SfxCanvas(0.68, seed=202)
    # 3 rapid accelerating cross-cuts
    c.place(_dagger_slice(c.rng, pitch_mult=0.92, dur=0.22), 0.0, pan=-0.42, gain=0.90)
    c.place(_dagger_slice(c.rng, pitch_mult=1.08, dur=0.22), 0.090, pan=0.44, gain=0.95)
    c.place(_dagger_slice(c.rng, pitch_mult=1.24, dur=0.26), 0.175, pan=-0.06, gain=1.08)

    # Critical hit whip-snap punch at the X-intersection
    crit_punch = pitch_sweep_tone(0.18, 280.0, 58.0, tau_s=0.018, decay_s=0.055, attack_s=0.001, sat=1.9)
    c.place(crit_punch, 0.175, pan=0.0, gain=0.82)

    # High-Q critical blade "shing" resonance
    shing = modal_ring(
        0.46,
        [(2860.0, 0.7, 0.22), (4640.0, 1.0, 0.25), (6920.0, 0.65, 0.17), (9200.0, 0.35, 0.10)],
        attack_s=0.003,
        pitch_bend_ratio=1.04,
        bend_tau=0.03,
    )
    c.place(shing, 0.19, pan=0.12, gain=0.58)

    c.add_reverb(0.32, mix=0.18, damp_hz=7800.0)
    return c.master(target_rms_db=-12.8, ceiling_db=-0.9, drive=1.2)


def synth_striker_skill() -> np.ndarray:
    """Blade Tempest: shadow dash tear, swirling 8-slash stereo vortex, lethal anime finisher cut."""
    c = SfxCanvas(1.60, seed=203)
    # 1. Instant dash-vanish air tear
    dash = swept_bandpass_noise(0.18, 1200.0, 6800.0, q=2.5, rng=c.rng, curve_pow=0.7)
    dash *= env_ad(len(dash), 0.005, 0.05)
    c.place(dash, 0.0, pan=0.0, gain=0.95)
    c.place(pitch_sweep_tone(0.15, 220.0, 65.0, 0.02, 0.05, sat=1.6), 0.0, pan=0.0, gain=0.70)

    # 2. Swirling wind cyclone bed
    vortex = swept_bandpass_noise(0.95, 750.0, 3200.0, q=1.8, rng=c.rng, curve_pow=1.2)
    vortex *= env_asr(len(vortex), 0.08, 0.45, 0.42)
    # Stereo spin modulation
    t_v = np.arange(len(vortex), dtype=np.float64) / SR
    spin_l = 0.5 + 0.5 * np.cos(2.0 * math.pi * 4.5 * t_v)
    spin_r = 0.5 - 0.5 * np.cos(2.0 * math.pi * 4.5 * t_v)
    c.place(np.vstack([vortex * spin_l, vortex * spin_r]), 0.06, gain=0.55)

    # 3. Accelerating flurry of 8 spatialized razor slashes
    slash_times = [0.10, 0.21, 0.31, 0.40, 0.49, 0.57, 0.65, 0.72]
    pans = [-0.75, 0.75, -0.55, 0.60, -0.82, 0.80, -0.35, 0.35]
    for i, (st, pn) in enumerate(zip(slash_times, pans)):
        pm = 0.90 + 0.055 * i
        c.place(_dagger_slice(c.rng, pitch_mult=pm, dur=0.19), st, pan=pn, gain=0.82 + 0.03 * i)

    # 4. Climactic finisher dimensional cross-slice after brief breath (0.86s)
    fin_whoosh = swept_bandpass_noise(0.35, 7600.0, 700.0, q=2.2, rng=c.rng, curve_pow=0.65)
    fin_whoosh *= env_ad(len(fin_whoosh), 0.002, 0.085)
    c.place(fin_whoosh, 0.86, pan=0.0, gain=1.25)

    fin_sub = pitch_sweep_tone(0.40, 210.0, 38.0, tau_s=0.03, decay_s=0.13, attack_s=0.001, sat=2.0)
    c.place(fin_sub, 0.86, pan=0.0, gain=1.15)

    fin_ring = modal_ring(
        0.70,
        [(2450.0, 0.8, 0.35), (3920.0, 1.0, 0.38), (5880.0, 0.75, 0.28), (8320.0, 0.45, 0.18)],
        attack_s=0.002,
        pitch_bend_ratio=1.05,
        bend_tau=0.025,
    )
    c.place(fin_ring, 0.87, pan=0.0, gain=0.72)

    c.add_reverb(0.55, mix=0.25, damp_hz=8200.0)
    return c.master(target_rms_db=-11.0, ceiling_db=-0.6, drive=1.2)


# =============================================================================
# 3. MARKSMAN (Bow) — Taut Bowstring, Piercing Shafts, Rain of Arrows Barrage
# =============================================================================


def _bow_shot(rng: np.random.Generator, pitch_mult: float = 1.0, dur: float = 0.38) -> np.ndarray:
    """Authentic taut bowstring release + wood-limb knock + arrow fletching whistle."""
    n = int(round(dur * SR))
    out = np.zeros(n, dtype=np.float64)

    # 1. Taut Karplus-Strong bowstring twang with pitch drop
    twang = karplus_pluck(175.0 * pitch_mult, min(dur, 0.24), rng, damp=0.978, brightness=0.45, bend_semitones=3.5)
    twang *= env_ad(len(twang), 0.001, 0.055)
    out[: len(twang)] += twang * 0.85

    # 2. Wooden bow-riser snap/knock
    wood = pitch_sweep_tone(0.08, 310.0 * pitch_mult, 115.0 * pitch_mult, tau_s=0.01, decay_s=0.02, sat=1.3)
    out[: len(wood)] += wood * 0.65

    # 3. Crisp arrow fletching zip through air
    zip_air = swept_bandpass_noise(min(dur, 0.26), 4400.0 * pitch_mult, 1550.0 * pitch_mult, q=3.8, rng=rng, curve_pow=0.8)
    zip_air *= env_ad(len(zip_air), 0.005, 0.055)
    out[: len(zip_air)] += zip_air * 0.78

    return out


def synth_marksman_basic() -> np.ndarray:
    """Precision Shot: crisp taut bowstring snap and clean arrow zip."""
    c = SfxCanvas(0.42, seed=301)
    c.place(_bow_shot(c.rng, pitch_mult=1.0, dur=0.38), 0.0, pan=0.0, gain=1.0)
    c.add_reverb(0.20, mix=0.12, damp_hz=6200.0)
    return c.master(target_rms_db=-14.8, ceiling_db=-1.2, drive=1.15)


def synth_marksman_special() -> np.ndarray:
    """Piercing Volley: triple-nock volley with supersonic piercing wind-lance whistle."""
    c = SfxCanvas(0.86, seed=302)
    # 3 tightly staggered arrows fanned in stereo
    c.place(_bow_shot(c.rng, pitch_mult=0.95, dur=0.40), 0.0, pan=-0.45, gain=0.85)
    c.place(_bow_shot(c.rng, pitch_mult=1.08, dur=0.45), 0.048, pan=0.0, gain=1.05)
    c.place(_bow_shot(c.rng, pitch_mult=1.02, dur=0.40), 0.096, pan=0.45, gain=0.85)

    # Supersonic center piercing-line Doppler whistle
    pierce = swept_bandpass_noise(0.52, 2200.0, 5200.0, q=5.2, rng=c.rng, curve_pow=0.6)
    pierce2 = swept_bandpass_noise(0.45, 5200.0, 1100.0, q=4.0, rng=c.rng, curve_pow=0.9)
    pierce *= env_ad(len(pierce), 0.015, 0.10)
    pierce2 *= env_ad(len(pierce2), 0.01, 0.14)
    c.place(pierce, 0.04, pan=0.0, gain=0.65)
    c.place(pierce2, 0.16, pan=0.0, gain=0.72)

    # Armor-shred metallic zing on pass-through
    zing = modal_ring(
        0.42,
        [(2650.0, 0.8, 0.14), (4210.0, 1.0, 0.16), (6340.0, 0.55, 0.10)],
        attack_s=0.003,
        pitch_bend_ratio=1.15,
        bend_tau=0.03,
    )
    c.place(zing, 0.12, pan=0.08, gain=0.45)

    c.add_reverb(0.35, mix=0.18, damp_hz=6800.0)
    return c.master(target_rms_db=-12.6, ceiling_db=-0.9, drive=1.2)


def synth_marksman_skill() -> np.ndarray:
    """Rain of Arrows: flare arrow climb (0.35s) -> sigil chime -> 4 waves of whistling sky barrage."""
    c = SfxCanvas(1.92, seed=303)
    # 1. Heavy skyward flare shot (0.00 - 0.34s)
    c.place(_bow_shot(c.rng, pitch_mult=0.84, dur=0.38), 0.0, pan=0.0, gain=1.0)
    climb = swept_bandpass_noise(0.35, 950.0, 3800.0, q=4.5, rng=c.rng, curve_pow=1.1)
    climb *= env_asr(len(climb), 0.02, 0.22, 0.11)
    c.place(climb, 0.02, pan=0.0, gain=0.70)

    # 2. Sky sigil bloom chime at apex (0.33s)
    sigil = fm_bell(midi_hz(86), duration=0.48, ratio=2.0, mod_index=1.8, mod_decay=0.12, amp_decay=0.18, attack_s=0.005)
    c.place(sigil, 0.32, pan=0.0, gain=0.48)

    # 3. 4 cascading waves of descending arrows (aligned with Ticks=4, TickSeconds=0.15)
    wave_starts = [0.38, 0.54, 0.70, 0.86]
    for w_idx, ws in enumerate(wave_starts):
        # Overhead whistling arrow sheet falling down
        fall = swept_bandpass_noise(0.36, 3600.0 + w_idx * 180.0, 780.0, q=3.2, rng=c.rng, curve_pow=0.85)
        fall *= env_ad(len(fall), 0.025, 0.11)
        c.place(fall, ws, pan=(-0.35 if w_idx % 2 == 0 else 0.35), gain=0.68)

        # 5 arrow ground/armor impacts per wave scattered in stereo
        for a in range(5):
            imp_t = ws + 0.08 + a * 0.036 + float(c.rng.uniform(-0.01, 0.01))
            pan = float(c.rng.uniform(-0.85, 0.85))
            thud = pitch_sweep_tone(0.11, 220.0 + a * 20.0, 58.0, tau_s=0.015, decay_s=0.032, sat=1.5)
            clack = bandpass(c.rng.standard_normal(int(0.05 * SR)), 1400.0, 5400.0, order=2)
            clack *= env_ad(len(clack), 0.001, 0.012)
            c.place(thud, imp_t, pan=pan, gain=0.58)
            c.place(clack, imp_t, pan=pan, gain=0.46)

    # 4. Final armor-shred shockwave punch at tail of 4th wave
    shred = pitch_sweep_tone(0.38, 150.0, 40.0, tau_s=0.035, decay_s=0.14, sat=1.8)
    c.place(shred, 1.02, pan=0.0, gain=0.72)

    c.add_reverb(0.55, mix=0.24, damp_hz=6400.0)
    return c.master(target_rms_db=-11.2, ceiling_db=-0.6, drive=1.2)


# =============================================================================
# 4. BERSERKER (Greataxe) — Colossal Iron Weight, Seismic Slam, Crystal Spires
# =============================================================================


def rms_norm(sig: np.ndarray) -> np.ndarray:
    return sig / (float(np.sqrt(np.mean(sig * sig))) + 1e-12)


def synth_berserker_basic() -> np.ndarray:
    """Greataxe Cleave: fierce turbulent axe swing into a dry, brutal steel-and-armor chop."""
    c = SfxCanvas(0.52, seed=411)
    # 1. Wide turbulent greataxe wind shear (low Q so it sounds like raw air, never hollow/bubbly)
    swing_body = swept_bandpass_noise(0.24, 1550.0, 290.0, q=0.85, rng=c.rng, curve_pow=0.85)
    swing_body *= env_ad(len(swing_body), 0.014, 0.062)
    c.place(swing_body, 0.0, pan=-0.16, gain=0.85)

    # High blade-edge air slice
    swing_edge = swept_bandpass_noise(0.20, 4400.0, 1250.0, q=1.5, rng=c.rng, curve_pow=0.8)
    swing_edge *= env_ad(len(swing_edge), 0.010, 0.048)
    c.place(swing_edge, 0.008, pan=0.14, gain=0.45)

    # 2. Dry, brutal cleaver impact crack (broadband crunch — zero tonal sine drop)
    crack = rms_norm(bandpass(c.rng.standard_normal(int(0.14 * SR)), 380.0, 6800.0, order=2))
    crack = np.tanh(crack * 1.4) * env_ad(len(crack), 0.001, 0.024)
    c.place(crack, 0.040, pan=0.06, gain=0.95)

    # Sharp steel-cleave bite bursts
    bite = crackle_burst(0.14, impulses=14, rng=c.rng, lo_hz=1800.0, hi_hz=8500.0, decay_power=2.2)
    c.place(bite, 0.040, pan=-0.08, gain=0.55)

    # 3. Heavy dry chest-weight low-end impact (broadband low-passed impact noise, no "bwoop" glide)
    low_thud = rms_norm(bandpass(c.rng.standard_normal(int(0.24 * SR)), 38.0, 180.0, order=3))
    low_thud = np.tanh(low_thud * 1.3) * env_ad(len(low_thud), 0.0015, 0.072)
    c.place(low_thud, 0.040, pan=0.0, gain=0.95)

    # 4. Crisp forged-steel blade edge ring (clean metallic modes, zero low FM wobble)
    steel = modal_ring(
        0.26,
        [(1180.0, 0.65, 0.065), (2140.0, 1.0, 0.075), (3490.0, 0.70, 0.055), (5260.0, 0.40, 0.038)],
        attack_s=0.001,
    )
    c.place(steel, 0.042, pan=0.12, gain=0.42)

    c.add_reverb(0.26, mix=0.15, damp_hz=4400.0)
    return c.master(target_rms_db=-14.2, ceiling_db=-1.0, drive=1.2)


def synth_berserker_special() -> np.ndarray:
    """Seismic Slam: brutal overhead plunge into dry stone-shattering quake and rubble."""
    c = SfxCanvas(1.05, seed=412)
    # 1. Heavy downward axe plunge whoosh
    drop = swept_bandpass_noise(0.12, 1450.0, 260.0, q=0.85, rng=c.rng)
    drop *= env_ad(len(drop), 0.008, 0.032)
    c.place(drop, 0.0, pan=0.0, gain=0.72)

    # 2. Dry stone-smashing broadband slam (no tonal sine drop)
    slam_crack = rms_norm(bandpass(c.rng.standard_normal(int(0.26 * SR)), 280.0, 6500.0, order=2))
    slam_crack = np.tanh(slam_crack * 1.5) * env_ad(len(slam_crack), 0.001, 0.045)
    c.place(slam_crack, 0.030, pan=0.0, gain=0.95)

    # Broadband seismic shockwave boom (32-170 Hz impact noise — pure earth weight, zero sine blob)
    quake_boom = rms_norm(bandpass(c.rng.standard_normal(int(0.75 * SR)), 32.0, 170.0, order=3))
    quake_boom = np.tanh(quake_boom * 1.4) * env_ad(len(quake_boom), 0.002, 0.20)
    c.place(quake_boom, 0.030, pan=0.0, gain=1.10)

    # 3. Bedrock shock blast sweeping down
    blast = swept_bandpass_noise(0.48, 2600.0, 180.0, q=0.85, rng=c.rng, curve_pow=0.65)
    blast *= env_ad(len(blast), 0.002, 0.13)
    c.place(blast, 0.032, pan=0.0, gain=0.75)

    # 4. Granite fracture crackles + tumbling rock debris in stereo
    rocks_l = crackle_burst(0.82, impulses=48, rng=c.rng, lo_hz=650.0, hi_hz=6400.0, decay_power=1.45)
    rocks_r = crackle_burst(0.84, impulses=48, rng=c.rng, lo_hz=600.0, hi_hz=6100.0, decay_power=1.35)
    c.place(rocks_l, 0.045, pan=-0.65, gain=0.85)
    c.place(rocks_r, 0.058, pan=0.65, gain=0.85)

    # 5. Deep seismic after-rumble
    rumble = rms_norm(bandpass(c.rng.standard_normal(int(0.85 * SR)), 28.0, 125.0, order=3))
    rumble *= env_ad(len(rumble), 0.015, 0.30)
    c.place(rumble, 0.04, pan=0.0, gain=0.52)

    c.add_reverb(0.48, mix=0.22, damp_hz=3800.0)
    return c.master(target_rms_db=-12.2, ceiling_db=-0.8, drive=1.25)


def synth_berserker_skill() -> np.ndarray:
    """Crystalline Cataclysm: seismic slam erupting into jagged resonant quartz crystal spires."""
    c = SfxCanvas(1.92, seed=413)
    # 1. Colossal dry tectonic slam (broadband quake + brittle stone fracture, no sine-drop blob)
    slam_crack = rms_norm(bandpass(c.rng.standard_normal(int(0.32 * SR)), 320.0, 7000.0, order=2))
    slam_crack = np.tanh(slam_crack * 1.5) * env_ad(len(slam_crack), 0.001, 0.055)
    c.place(slam_crack, 0.010, pan=0.0, gain=0.98)

    quake_boom = rms_norm(bandpass(c.rng.standard_normal(int(1.25 * SR)), 28.0, 165.0, order=3))
    quake_boom = np.tanh(quake_boom * 1.4) * env_ad(len(quake_boom), 0.002, 0.34)
    c.place(quake_boom, 0.010, pan=0.0, gain=1.08)

    # 2. Earth shear burst
    shear = swept_bandpass_noise(0.52, 2400.0, 190.0, q=0.85, rng=c.rng, curve_pow=0.7)
    shear *= env_ad(len(shear), 0.002, 0.15)
    c.place(shear, 0.014, pan=0.0, gain=0.72)

    # 3. Three expanding waves of erupting razor crystal spires (0.11s -> 1.25s)
    spire_events = [
        (0.10, -0.55, 1.00),
        (0.16, 0.50, 1.08),
        (0.24, -0.15, 0.94),
        (0.33, 0.72, 1.18),
        (0.42, -0.78, 1.25),
        (0.52, 0.25, 1.35),
        (0.64, -0.40, 1.48),
        (0.78, 0.60, 1.60),
    ]
    for st, pn, pm in spire_events:
        # Sharp glassy mineral fracture crack
        crack = rms_norm(bandpass(c.rng.standard_normal(int(0.08 * SR)), 2200.0, 9600.0, order=2))
        crack *= env_ad(len(crack), 0.001, 0.016)
        c.place(crack, st, pan=pn, gain=0.52)

        # Ringing jagged quartz spire harmonic resonance (clean, crisp crystal)
        crystal = modal_ring(
            0.78,
            [
                (1520.0 * pm, 0.85, 0.28),
                (2390.0 * pm, 1.0, 0.34),
                (3740.0 * pm, 0.72, 0.24),
                (5480.0 * pm, 0.45, 0.16),
            ],
            attack_s=0.0015,
        )
        c.place(crystal, st + 0.004, pan=pn, gain=0.64)

    # 4. Sparkling crystal shard debris scatter
    shards_l = crackle_burst(1.25, impulses=68, rng=c.rng, lo_hz=2600.0, hi_hz=11000.0, decay_power=1.3)
    shards_r = crackle_burst(1.25, impulses=68, rng=c.rng, lo_hz=2800.0, hi_hz=11000.0, decay_power=1.25)
    c.place(shards_l, 0.13, pan=-0.70, gain=0.62)
    c.place(shards_r, 0.15, pan=0.70, gain=0.62)

    c.add_reverb(0.72, mix=0.28, damp_hz=7600.0)
    return c.master(target_rms_db=-10.8, ceiling_db=-0.6, drive=1.2)


# =============================================================================
# 5. HEALER (Tome) — Luminous Sacred Chimes, Restorative Pulse, Divine Sanctuary
# =============================================================================


def synth_healer_basic() -> np.ndarray:
    """Holy Bolt: airy tome release, pure bell-harp pluck, sunlit sparkle motes."""
    c = SfxCanvas(0.50, seed=501)
    # 1. Soft radiant shimmer breath
    shimmer = swept_bandpass_noise(0.24, 1800.0, 5200.0, q=2.5, rng=c.rng, curve_pow=0.9)
    shimmer *= env_ad(len(shimmer), 0.012, 0.065)
    c.place(shimmer, 0.0, pan=-0.10, gain=0.48)

    # 2. Pure luminous bell-harp dyad (G5 + D6 + G6)
    b1 = fm_bell(midi_hz(79), duration=0.44, ratio=2.0, mod_index=1.35, mod_decay=0.10, amp_decay=0.16, attack_s=0.004)
    b2 = fm_bell(midi_hz(86), duration=0.42, ratio=2.0, mod_index=1.10, mod_decay=0.09, amp_decay=0.14, attack_s=0.004)
    b3 = fm_bell(midi_hz(91), duration=0.38, ratio=3.0, mod_index=0.80, mod_decay=0.07, amp_decay=0.11, attack_s=0.005)
    c.place(b1, 0.006, pan=-0.14, gain=0.82)
    c.place(b2, 0.022, pan=0.18, gain=0.64)
    c.place(b3, 0.042, pan=0.0, gain=0.36)

    # 3. Gentle warm fundamental body so it feels tangible in combat
    body = pitch_sweep_tone(0.18, 420.0, 294.0, tau_s=0.03, decay_s=0.06, attack_s=0.005, sat=1.0)
    c.place(body, 0.0, pan=0.0, gain=0.35)

    c.add_reverb(0.32, mix=0.22, damp_hz=7500.0)
    return c.master(target_rms_db=-15.0, ceiling_db=-1.2, drive=1.08)


def synth_healer_special() -> np.ndarray:
    """Radiant Pulse: luminous golden wave + uplifting stereo harp/celesta arpeggio."""
    c = SfxCanvas(0.98, seed=502)
    # 1. Warm golden pulse bloom
    bloom = choir_pad([midi_hz(60), midi_hz(67), midi_hz(72)], duration=0.72, attack_s=0.045, release_s=0.42)
    c.place(bloom, 0.0, pan=0.0, gain=0.62)

    # 2. Radiant upward energy pulse sweep
    pulse = swept_bandpass_noise(0.38, 1200.0, 5600.0, q=2.6, rng=c.rng, curve_pow=0.85)
    pulse *= env_ad(len(pulse), 0.02, 0.12)
    c.place(pulse, 0.01, pan=0.0, gain=0.42)

    # 3. Sparkling ascending celesta/harp healing arpeggio (C5, E5, G5, B5, D6, G6)
    arp_notes = [72, 76, 79, 83, 86, 91]
    arp_pans = [-0.55, -0.25, 0.10, 0.40, -0.30, 0.55]
    for i, (note, pn) in enumerate(zip(arp_notes, arp_pans)):
        st = 0.015 + i * 0.044
        chime = fm_bell(
            midi_hz(note),
            duration=0.68,
            ratio=2.0,
            mod_index=1.45,
            mod_decay=0.14,
            amp_decay=0.26,
            attack_s=0.004,
        )
        pluck = karplus_pluck(midi_hz(note), 0.32, c.rng, damp=0.991, brightness=0.68)
        pluck *= env_ad(len(pluck), 0.002, 0.14)
        c.place(chime, st, pan=pn, gain=0.54)
        c.place(pluck, st, pan=-pn * 0.5, gain=0.30)

    c.add_reverb(0.55, mix=0.30, damp_hz=8200.0)
    return c.master(target_rms_db=-13.0, ceiling_db=-0.9, drive=1.08)


def synth_healer_skill() -> np.ndarray:
    """Sanctuary Miracle: radiant breath, cathedral choir chord, golden bell toll, halo chimes."""
    c = SfxCanvas(2.15, seed=503)
    # 1. Luminous shimmering intake sweep (0.00 - 0.22s)
    intake = swept_bandpass_noise(0.32, 900.0, 6200.0, q=2.2, rng=c.rng, curve_pow=1.2)
    intake *= env_asr(len(intake), 0.14, 0.04, 0.14)
    c.place(intake, 0.0, pan=0.0, gain=0.52)

    # 2. Majestic celestial sanctuary choir chord (C4, G4, C5, E5, G5, B5, D6)
    choir = choir_pad(
        [midi_hz(60), midi_hz(67), midi_hz(72), midi_hz(76), midi_hz(79), midi_hz(83), midi_hz(86)],
        duration=1.85,
        attack_s=0.16,
        release_s=0.95,
    )
    c.place(choir, 0.08, pan=0.0, gain=0.95)

    # 3. Golden sanctuary cathedral bell toll at bloom (0.14s)
    sanctuary_bell = modal_ring(
        1.65,
        [
            (midi_hz(60), 0.9, 0.85),
            (midi_hz(72), 1.0, 0.72),
            (midi_hz(79), 0.75, 0.55),
            (midi_hz(84), 0.55, 0.42),
            (midi_hz(88), 0.35, 0.30),
        ],
        attack_s=0.006,
    )
    c.place(sanctuary_bell, 0.14, pan=0.0, gain=0.68)

    # 4. Warm sub-swell grounding the miracle
    sub = pitch_sweep_tone(0.85, 130.8, 65.4, tau_s=0.12, decay_s=0.45, attack_s=0.05, sat=1.1)
    c.place(sub, 0.12, pan=0.0, gain=0.55)

    # 5. Cascading angelic halo wind-chimes across stereo (0.24 - 1.55s)
    sparkle_notes = [79, 83, 86, 88, 91, 95, 98, 91, 96, 100]
    for i, note in enumerate(sparkle_notes):
        st = 0.22 + i * 0.095 + float(c.rng.uniform(-0.015, 0.015))
        pn = math.sin(i * 1.35) * 0.78
        ch = fm_bell(
            midi_hz(note),
            duration=0.75,
            ratio=2.0,
            mod_index=1.2,
            mod_decay=0.16,
            amp_decay=0.30,
            attack_s=0.005,
        )
        c.place(ch, st, pan=pn, gain=0.36 * (1.0 - 0.04 * i))

    c.add_reverb(0.95, mix=0.38, damp_hz=8800.0)
    return c.master(target_rms_db=-11.2, ceiling_db=-0.6, drive=1.08)


# =============================================================================
# 6. SCHOLAR (Staff) — Arcane Spark, High-Voltage Chain Lightning, Supernova
# =============================================================================


def synth_scholar_basic() -> np.ndarray:
    """Arcane Spark: snappy mana-bolt zap with crystalline overtone ping and fizz."""
    c = SfxCanvas(0.46, seed=601)
    # 1. Snappy arcane plasma sweep
    zap = pitch_sweep_tone(0.24, 1950.0, 340.0, tau_s=0.026, decay_s=0.075, attack_s=0.0015, sat=1.55)
    c.place(zap, 0.0, pan=0.0, gain=0.92)

    # 2. Crystalline arcane overtone ping
    ping = fm_bell(2450.0, duration=0.32, ratio=1.618, mod_index=2.2, mod_decay=0.06, amp_decay=0.11, attack_s=0.0015)
    c.place(ping, 0.004, pan=0.18, gain=0.52)

    # 3. Tight electric-mana fizz tail
    fizz = crackle_burst(0.26, impulses=22, rng=c.rng, lo_hz=2200.0, hi_hz=9200.0, decay_power=1.6)
    c.place(fizz, 0.012, pan=-0.16, gain=0.45)

    c.add_reverb(0.24, mix=0.16, damp_hz=7200.0)
    return c.master(target_rms_db=-14.5, ceiling_db=-1.2, drive=1.2)


def _lightning_arc(rng: np.random.Generator, dur: float = 0.36, pitch_mult: float = 1.0) -> np.ndarray:
    """Single high-voltage forked lightning discharge snap + electric buzz + crackle."""
    n = int(round(dur * SR))
    t = np.arange(n, dtype=np.float64) / SR
    out = np.zeros(n, dtype=np.float64)

    # 1. Sharp plasma whip-crack transient
    snap = pitch_sweep_tone(min(dur, 0.14), 3200.0 * pitch_mult, 190.0, tau_s=0.012, decay_s=0.032, sat=2.3)
    out[: len(snap)] += snap * 0.90

    # 2. High-voltage 120 Hz + harmonics plasma buzz modulated by noise
    buzz_raw = (
        0.7 * np.sin(2.0 * math.pi * 120.0 * pitch_mult * t)
        + 0.5 * np.sin(2.0 * math.pi * 240.0 * pitch_mult * t)
        + 0.35 * np.sin(2.0 * math.pi * 480.0 * pitch_mult * t)
    )
    am = 0.5 + 0.5 * lowpass(rng.standard_normal(n), 45.0, order=2)
    buzz = np.tanh(buzz_raw * am * 2.8) * env_ad(n, 0.002, 0.085)
    out += bandpass(buzz, 220.0, 5200.0, order=2) * 0.58

    # 3. High-frequency electric static crackle
    crk = crackle_burst(dur, impulses=52, rng=rng, lo_hz=2200.0, hi_hz=12000.0, decay_power=1.45)
    out[: len(crk)] += crk * 1.25

    # 4. Electric arc sizzle noise burst
    sizzle = swept_bandpass_noise(min(dur, 0.22), 7200.0 * pitch_mult, 2400.0 * pitch_mult, q=2.0, rng=rng)
    sizzle *= env_ad(len(sizzle), 0.001, 0.048)
    out[: len(sizzle)] += sizzle * 0.72

    return out


def synth_scholar_special() -> np.ndarray:
    """Chain Lightning: fierce primary arc hopping to 2 adjacent targets across stereo."""
    c = SfxCanvas(1.00, seed=602)
    # Primary strike + 2 rapid stereo chain jumps (matching SecondaryParam = 2 adjacent mobs)
    c.place(_lightning_arc(c.rng, dur=0.46, pitch_mult=0.95), 0.0, pan=0.0, gain=1.12)
    c.place(_lightning_arc(c.rng, dur=0.38, pitch_mult=1.14), 0.165, pan=-0.68, gain=0.96)
    c.place(_lightning_arc(c.rng, dur=0.40, pitch_mult=1.30), 0.325, pan=0.68, gain=0.92)

    # Tight electric thunder punch on initial discharge (kept crisp so crackle shines)
    thunder = pitch_sweep_tone(0.24, 165.0, 48.0, tau_s=0.022, decay_s=0.068, attack_s=0.001, sat=1.9)
    c.place(thunder, 0.002, pan=0.0, gain=0.58)

    # Lingering ozone sizzle tail
    ozone = crackle_burst(0.55, impulses=56, rng=c.rng, lo_hz=3200.0, hi_hz=12500.0, decay_power=1.2)
    c.place(ozone, 0.34, pan=0.0, gain=0.58)

    c.add_reverb(0.45, mix=0.22, damp_hz=7800.0)
    return c.master(target_rms_db=-12.2, ceiling_db=-0.8, drive=1.3)


def synth_scholar_skill() -> np.ndarray:
    """Supernova Cataclysm: rift tear + meteor descent (0.30s) -> colossal fireblast + embers."""
    c = SfxCanvas(2.30, seed=603)
    # 1. Dimensional portal shimmer & screaming meteor fall (0.00 - 0.30s, matches TravelSeconds=0.30)
    rift = modal_ring(
        0.38,
        [(440.0, 0.6, 0.18), (660.0, 0.7, 0.16), (1180.0, 0.8, 0.14), (2120.0, 0.5, 0.10)],
        attack_s=0.015,
        pitch_bend_ratio=1.35,
        bend_tau=0.18,
    )
    c.place(rift, 0.0, pan=0.0, gain=0.52)

    fall = swept_bandpass_noise(0.34, 2800.0, 180.0, q=1.8, rng=c.rng, curve_pow=1.15)
    fall *= env_asr(len(fall), 0.04, 0.20, 0.10)
    c.place(fall, 0.0, pan=0.0, gain=0.95)

    # 2. Supernova cataclysmic detonation at 0.30s
    boom = pitch_sweep_tone(1.25, 135.0, 20.0, tau_s=0.075, decay_s=0.46, attack_s=0.0015, sat=2.6)
    c.place(boom, 0.295, pan=0.0, gain=1.55)

    # White-hot plasma explosion roar
    fireball = swept_bandpass_noise(1.15, 3600.0, 145.0, q=0.9, rng=c.rng, curve_pow=0.55)
    fireball *= env_ad(len(fireball), 0.003, 0.32)
    c.place(fireball, 0.298, pan=0.0, gain=1.15)

    # Arcane shockwave ring over the explosion
    nova_ring = modal_ring(
        1.10,
        [(220.0, 0.8, 0.45), (554.37, 0.75, 0.36), (880.0, 0.65, 0.28), (1760.0, 0.4, 0.20)],
        attack_s=0.004,
        pitch_bend_ratio=1.12,
        bend_tau=0.05,
        fm_depth=1.8,
        fm_freq=95.0,
    )
    c.place(nova_ring, 0.302, pan=0.0, gain=0.58)

    # 3. Lingering inferno flames & crackling embers across stereo (0.48 - 2.20s)
    flames_l = bandpass(c.rng.standard_normal(int(1.65 * SR)), 160.0, 1400.0, order=2)
    flames_r = bandpass(c.rng.standard_normal(int(1.65 * SR)), 160.0, 1400.0, order=2)
    t_f = np.arange(len(flames_l), dtype=np.float64) / SR
    flutter_l = 0.6 + 0.4 * np.sin(2.0 * math.pi * 6.5 * t_f)
    flutter_r = 0.6 + 0.4 * np.cos(2.0 * math.pi * 7.2 * t_f)
    f_env = env_ad(len(flames_l), 0.06, 0.62)
    c.place(flames_l * flutter_l * f_env, 0.44, pan=-0.55, gain=0.55)
    c.place(flames_r * flutter_r * f_env, 0.46, pan=0.55, gain=0.55)

    embers_l = crackle_burst(1.60, impulses=75, rng=c.rng, lo_hz=1800.0, hi_hz=9200.0, decay_power=1.2)
    embers_r = crackle_burst(1.60, impulses=75, rng=c.rng, lo_hz=1800.0, hi_hz=9200.0, decay_power=1.15)
    c.place(embers_l, 0.42, pan=-0.72, gain=0.50)
    c.place(embers_r, 0.45, pan=0.72, gain=0.50)

    c.add_reverb(0.90, mix=0.30, damp_hz=5600.0)
    return c.master(target_rms_db=-10.2, ceiling_db=-0.5, drive=1.35)


# =============================================================================
# Registry & WAV Export
# =============================================================================


@dataclass(frozen=True)
class CueSpec:
    archetype: str
    tier: str
    catalog_key: str
    attack_name: str
    filename: str
    synth: Callable[[], np.ndarray]


CUES: list[CueSpec] = [
    # Vanguard
    CueSpec("Vanguard", "Basic", "VanguardBasic", "Shield Strike", "vanguard_basic.wav", synth_vanguard_basic),
    CueSpec("Vanguard", "Special", "VanguardSpecial", "Shield Bash", "vanguard_special.wav", synth_vanguard_special),
    CueSpec("Vanguard", "Skill", "VanguardSkill", "Fortress Aegis", "vanguard_skill.wav", synth_vanguard_skill),
    # Striker
    CueSpec("Striker", "Basic", "StrikerBasic", "Twin Slash", "striker_basic.wav", synth_striker_basic),
    CueSpec("Striker", "Special", "StrikerSpecial", "Flurry Cross", "striker_special.wav", synth_striker_special),
    CueSpec("Striker", "Skill", "StrikerSkill", "Blade Tempest", "striker_skill.wav", synth_striker_skill),
    # Marksman
    CueSpec("Marksman", "Basic", "MarksmanBasic", "Precision Shot", "marksman_basic.wav", synth_marksman_basic),
    CueSpec("Marksman", "Special", "MarksmanSpecial", "Piercing Volley", "marksman_special.wav", synth_marksman_special),
    CueSpec("Marksman", "Skill", "MarksmanSkill", "Rain of Arrows", "marksman_skill.wav", synth_marksman_skill),
    # Berserker
    CueSpec("Berserker", "Basic", "BerserkerBasic", "Greataxe Cleave", "berserker_basic.wav", synth_berserker_basic),
    CueSpec("Berserker", "Special", "BerserkerSpecial", "Seismic Slam", "berserker_special.wav", synth_berserker_special),
    CueSpec("Berserker", "Skill", "BerserkerSkill", "Crystalline Cataclysm", "berserker_skill.wav", synth_berserker_skill),
    # Healer
    CueSpec("Healer", "Basic", "HealerBasic", "Holy Bolt", "healer_basic.wav", synth_healer_basic),
    CueSpec("Healer", "Special", "HealerSpecial", "Radiant Pulse", "healer_special.wav", synth_healer_special),
    CueSpec("Healer", "Skill", "HealerSkill", "Sanctuary Miracle", "healer_skill.wav", synth_healer_skill),
    # Scholar
    CueSpec("Scholar", "Basic", "ScholarBasic", "Arcane Spark", "scholar_basic.wav", synth_scholar_basic),
    CueSpec("Scholar", "Special", "ScholarSpecial", "Chain Lightning", "scholar_special.wav", synth_scholar_special),
    CueSpec("Scholar", "Skill", "ScholarSkill", "Supernova Cataclysm", "scholar_skill.wav", synth_scholar_skill),
]


def measure_audio(stereo: np.ndarray) -> dict[str, float]:
    peak = float(np.max(np.abs(stereo)))
    rms = float(np.sqrt(np.mean(stereo * stereo)))
    thresh = peak * db_to_lin(-30.0)
    mono_abs = np.max(np.abs(stereo), axis=0)
    above = np.nonzero(mono_abs >= thresh)[0]
    onset_s = float(above[0]) / SR if len(above) > 0 else 0.0
    return {
        "duration_s": round(stereo.shape[1] / SR, 3),
        "peak_dbfs": round(lin_to_db(peak), 2),
        "rms_dbfs": round(lin_to_db(rms), 2),
        "onset_ms": round(onset_s * 1000.0, 2),
    }


def write_wav(path: str, stereo: np.ndarray) -> int:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    interleaved = np.empty(stereo.shape[1] * 2, dtype=np.int16)
    clipped = np.clip(stereo, -1.0, 1.0)
    interleaved[0::2] = np.round(clipped[0] * 32767.0).astype(np.int16)
    interleaved[1::2] = np.round(clipped[1] * 32767.0).astype(np.int16)
    with wave.open(path, "wb") as wf:
        wf.setnchannels(2)
        wf.setsampwidth(2)
        wf.setframerate(SR)
        wf.writeframes(interleaved.tobytes())
    return os.path.getsize(path)


def main() -> None:
    repo_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    default_out = os.path.join(repo_root, "assets", "audio", "archetype_attacks")

    parser = argparse.ArgumentParser(description="Generate Infinite Tower archetype attack SFX WAVs.")
    parser.add_argument(
        "--only",
        nargs="+",
        default=None,
        help="Optional filter by archetype name or catalog key (case-insensitive), e.g. --only vanguard scholar",
    )
    parser.add_argument("--out", default=default_out, help="Output directory for generated WAV files.")
    parser.add_argument("--list", action="store_true", help="List all 18 cues and exit.")
    args = parser.parse_args()

    if args.list:
        for cue in CUES:
            print(f"{cue.catalog_key:18s}  {cue.archetype:10s}  {cue.tier:7s}  {cue.attack_name:24s}  {cue.filename}")
        return

    filters = {f.lower() for f in args.only} if args.only else None
    selected = [
        c
        for c in CUES
        if filters is None
        or c.archetype.lower() in filters
        or c.catalog_key.lower() in filters
        or c.filename.lower() in filters
    ]
    if not selected:
        raise SystemExit(f"No cues matched --only {args.only}")

    manifest_entries: list[dict[str, object]] = []
    print(f"Rendering {len(selected)} archetype attack SFX to {args.out} ({SR} Hz, 16-bit stereo):")
    print(f"{'Catalog Key':18s} {'File':24s} {'Dur':>6s} {'Peak':>8s} {'RMS':>8s} {'Onset':>7s} {'Bytes':>8s}")
    print("-" * 85)

    for cue in selected:
        audio = cue.synth()
        out_path = os.path.join(args.out, cue.filename)
        size_bytes = write_wav(out_path, audio)
        stats = measure_audio(audio)
        print(
            f"{cue.catalog_key:18s} {cue.filename:24s} "
            f"{stats['duration_s']:5.2f}s {stats['peak_dbfs']:6.1f}dB "
            f"{stats['rms_dbfs']:6.1f}dB {stats['onset_ms']:5.1f}ms {size_bytes:8d}"
        )
        manifest_entries.append(
            {
                "catalogKey": cue.catalog_key,
                "archetype": cue.archetype,
                "tier": cue.tier,
                "attackName": cue.attack_name,
                "filename": cue.filename,
                "repoPath": f"assets/audio/archetype_attacks/{cue.filename}",
                "sampleRate": SR,
                "channels": 2,
                "bytes": size_bytes,
                **stats,
            }
        )

    if filters is None:
        manifest_path = os.path.join(args.out, "manifest.json")
        with open(manifest_path, "w", encoding="utf-8") as mf:
            json.dump({"sampleRate": SR, "channels": 2, "cues": manifest_entries}, mf, indent=2)
            mf.write("\n")
        print("-" * 85)
        print(f"Wrote manifest: {manifest_path}")


if __name__ == "__main__":
    main()
