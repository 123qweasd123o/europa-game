"""Собирает звуки игры из формул и кладёт их в sounds/ в формате ogg.
Запуск: python3 tools/make_sounds.py  (нужны numpy, scipy и ffmpeg)
Можно собрать только некоторые: python3 tools/make_sounds.py knock_1 dark"""
import os
import subprocess
import sys

import numpy as np
from scipy.signal import butter, fftconvolve, sosfilt

RATE = 32000
OUT = os.path.join(os.path.dirname(__file__), "..", "sounds")
SOUNDS = {}


def sound(name, volume=0.8):
    """Запоминает функцию, которая возвращает волну. volume это громкость самого громкого места."""
    def keep(make):
        SOUNDS[name] = (make, volume)
        return make
    return keep


def time(length):
    return np.arange(int(length * RATE)) / RATE


def noise(length, rng):
    return rng.standard_normal(int(length * RATE))


def band(wave, low=None, high=None, order=2):
    if low:
        wave = sosfilt(butter(order, low, "highpass", fs=RATE, output="sos"), wave)
    if high:
        wave = sosfilt(butter(order, high, "lowpass", fs=RATE, output="sos"), wave)
    return wave


def slow(length, rng, speed=1.0):
    """Плавная случайная кривая от 0 до 1."""
    points = rng.random(max(4, int(length * speed) + 4))
    return np.interp(time(length) * speed, np.arange(len(points)), points)


def glide(freqs, length):
    """Фаза тона, который плавно проходит через частоты freqs."""
    line = np.interp(time(length), np.linspace(0, length, len(freqs)), freqs)
    line = np.convolve(np.pad(line, 2000, mode="edge"), np.hanning(4000) / np.hanning(4000).sum(), "same")[2000:-2000]
    return 2 * np.pi * np.cumsum(line) / RATE


def room(wave, seconds, dark, wet, rng, early=()):
    """Эхо помещения или воды: затухающий шум. Чем меньше dark, тем глуше."""
    tail = noise(seconds, rng) * np.exp(-time(seconds) * 6.0 / seconds)
    tail = band(tail, 40, dark)
    tail /= np.sqrt(np.sum(tail ** 2)) + 1e-9
    for at, power in early:
        tail[int(at * RATE)] += power
    out = np.pad(wave, (0, len(tail) - 1))
    return out + wet * fftconvolve(wave, tail)


def looped(wave, cross):
    """Склеивает конец с началом, чтобы круг был без щелчка."""
    n = int(cross * RATE)
    ramp = np.sin(np.linspace(0, np.pi / 2, n))
    body = wave[n:].copy()
    body[-n:] = body[-n:] * ramp[::-1] + wave[:n] * ramp
    return body


def place(track, wave, at):
    start = int(at * RATE)
    end = min(len(track), start + len(wave))
    if end > start:
        track[start:end] += wave[: end - start]


def modes(freqs, falls, length):
    t = time(length)
    return sum(np.sin(2 * np.pi * f * t + i) * np.exp(-t / d) / (1 + i * 0.5) for i, (f, d) in enumerate(zip(freqs, falls)))


def bubble(freq, length, rise):
    t = time(length)
    return np.sin(2 * np.pi * freq * (t + rise * t * t / length)) * np.exp(-t * 5 / length) * np.minimum(t * 400, 1)


# --- вода и пузыри ---

def bubbles(seed, count, length, low, high):
    rng = np.random.default_rng(seed)
    track = np.zeros(int((length + 0.5) * RATE))
    for _ in range(count):
        at = length * rng.beta(1.3, 2.6)
        place(track, bubble(rng.uniform(low, high), rng.uniform(0.04, 0.16), rng.uniform(0.2, 0.9)) * rng.uniform(0.15, 1), at)
    return room(band(track, 90, 1500), 1.2, 900, 0.5, rng)


sound("bubbles_1")(lambda: bubbles(1, 26, 2.4, 240, 900))
sound("bubbles_2")(lambda: bubbles(2, 9, 1.6, 150, 420))
sound("bubbles_3")(lambda: bubbles(3, 60, 4.2, 300, 1300))
sound("bubbles_4")(lambda: bubbles(4, 4, 2.0, 110, 240))


def drip(seed):
    rng = np.random.default_rng(seed)
    wave = np.concatenate([noise(0.004, rng) * 0.4, bubble(rng.uniform(900, 1700), 0.07, 0.5)])
    return room(band(wave, 300, 6000), 0.7, 3500, 0.55, rng)


sound("drip_1", 0.5)(lambda: drip(5))
sound("drip_2", 0.5)(lambda: drip(6))
sound("drip_3", 0.5)(lambda: drip(7))


# --- железо ---

def hit(rng, power=1.0):
    """Удар по корпусу снаружи: глухое железо."""
    base = rng.uniform(58, 84)
    freqs = [base, base * 1.62, base * 2.71, base * 4.1, base * 6.3, base * 9.7]
    ring = modes(freqs, [0.42, 0.33, 0.24, 0.15, 0.09, 0.05], 1.6)
    crack = band(noise(0.05, rng), 120, 1600) * np.exp(-time(0.05) * 90) * 1.6
    ring[: len(crack)] += crack
    return band(ring, 35, 1500) * power


def knocks(seed, times):
    rng = np.random.default_rng(seed)
    state = rng.bit_generator.state
    track = np.zeros(int((times[-1][0] + 1.7) * RATE))
    for at, power in times:
        rng.bit_generator.state = state # одна и та же рука бьёт в одно и то же место
        place(track, hit(rng, power), at)
    return room(track, 2.4, 700, 0.6, rng)


sound("knock_1")(lambda: knocks(11, [(0, 1.0)]))
sound("knock_2")(lambda: knocks(12, [(0, 0.7), (0.62, 1.0)]))
sound("knock_3")(lambda: knocks(13, [(0, 0.8), (0.55, 0.85), (1.1, 1.0)]))
sound("knock_4")(lambda: knocks(14, [(0, 0.5), (0.21, 0.6), (0.43, 0.5), (1.7, 1.0)]))


def groan(seed, freqs, length):
    """Корпус стонет под давлением: металл трётся рывками, рывки сливаются в тон."""
    rng = np.random.default_rng(seed)
    phase = glide(freqs, length) + np.cumsum(rng.standard_normal(int(length * RATE))) * 0.006
    saw = 2 * ((phase / (2 * np.pi)) % 1) - 1
    grit = 0.55 + 0.45 * slow(length, rng, 9)
    body = sum(band(saw * grit, f * 0.86, f * 1.16, 1) * p for f, p in ((112, 1.0), (205, 0.8), (340, 0.55), (610, 0.3), (980, 0.14)))
    body *= np.sin(np.pi * np.linspace(0, 1, len(body))) ** 0.8 * (0.35 + 0.65 * slow(length, rng, 2.2))
    return room(band(body, 40, 1800), 2.8, 900, 0.55, rng)


sound("groan_1")(lambda: groan(21, [46, 61, 52, 70, 38], 3.4))
sound("groan_2")(lambda: groan(22, [88, 74, 97, 60], 2.6))
sound("groan_3")(lambda: groan(23, [31, 36, 33, 44, 29, 26], 5.2))


@sound("scrape")
def _scrape():
    """Кто-то ведёт чем-то твёрдым вдоль борта."""
    rng = np.random.default_rng(31)
    length = 5.5
    t = time(length)
    grain = (rng.random(len(t)) > 0.994) * rng.standard_normal(len(t))
    wave = band(noise(length, rng), 380, 1700) * 0.25 + band(grain, 300, 2400) * 3.0
    wave *= (0.25 + 0.75 * slow(length, rng, 5)) * np.sin(np.pi * t / length) ** 0.7
    wave += np.sin(glide([420, 470, 445, 520, 380], length)) * 0.05 * slow(length, rng, 6) ** 2 * np.sin(np.pi * t / length)
    return room(wave, 1.6, 1500, 0.5, rng)


# --- живое ---

def moan(seed, freqs, length, breath):
    """Далёкий голос большого животного."""
    rng = np.random.default_rng(seed)
    t = time(length)
    phase = glide(freqs, length) + 0.5 * np.sin(2 * np.pi * 4.3 * t) * slow(length, rng, 1)
    voice = sum(np.sin(phase * k) * p for k, p in ((1, 1.0), (2, 0.5), (3, 0.28), (4, 0.1), (0.5, 0.45)))
    shape = np.sin(np.pi * t / length) ** 1.4 * (0.6 + 0.4 * slow(length, rng, 1.5))
    air = band(noise(length, rng), 120, 700) * breath
    return room(band((voice + air) * shape, 30, 900), 6.0, 480, 1.4, rng)


sound("moan_1")(lambda: moan(41, [92, 128, 118, 74, 62], 4.6, 0.10))
sound("moan_2")(lambda: moan(42, [58, 55, 71, 49, 44, 40], 6.0, 0.14))
sound("moan_3")(lambda: moan(43, [210, 285, 190, 240, 150], 3.0, 0.06))


@sound("breath", 0.5)
def _breath():
    """Вдох и выдох рядом, хотя рядом никого нет."""
    rng = np.random.default_rng(51)
    length = 3.6
    t = time(length)
    into = np.clip(np.sin(np.pi * t / 1.3), 0, 1) * (t < 1.3)
    out = np.clip(np.sin(np.pi * (t - 1.6) / 1.9), 0, 1) ** 0.7 * (t > 1.6) * (t < 3.5)
    wave = band(noise(length, rng), 700, 2600) * into * 0.7 + band(noise(length, rng), 280, 1300) * out
    return room(wave, 0.5, 2500, 0.35, rng)


# --- приборы ---

def tone(freqs, length, fall, wet, seed):
    rng = np.random.default_rng(seed)
    t = time(length)
    wave = sum(np.sin(2 * np.pi * f * t) * p for f, p in freqs) * np.exp(-t * fall) * np.minimum(t * 300, 1)
    return room(wave, 1.6, 1800, wet, rng)


sound("blip", 0.5)(lambda: tone([(740, 1.0), (1480, 0.15)], 0.3, 14, 0.35, 61))
sound("contact", 0.7)(lambda: tone([(392, 1.0), (415, 0.8), (784, 0.2)], 0.6, 7, 0.5, 62))


@sound("zoom", 0.4)
def _zoom():
    rng = np.random.default_rng(63)
    length = 0.7
    t = time(length)
    motor = np.sign(np.sin(glide([120, 210, 205, 150], length))) * 0.3 + band(noise(length, rng), 900, 3000) * 0.12
    return room(band(motor, 150, 2400) * np.minimum(t * 40, 1) * np.minimum((length - t) * 25, 1), 0.3, 3000, 0.3, rng)


@sound("seat", 0.6)
def _seat():
    rng = np.random.default_rng(64)
    track = np.zeros(int(1.1 * RATE))
    place(track, band(noise(0.35, rng), 200, 1100) * np.sin(np.pi * time(0.35) / 0.35) * 0.35, 0)
    place(track, hit(rng, 0.8)[: int(0.5 * RATE)] * np.exp(-time(0.5) * 9), 0.22)
    place(track, band(groan(65, [150, 190, 130], 0.5), 200, 2000) * 0.5, 0.35)
    return room(track, 0.4, 2500, 0.3, rng)


@sound("pencil", 0.35)
def _pencil():
    rng = np.random.default_rng(66)
    length = 0.75
    strokes = np.abs(np.sin(np.pi * time(length) * 3.4)) ** 0.6
    return band(noise(length, rng), 1400, 5200) * strokes * (0.5 + 0.5 * slow(length, rng, 60)) * np.minimum((length - time(length)) * 12, 1)


@sound("geiger", 0.4)
def _geiger():
    rng = np.random.default_rng(67)
    return room(noise(0.003, rng) * np.exp(-time(0.003) * 900), 0.12, 6000, 0.4, rng)


# --- заставка ---

@sound("sun", 0.8)
def _sun():
    """Солнце: низкий рёв с треском."""
    rng = np.random.default_rng(71)
    length = 14.0
    t = time(length)
    roar = band(noise(length, rng), 25, 160) * (0.5 + 0.5 * slow(length, rng, 1.2)) * 1.4
    fizz = band(noise(length, rng), 700, 3200) * slow(length, rng, 3) ** 4 * 0.35
    return (roar + fizz + 0.4 * np.sin(glide([33, 36, 31, 41], length))) * np.minimum(t / 1.5, 1) * np.minimum((length - t) / 3, 1)


@sound("fall", 0.8)
def _fall():
    """Капсула падает: воздуха почти нет, гудит сам корпус. В конце удар и треск льда."""
    rng = np.random.default_rng(72)
    track = np.zeros(int(9.5 * RATE))
    length = 5.0
    t = time(length)
    place(track, (band(noise(length, rng), 60, 420) + 0.6 * np.sin(glide([140, 96, 70, 52], length))) * (t / length) ** 2, 0)
    place(track, band(noise(3.0, rng), 28, 240) * np.exp(-time(3.0) * 1.7) * 4.0 + np.sin(glide([62, 38, 30], 3.0)) * np.exp(-time(3.0) * 1.6) * 3, length)
    for _ in range(26):
        place(track, band(noise(0.05, rng), 500, 4200) * np.exp(-time(0.05) * 70) * rng.uniform(0.4, 1.6), length + rng.exponential(0.7))
    return room(track, 3.0, 1400, 0.4, rng)


@sound("melt", 0.7)
def _melt():
    """Горячий нос прожигает лёд: шипение, бульканье, редкий треск."""
    rng = np.random.default_rng(73)
    length = 13.0
    t = time(length)
    track = band(noise(length, rng), 1200, 5200) * (0.25 + 0.35 * slow(length, rng, 6)) * 0.4
    track += band(noise(length, rng), 40, 200) * 0.8 * (0.6 + 0.4 * slow(length, rng, 2))
    for _ in range(150):
        place(track, bubble(rng.uniform(120, 700), rng.uniform(0.05, 0.14), 0.5) * rng.uniform(0.1, 0.5), rng.uniform(0, length))
    for _ in range(9):
        place(track, hit(rng, rng.uniform(0.4, 1.1)), rng.uniform(1, length - 1.5))
    track *= np.minimum(t / 1.2, 1) * np.minimum((length - t) / 2, 1)
    return room(track, 1.4, 2200, 0.3, rng)


@sound("plunge", 0.85)
def _plunge():
    """Капсула проваливается в воду, пузыри уходят вверх, и становится тихо."""
    rng = np.random.default_rng(74)
    track = np.zeros(int(9.0 * RATE))
    place(track, band(noise(2.0, rng), 30, 700) * np.exp(-time(2.0) * 2.4) * 2.2 + np.sin(glide([75, 44, 34], 2.0)) * np.exp(-time(2.0) * 2) * 2.4, 0)
    for _ in range(230):
        place(track, bubble(rng.uniform(140, 1100), rng.uniform(0.04, 0.18), 0.6) * rng.uniform(0.1, 0.6), 0.2 + rng.exponential(1.6))
    return room(band(track, 28, 1500), 4.0, 600, 0.6, rng)


# --- музыка темноты ---

def pad(seed, length, chord, dark, breath):
    """Медленный гул: расстроенные тоны, каждый дышит сам по себе."""
    rng = np.random.default_rng(seed)
    full = length + 6.0
    t = time(full)
    track = np.zeros(len(t))
    for freq, power in chord:
        for off in (-0.35, 0.0, 0.41):
            swell = 0.25 + 0.75 * slow(full, rng, 0.14) ** 1.5
            track += np.sin(2 * np.pi * (freq + off) * t + rng.uniform(0, 6)) * swell * power
    track += band(noise(full, rng), 60, dark) * slow(full, rng, 0.2) ** 2 * breath
    return looped(band(track, 24, 1400), 6.0)


@sound("dark", 0.6)
def _dark():
    rng = np.random.default_rng(81)
    track = pad(81, 64.0, [(36.7, 1.0), (55.0, 0.7), (58.3, 0.32), (110.0, 0.16), (116.5, 0.12), (174.6, 0.06), (220.0, 0.05), (233.1, 0.05), (311.1, 0.025)], 420, 2.2)
    for at, wave in ((9.0, moan(82, [66, 62, 70, 58], 7.0, 0.1)), (38.0, moan(83, [104, 98, 87], 6.0, 0.08))):
        place(track, wave / np.abs(wave).max() * 0.55, at)
    for at in (20.5, 27.0, 51.0): # далёкий колокол, будто бьют по затонувшему железу
        bell = room(modes([174.6, 247, 369, 523], [2.6, 1.9, 1.2, 0.7], 5.0), 5.0, 700, 1.2, rng)
        place(track, bell / np.abs(bell).max() * 0.22, at)
    return track


sound("quiet", 0.5)(lambda: pad(91, 48.0, [(55.0, 0.8), (82.4, 0.6), (110.0, 0.45), (138.6, 0.22), (164.8, 0.2), (220.0, 0.08)], 500, 1.2))


def save(name):
    make, volume = SOUNDS[name]
    wave = np.asarray(make(), dtype=np.float64)
    if name not in ("dark", "quiet"):
        loud = np.flatnonzero(np.abs(wave) > np.abs(wave).max() * 0.002)
        wave = wave[: loud[-1] + 1]
        fade = min(len(wave), int(0.05 * RATE))
        wave[-fade:] *= np.linspace(1, 0, fade)
    wave = (wave / np.abs(wave).max() * volume * 32767).astype("<i2")
    path = os.path.join(OUT, name + ".ogg")
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-f", "s16le", "-ar", str(RATE), "-ac", "1", "-i", "-",
        "-c:a", "libvorbis", "-q:a", "4", path], input=wave.tobytes(), check=True)
    level = np.sqrt(np.mean((wave / 32767) ** 2))
    print(f"{name:10} {len(wave) / RATE:5.1f} с  средняя громкость {20 * np.log10(level + 1e-9):6.1f} дБ")


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    for name in sys.argv[1:] or SOUNDS:
        save(name)
