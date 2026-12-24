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
ROUND = ("dark", "quiet", "hum", "water", "hiss", "chase", "servo") # звучат по кругу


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


def motor(freqs, length, seed, dark=900):
    """Маленький мотор за стенкой: глухое ровное жужжание."""
    rng = np.random.default_rng(seed)
    phase = glide(freqs, length)
    wave = sum(np.sin(phase * k + k) / k ** 1.3 for k in (1, 2, 3, 5)) * (0.8 + 0.2 * np.sin(phase / 7))
    return band(wave + band(noise(length, rng), 200, 1200) * 0.12, 60, dark)


@sound("zoom", 0.4)
def _zoom():
    return room(soft(motor([95, 150, 146, 110], 0.7, 63), 0.09, 0.2), 0.4, 1500, 0.35, np.random.default_rng(63))


# --- пульт и вещи в лодке ---
# Ни один звук не начинается щелчком: у каждого мягкое начало, глухая середина и немного эха каюты.

def soft(wave, rise=0.012, fall=0.06):
    """Плавное начало и плавный конец."""
    t = np.arange(len(wave)) / RATE
    return wave * np.sin(np.clip(t / rise, 0, 1) * np.pi / 2) ** 2 * np.clip((t[-1] - t) / fall, 0, 1)


def cabin(wave, seed, wet=0.3, dark=1600):
    return room(wave, 0.45, dark, wet, np.random.default_rng(seed))


def thump(freq, length, fall, seed, rustle=0.3, dark=900):
    """Мягкий глухой толчок: тон, который чуть оседает, и немного шороха."""
    t = time(length)
    tone_down = np.sin(2 * np.pi * freq * (t - 0.18 * t * t / length)) * np.exp(-t * fall)
    return soft(tone_down + band(noise(length, np.random.default_rng(seed)), 120, dark) * np.exp(-t * fall * 1.6) * rustle, 0.006, 0.03)


for i in range(3):
    sound(f"button_{i + 1}", 0.45)(lambda i=i: cabin(thump(150 + 14 * i, 0.16, 34, 101 + i, 0.45, 1300), 101 + i))
    sound(f"step_{i + 1}", 0.45)(lambda i=i: cabin(thump(78 + 6 * i, 0.22, 26, 111 + i, 0.6, 700), 111 + i, 0.45, 900))


@sound("lever", 0.55)
def _lever():
    track = np.zeros(int(0.7 * RATE))
    place(track, soft(motor([70, 62, 58], 0.3, 121, 500), 0.05, 0.1) * 0.35, 0)
    place(track, thump(74, 0.4, 13, 122, 0.4, 800), 0.18)
    return cabin(track, 121, 0.45, 1200)


@sound("paper", 0.35)
def _paper():
    rng = np.random.default_rng(123)
    length = 0.55
    t = time(length)
    return soft(band(noise(length, rng), 500, 2600) * (0.35 + 0.65 * slow(length, rng, 26) ** 2) * np.sin(np.pi * t / length), 0.05, 0.12)


@sound("photo", 0.35)
def _photo():
    track = np.zeros(int(0.4 * RATE))
    place(track, thump(210, 0.12, 42, 124, 0.8, 1800), 0)
    place(track, thump(170, 0.14, 40, 125, 0.7, 1500) * 0.7, 0.11)
    return cabin(track, 124)


@sound("tape", 0.4)
def _tape():
    rng = np.random.default_rng(126)
    length = 1.3
    track = soft(band(noise(length, rng), 200, 2200) * 0.10 * (0.8 + 0.2 * slow(length, rng, 12)), 0.1, 0.7)
    place(track, thump(140, 0.2, 28, 127, 0.5, 1200) * 0.8, 0.02)
    place(track, soft(motor([60, 84, 88], 0.8, 128, 500), 0.2, 0.4) * 0.12, 0.12)
    return cabin(track, 126)


@sound("beep", 0.3)
def _beep():
    """Датчик стены: короткий тёплый тон, а не писк."""
    t = time(0.16)
    return cabin(soft((np.sin(2 * np.pi * 520 * t) + 0.2 * np.sin(2 * np.pi * 1040 * t)) * np.exp(-t * 14), 0.015, 0.05), 129, 0.35)


@sound("click", 0.4)
def _click():
    """Щелчок хищника, пришедший сквозь воду и сталь."""
    t = time(0.09)
    return room(soft(np.sin(2 * np.pi * (760 - 1800 * t) * t) * np.exp(-t * 60), 0.004, 0.03), 0.9, 900, 0.55, np.random.default_rng(130))


@sound("screen", 0.35)
def _screen():
    t = time(0.7)
    return cabin(soft(np.sin(glide([90, 260, 340, 350], 0.7)) * np.exp(-t * 5) + 0.3 * np.sin(glide([180, 520, 680, 700], 0.7)) * np.exp(-t * 8), 0.05, 0.2), 131)


@sound("night", 0.3)
def _night():
    t = time(1.2)
    return cabin(soft(np.sin(glide([240, 520, 640, 660], 1.2)) * np.exp(-t * 2.6), 0.12, 0.4), 132)


@sound("found", 0.4)
def _found():
    """Две тихие ноты пианино из темы."""
    track = np.zeros(int(3.2 * RATE))
    for at, note in ((0, 69), (0.26, 76)):
        wave = felt(note, 0.5, 0.45)
        place(track, wave * 0.8, at)
    return room(track, 2.4, 1800, 0.4, np.random.default_rng(133))


@sound("chime", 0.35)
def _chime():
    """Веха с чёрным ящиком: далёкий колокольчик под водой."""
    return room(soft(modes([392, 784.5, 1083, 1571], [1.1, 0.7, 0.4, 0.2], 2.4), 0.02, 0.4), 3.0, 1300, 0.8, np.random.default_rng(134))


@sound("servo", 0.35)
def _servo():
    """Рука работает: круг без начала и конца."""
    return looped(motor([82, 84, 81, 83, 82], 2.4, 135, 620), 0.4)


# --- удары и беда ---

def crunch(seed, freqs, length, fall, dark, grit=0.7):
    """Удар по корпусу изнутри: сначала толчок воды, потом железо долго отвечает."""
    rng = np.random.default_rng(seed)
    t = time(length)
    wave = np.sin(glide(freqs, length)) * np.exp(-t * fall) * 1.3
    wave += band(noise(length, rng), 40, dark) * np.exp(-t * fall * 1.5) * grit * (0.5 + 0.5 * slow(length, rng, 18))
    return room(soft(wave, 0.018, 0.3), 2.2, 650, 0.6, rng)


sound("bite_1", 0.75)(lambda: crunch(141, [84, 52, 40], 1.4, 3.4, 620))
sound("bite_2", 0.75)(lambda: crunch(142, [72, 58, 36], 1.6, 3.0, 520, 0.9))
sound("stone_1", 0.65)(lambda: crunch(143, [58, 46, 40], 1.0, 4.4, 420, 0.9))
sound("stone_2", 0.65)(lambda: crunch(144, [66, 50, 44], 0.9, 4.8, 480, 1.0))
sound("boom", 0.9)(lambda: crunch(145, [48, 34, 27, 24], 4.6, 0.95, 260, 1.4))


@sound("shock", 0.5)
def _shock():
    """Разряд уходит по обшивке: гул, а не треск."""
    rng = np.random.default_rng(146)
    length = 0.9
    t = time(length)
    hum = np.sin(2 * np.pi * 60 * t) + 0.6 * np.sin(2 * np.pi * 120 * t + 1) + 0.3 * np.sin(2 * np.pi * 240 * t + 2)
    fizz = band(noise(length, rng), 300, 1800) * slow(length, rng, 40) ** 3 * 1.6
    return room(soft((hum * 0.8 + fizz) * np.exp(-t * 4.2), 0.02, 0.3), 1.6, 800, 0.5, rng)


@sound("roar", 0.8)
def _roar():
    """Рёв, который больше чувствуешь, чем слышишь."""
    rng = np.random.default_rng(147)
    length = 5.0
    t = time(length)
    phase = glide([30, 46, 42, 33, 27], length) + 1.6 * np.sin(2 * np.pi * 5.2 * t) * slow(length, rng, 1)
    voice = sum(np.sin(phase * k) * p for k, p in ((1, 1.0), (2, 0.55), (3, 0.3), (5, 0.12)))
    return room(soft(band(voice + band(noise(length, rng), 60, 380) * 0.35, 24, 520) * np.sin(np.pi * t / length) ** 1.2, 0.3, 0.8), 5.0, 380, 1.1, rng)


@sound("jaws", 0.9)
def _jaws():
    """Крышка закрывается: вода уходит, глухой удар, и скрипит весь корпус."""
    rng = np.random.default_rng(148)
    track = np.zeros(int(6.0 * RATE))
    t = time(1.4)
    place(track, band(noise(1.4, rng), 30, 300) * (t / 1.4) ** 2.5 * 1.2, 0)
    place(track, crunch(149, [52, 34, 25], 3.0, 1.3, 300, 1.2), 1.3)
    place(track, groan(150, [44, 58, 40, 30], 3.6) * 0.8, 1.9)
    return track


@sound("beat", 0.6)
def _beat():
    t = time(0.6)
    late = np.clip(t - 0.19, 0, 1)
    return soft(np.sin(2 * np.pi * 46 * t) * np.exp(-t * 20) + 0.7 * np.sin(2 * np.pi * 44 * late) * np.exp(-late * 20) * (t > 0.19), 0.02, 0.1)


@sound("heart", 0.8)
def _heart():
    t = time(1.6)
    late = np.clip(t - 0.44, 0, 2)
    return soft(np.sin(2 * np.pi * 34 * t) * np.exp(-t * 6) + 0.8 * np.sin(2 * np.pi * 32 * late) * np.exp(-late * 6) * (t > 0.44), 0.03, 0.3)


# --- то, что звучит всегда ---

@sound("hum", 0.6)
def _hum():
    return pad(151, 16.0, [(41, 1.0), (61.5, 0.55), (82, 0.25), (123, 0.12)], 160, 0.5)


@sound("water", 0.6)
def _water():
    """Вода вдоль борта: ровный тёмный шорох, который медленно дышит."""
    rng = np.random.default_rng(152)
    full = 18.0
    return looped(band(noise(full, rng), 50, 340, 1) * (0.55 + 0.45 * slow(full, rng, 0.5)), 3.0)


@sound("hiss", 0.5)
def _hiss():
    rng = np.random.default_rng(153)
    full = 7.0
    return looped(band(noise(full, rng), 350, 2300, 1) * (0.75 + 0.25 * slow(full, rng, 5)), 1.0)


sound("chase", 0.7)(lambda: pad(154, 12.0, [(27.5, 1.0), (29.1, 0.8), (55.0, 0.4), (58.3, 0.35)], 120, 0.5))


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


# --- музыка биомов ---
# Одна грустная тема на всю игру. В каждом биоме её играют другие инструменты, в другой тональности и темпе.

LEAD = 8  # долей вступления
THEME = [(0, 7, 3), (3, 5, 1), (4, 3, 3), (7, 0, 1), (8, -2, 2), (10, 3, 2), (12, 2, 4), (16, 7, 3), (19, 10, 1),
    (20, 12, 2), (22, 7, 2), (24, 8, 2), (26, 5, 1), (27, 3, 1), (28, 2, 2), (30, 0, 3)]  # доля, ступень от тоники, длина
MINOR, SIXTH, THIRD, FIFTH, FOURTH, DOMINANT = (0, 3, 7), (-4, 0, 3, 7), (-9, -5, -2, 3), (-5, -2, 2), (-7, -4, 0, 5), (-5, -1, 2, 5)
VERSE = [MINOR, SIXTH, THIRD, FIFTH, MINOR, SIXTH, FOURTH, DOMINANT]
LAMENT = [(0, 3, 7), (-2, 3, 7), (-4, 0, 3), (-5, -1, 2), (0, 3, 7), (-2, 2, 5), (-4, 0, 3, 7), (-5, 0, 2)]


def pitch(note):
    return 440.0 * 2 ** ((note - 69) / 12)


class Tape:
    """Стереозапись: сюда кладут ноты, в конце добавляется большой тёмный зал."""

    def __init__(self, length, seed):
        self.rng = np.random.default_rng(seed)
        self.wave = np.zeros((int((length + 1) * RATE), 2))

    def put(self, wave, at, power, side=0.0):
        at = max(at + self.rng.normal(0, 0.012), 0) # живой человек чуть опаздывает
        start = int(at * RATE)
        end = min(len(self.wave), start + len(wave))
        for ear, share in enumerate((np.sqrt(0.5 - side / 2), np.sqrt(0.5 + side / 2))):
            self.wave[start:end, ear] += wave[: end - start] * power * share

    def finish(self, wet=0.55, dark=2600, seconds=6.0):
        ears = []
        for ear in range(2):
            dry = self.wave[:, ear]
            tail = noise(seconds, self.rng) * np.exp(-time(seconds) * 6.5 / seconds) * np.minimum(time(seconds) * 30, 1)
            tail = band(tail, 90, dark)
            tail /= np.sqrt(np.sum(tail ** 2))
            ears.append(np.pad(dry, (0, len(tail) - 1)) + wet * fftconvolve(dry, tail))
        out = np.stack(ears, axis=1)
        fade = int(5 * RATE)
        out[-fade:] *= np.linspace(1, 0, fade)[:, None] ** 2
        return out


def felt(note, length, touch=0.6):
    """Пианино с войлоком на струнах."""
    f = pitch(note)
    t = time(min(length + 2.6, 7.0))
    wave = np.zeros(len(t))
    for k in range(1, 9):
        real = f * k * np.sqrt(1 + 0.0004 * k * k)
        if real < RATE * 0.4:
            wave += np.sin(2 * np.pi * real * t + k) * np.exp(-t * (0.55 + 0.33 * k) * (f / 260) ** 0.4) * touch ** (k - 1) / k ** 0.6
    thump = band(np.random.default_rng(note).standard_normal(len(t)), 60, 420) * np.exp(-t * 60) * 0.25
    damp = np.clip((length + 2.6 - t) / 2.0, 0, 1)
    return (wave + thump) * np.minimum(t * 220, 1) * damp


def bowed(note, length, dark=1400, shake=1.0):
    """Виолончель: медленная атака, живое дрожание."""
    f = pitch(note)
    t = time(length + 1.2)
    rng = np.random.default_rng(note * 7 + int(length * 10))
    vibrato = 0.0045 * shake * np.sin(2 * np.pi * 4.7 * t + 1) * np.clip(t - 0.5, 0, 1)
    phase = 2 * np.pi * np.cumsum(f * (1 + vibrato + 0.0015 * (slow(length + 1.2, rng, 3) - 0.5))) / RATE
    wave = sum(np.sin(phase * k + k * k) / k ** 1.25 for k in range(1, 13) if f * k < RATE * 0.4)
    wave += band(noise(length + 1.2, rng), 500, 2200) * 0.03
    shape = np.clip(t / 0.9, 0, 1) ** 1.4 * np.clip((length + 1.2 - t) / 1.2, 0, 1) ** 1.5 * (0.8 + 0.2 * np.sin(np.pi * np.clip(t / length, 0, 1)))
    return band(wave, 60, dark) * shape


def glass(note, length):
    """Стеклянная гармоника и колокольчики: чистый тон с призвуками."""
    f = pitch(note)
    t = time(length + 3.0)
    return sum(np.sin(2 * np.pi * f * m * t) * np.exp(-t * d) * p for m, d, p in ((1, 1.1, 1.0), (2.0, 1.7, 0.22), (2.76, 2.6, 0.18), (5.4, 5.0, 0.07))) * np.minimum(t * 90, 1)


def choir(note, length, open_mouth=0.4):
    """Далёкий хор без слов."""
    rng = np.random.default_rng(note * 3 + 1)
    t = time(length + 1.8)
    voices = np.zeros(len(t))
    for _ in range(5):
        f = pitch(note) * (1 + rng.normal(0, 0.0028))
        phase = 2 * np.pi * f * t + 0.05 * f / 5 * np.sin(2 * np.pi * rng.uniform(4.2, 5.6) * t + rng.uniform(0, 6)) * 0.35
        voices += sum(np.sin(phase * k + rng.uniform(0, 6)) / k for k in range(1, 15) if f * k < RATE * 0.4)
    vowel = sum(band(voices, c * 0.82, c * 1.2, 1) * p for c, p in ((420 + 260 * open_mouth, 1.0), (850 + 300 * open_mouth, 0.5), (2500, 0.08)))
    return vowel * np.clip(t / 1.6, 0, 1) ** 1.3 * np.clip((length + 1.8 - t) / 1.8, 0, 1) ** 1.5 * 0.5


def chord_at(chords, at):
    """Первые LEAD долей стоит один аккорд, потом они идут по кругу. Тема входит вместе с кругом."""
    return chords[int(max(at - LEAD, 0) // 4) % len(chords)]


def score(name, beats, chords, key, beat, voices, seed, wet=0.55, dark=2600):
    def make():
        tape = Tape(beats * beat, seed)
        for voice in voices:
            voice(tape, chords, key, beat, beats)
        return tape.finish(wet, dark)
    SOUNDS[name] = (make, 0.75)


def melody(play, power, start=0, up=0, notes=THEME, side=0.0, only=None, hold=1.0):
    def voice(tape, chords, key, beat, beats):
        for at, step_up, length in notes:
            if only and not only[0] <= at < only[1]:
                continue
            if start + at < beats:
                tape.put(play(key + step_up + up, length * beat * hold), (start + at) * beat, power * tape.rng.uniform(0.85, 1.05), side)
    return voice


def harp(play, power, order, step_beats, up=0, start=0, stop=999, rest=0.0, side=0.25):
    """Ломаные аккорды: order это номера нот аккорда."""
    def voice(tape, chords, key, beat, beats):
        at = start
        k = 0
        while at < min(beats, stop):
            chord = chord_at(chords, at)
            n = order[k % len(order)]
            if n is not None and tape.rng.random() >= rest:
                note = chord[n % len(chord)] + 12 * (n // len(chord))
                tape.put(play(key + note + up, step_beats * beat * 2), at * beat, power * tape.rng.uniform(0.7, 1.05), side * np.sin(k * 1.3))
            at += step_beats
            k += 1
    return voice


def hold(play, power, parts, up=0, start=0, stop=999, bars=1):
    """Долгие ноты: parts это номера голосов аккорда."""
    def voice(tape, chords, key, beat, beats):
        for bar in range(start // 4, int(min(beats, stop) // 4), bars):
            chord = chord_at(chords, bar * 4)
            for i, n in enumerate(parts):
                note = chord[n % len(chord)] + 12 * (n // len(chord))
                tape.put(play(key + note + up, 4 * bars * beat * 0.98), bar * 4 * beat, power, -0.4 + 0.8 * i / max(len(parts) - 1, 1))
    return voice


deep_bow = lambda note, length: band(bowed(note, length, 620, 0.4), 70)
soft_bow = lambda note, length: bowed(note, length, 1000, 0.7)
FIRST, AGAIN = LEAD, LEAD + 32  # где тема звучит в первый и во второй раз

# Полюс: одинокое пианино, почти тишина.
score("m_pole", 68, VERSE, 69, 1.02, [harp(felt, 0.2, (0, None, 2, None, 4, None, None, None), 0.5, -12), melody(felt, 0.55, FIRST), melody(felt, 0.5, AGAIN, only=(0, 28)),
    hold(soft_bow, 0.07, (0, 2), -12, 24), melody(glass, 0.12, AGAIN, 12, only=(0, 28), side=0.4)], 201, 0.7, 2400)
# Тихая равнина: виолончель над долгим гулом.
score("m_plain", 60, LAMENT, 62, 1.12, [hold(deep_bow, 0.09, (0,), -12), hold(soft_bow, 0.05, (1, 2), 0), melody(bowed, 0.3, FIRST, -12, side=-0.2), harp(felt, 0.22, (3, None, None, 5, None, None, None, None), 0.5, 0, 4),
    melody(bowed, 0.26, AGAIN, 0, only=(0, 20), side=0.2)], 202, 0.6, 2300)
# Разломы: низкие шаги пианино, сверху холодный свист струн.
score("m_rifts", 64, LAMENT, 60, 0.96, [harp(felt, 0.22, (0, None, 1, None, 2, None, 1, None), 0.5, -12), hold(deep_bow, 0.08, (0,), -12, 16), melody(soft_bow, 0.22, FIRST, 12, side=0.35), hold(choir, 0.06, (1, 2), 0, 32),
    melody(felt, 0.42, AGAIN, 0, only=(0, 23), side=-0.2)], 203, 0.65, 2200)
# Живые пещеры: стеклянные капли и далёкий хор.
score("m_caves", 72, VERSE, 64, 0.84, [harp(glass, 0.14, (0, 2, 4, 3, 5, 4, 2, 3), 0.5, 12, 0, rest=0.25), hold(choir, 0.09, (0, 2), 0, 8), melody(glass, 0.36, FIRST, 12, side=0.15), hold(deep_bow, 0.06, (0,), -12, 16),
    melody(choir, 0.2, AGAIN, 0)], 204, 0.7, 3200)
# Пояс жизни: струнные, самая тёплая из всех и самая печальная.
score("m_life", 72, VERSE, 65, 0.98, [hold(soft_bow, 0.06, (0, 1, 2, 4), 0), hold(deep_bow, 0.09, (0,), -12, 8), melody(felt, 0.5, FIRST), harp(felt, 0.16, (0, 2, 3, 4, 5, 4, 3, 2), 0.5, 0, 24), melody(bowed, 0.3, AGAIN, side=-0.15),
    melody(choir, 0.1, AGAIN, 12, side=0.3)], 205, 0.6, 2800)
# Сердце: хор внизу и удары, будто кто-то спит.
score("m_heart", 60, LAMENT, 61, 1.16, [hold(choir, 0.11, (0, 2), -12), hold(deep_bow, 0.07, (0,), -12), melody(soft_bow, 0.27, FIRST, side=0.2), harp(felt, 0.26, (0, None, None, None, None, None, 0, None), 0.5, -24), melody(glass, 0.16, AGAIN, 12, only=(0, 20), side=-0.4)], 206, 0.75, 1900)
# Рубикон: от темы осталось только пианино.
score("m_rubicon", 64, VERSE, 67, 1.14, [melody(felt, 0.55, FIRST), melody(felt, 0.45, AGAIN, -12, only=(0, 23)), harp(felt, 0.16, (0, None, None, None, None, None, None, None), 0.5, -12), hold(soft_bow, 0.05, (2,), 0, 32)], 207, 0.8, 2200)
# Карман: та же тема, но в мажоре.
WARM = [(0, 4, 7), (-5, -1, 2, 7), (-3, 0, 4), (-7, -3, 0, 4), (0, 4, 7), (-5, -1, 2, 7), (-7, -3, 0, 4), (0, 4, 7, 14)]
HOPE = [(0, 7, 3), (3, 4, 1), (4, 2, 3), (7, 7, 1), (8, 4, 2), (10, 0, 2), (12, 0, 4), (16, 7, 3), (19, 9, 1), (20, 11, 2), (22, 7, 2), (24, 9, 2), (26, 5, 1), (27, 4, 1), (28, 4, 4)]
score("m_lake", 72, WARM, 65, 1.0, [hold(soft_bow, 0.06, (0, 1, 2), 0, 8), harp(felt, 0.18, (0, 2, 3, 4, 5, 4, 3, 2), 0.5), melody(felt, 0.5, FIRST, notes=HOPE), melody(bowed, 0.28, AGAIN, notes=HOPE, side=-0.2), hold(deep_bow, 0.08, (0,), -12, 16), hold(choir, 0.05, (1, 2), 12, 32)], 208, 0.65, 3000)


def save(name):
    make, volume = SOUNDS[name]
    wave = np.asarray(make(), dtype=np.float64)
    if not name.startswith("m_"): # музыку не трогаем, у остального убираем резкий верх и щелчок в начале
        wave = band(wave, None, 3600, 1)
        if name not in ROUND:
            wave[:160] *= np.linspace(0, 1, 160)
    ears = 1 if wave.ndim == 1 else 2
    if name not in ROUND and ears == 1:
        loud = np.flatnonzero(np.abs(wave) > np.abs(wave).max() * 0.002)
        wave = wave[: loud[-1] + 1]
        fade = min(len(wave), int(0.05 * RATE))
        wave[-fade:] *= np.linspace(1, 0, fade)
    wave = (wave / np.abs(wave).max() * volume * 32767).astype("<i2")
    path = os.path.join(OUT, name + ".ogg")
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-f", "s16le", "-ar", str(RATE), "-ac", str(ears), "-i", "-",
        "-c:a", "libvorbis", "-q:a", "4" if ears == 1 else "3", path], input=wave.tobytes(), check=True)
    level = np.sqrt(np.mean((wave / 32767) ** 2))
    print(f"{name:10} {len(wave) / RATE:5.1f} с  средняя громкость {20 * np.log10(level + 1e-9):6.1f} дБ")


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    for name in sys.argv[1:] or SOUNDS:
        save(name)
