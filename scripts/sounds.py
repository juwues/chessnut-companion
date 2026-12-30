#!/usr/bin/env python3
"""Erzeugt die Klänge der App in App/Sounds (Spezifikation P21).

Alles ist selbst gemacht: Die Figur auf Holz ist gerechnet, die Melodien stehen unten als Noten und werden mit den
Instrumenten aus FluidR3 GM (MIT, siehe THIRD_PARTY.md) gespielt. Gleiche Eingaben ergeben wieder dieselben Klänge.

Braucht numpy, scipy und unter Debian: apt-get install fluidsynth fluid-soundfont-gm
Aufruf: python3 scripts/sounds.py
"""
import struct
import subprocess
import tempfile
from pathlib import Path

import numpy as np
from scipy.io import wavfile
from scipy.signal import butter, sosfilt

RATE = 44100
SOUNDFONT = "/usr/share/sounds/sf2/FluidR3_GM.sf2"
TARGET = Path(__file__).resolve().parent.parent / "App" / "Sounds"


def save(name, sound, peak):
    wavfile.write(TARGET / f"{name}.wav", RATE, (sound / np.abs(sound).max() * peak * 32767).astype(np.int16))


# --- Figur auf Holz ---


def modes(low, high, count, quality, center, width, seed):
    """Viele eng liegende, schnell verklingende Schwingungen. Wenige lange ergäben einen Ton wie beim Marimba statt eines Stücks Holz."""
    random = np.random.default_rng(seed)
    frequencies = np.geomspace(low, high, count) * (1 + random.uniform(-0.06, 0.06, count))
    levels = np.exp(-0.5 * (np.log2(frequencies / center) / width) ** 2) * random.uniform(0.6, 1, count) * random.choice([-1, 1], count)
    return [(f, quality / (np.pi * f), level) for f, level in zip(frequencies, levels)]


# Unter 300 Hz gibt der Lautsprecher eines iPhones kaum etwas wieder. Der Körper des Klangs liegt deshalb darüber.
BOARD = modes(200, 2400, 16, 20, 760, 0.85, 1)
# Die umfallende Figur trifft mit blankem Holz auf, erst mit dem Rand des Fußes, dann mit dem Kopf. Das klingt heller als der Filz.
FOOT = modes(420, 3600, 14, 24, 1150, 0.8, 4)
HEAD = modes(560, 4600, 14, 22, 1600, 0.8, 5)


def knock(random, resonances, felt, noise, length):
    """`felt`: Dauer des Stoßes in ms. Der Filz unter der Figur macht ihn weich, je länger, desto dumpfer."""
    t = np.arange(length) / RATE
    sound = np.zeros(length)
    detune = 1 + random.uniform(-0.02, 0.02)
    for frequency, decay, level in resonances:
        frequency *= detune * (1 + random.uniform(-0.008, 0.008))
        sound += level * random.uniform(0.88, 1.12) * np.sin(2 * np.pi * frequency * t) * np.exp(-t / decay)
    count = int(RATE * felt / 1000)
    push = np.sin(np.pi * np.arange(count) / count) ** 2
    sound = np.convolve(sound, push / push.sum())[:length]
    low, high, decay, level = noise
    rustle = sosfilt(butter(2, [low, high], "band", fs=RATE, output="sos"), random.standard_normal(length))
    return sound + level * rustle * np.exp(-t / (decay / 1000)) * np.minimum(1, t / 0.0012)


def mix(seconds, *hits):
    sound = np.zeros(int(seconds * RATE))
    for start, level, hit in hits:
        first = int(start * RATE)
        count = min(len(hit), len(sound) - first)
        sound[first:first + count] += level * hit[:count]
    return sound


def soften(sound, cutoff):
    sound = sosfilt(butter(2, cutoff, "low", fs=RATE, output="sos"), sound)
    sound = sosfilt(butter(2, 90, "high", fs=RATE, output="sos"), sound)
    fade = int(0.02 * RATE)
    sound[-fade:] *= np.linspace(1, 0, fade)
    return sound


def landing(random):
    """Die Figur setzt auf und kippelt einmal kaum hörbar nach."""
    hit = knock(random, BOARD, 1.5, (350, 1500, 6, 0.5), int(0.24 * RATE))
    hit /= np.abs(hit).max()
    return mix(0.26, (0.002, 1, hit), (0.046 + random.uniform(-0.006, 0.006), 0.13, hit))


def toppling(random, bounces):
    """Eine Figur kippt um und klappert aus: jeder Aufprall früher und leiser als der davor."""
    hits = []
    for index, (start, level) in enumerate(bounces):
        hit = knock(random, HEAD if index % 2 else FOOT, 0.8, (700, 3200, 4, 0.35), int(0.12 * RATE))
        hits.append((start * random.uniform(0.96, 1.04), level, hit / np.abs(hit).max()))
    return mix(bounces[-1][0] + 0.2, *hits)


# Beginn in Sekunden nach dem ersten Aufprall und Lautstärke.
FALL = [(0, 1), (0.085, 0.55), (0.14, 0.32), (0.178, 0.19), (0.205, 0.11)]


def pieces():
    for take in range(3):
        save(f"move-{take + 1}", soften(landing(np.random.default_rng(take)), 2000), 0.42)
    for take in range(3):
        random = np.random.default_rng(50 + take)
        push = toppling(random, [(0, 1)])
        # Erst stoßen die Figuren aneinander, dann steht die eine, und die andere fällt um.
        save(f"capture-{take + 1}", soften(mix(0.62, (0.002, 0.4, push), (0.075, 1, landing(random)), (0.19, 0.8, toppling(random, FALL))), 3600), 0.47)
    random = np.random.default_rng(70)
    save("castle-1", soften(mix(0.46, (0, 1, landing(random)), (0.17, 0.85, landing(random))), 2000), 0.42)


# --- Meldung des Live-Coachs ---


def bubble(low, high, rise, decay, length):
    """Ein Tropfen: Der Ton gleitet schnell nach oben und ist gleich vorbei. Ohne Obertöne klingt er rund statt nach Glocke."""
    t = np.arange(int(length * RATE)) / RATE
    frequency = low + (high - low) * (1 - np.exp(-t / rise))
    phase = 2 * np.pi * np.cumsum(frequency) / RATE
    return (np.sin(phase) + 0.12 * np.sin(2 * phase)) * np.exp(-t / decay) * np.minimum(1, t / 0.004)


def message():
    """Zwei Tropfen wie bei einer Nachricht im Chat, leise genug für den Platz neben dem Brett."""
    save("nudge-1", soften(mix(0.42, (0.002, 0.8, bubble(430, 700, 0.022, 0.050, 0.3)), (0.105, 1, bubble(620, 1050, 0.024, 0.060, 0.3))), 5000), 0.4)


# --- Melodien ---

GLOCKENSPIEL, MARIMBA, TIMPANI, TROMBONE, HORN = 9, 12, 47, 57, 60


def pitch(name):
    return {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}[name[0]] + 12 * (int(name[1]) + 1)


def number(value):
    """Zahl in der Schreibweise von MIDI, sieben Bit je Byte."""
    data = [value & 127]
    while value := value >> 7:
        data.insert(0, value & 127 | 128)
    return bytes(data)


def track(events):
    data, now = b"", 0
    for time, _, event in sorted(events, key=lambda e: e[:2]):
        data += number(time - now) + event
        now = time
    data += number(1500) + b"\xff\x2f\0"
    return b"MTrk" + struct.pack(">I", len(data)) + data


def melody(name, parts, seconds, fade, peak, fades_early=False):
    """`parts`: Instrument, Lautstärke, Platz von links (0) nach rechts (127) und Noten als Beginn, Dauer, Töne, Anschlag. Ein Tick ist 1 ms.

    `fades_early`: wird gleich leiser und verklingt lang, statt erst zu halten und dann abzufallen.
    """
    tracks = [track([(0, 0, b"\xff\x51\x03" + (1_000_000).to_bytes(3, "big"))])]
    for channel, (program, volume, pan, notes) in enumerate(parts):
        control = 0xB0 | channel
        events = [(0, 0, bytes([0xC0 | channel, program])), (0, 0, bytes([control, 7, volume])), (0, 0, bytes([control, 10, pan])), (0, 0, bytes([control, 91, 70]))]
        for start, duration, tones, velocity in notes:
            for tone in tones.split():
                events.append((int(start * 1000) + 20, 2, bytes([0x90 | channel, pitch(tone), velocity])))
                events.append((int((start + duration) * 1000) + 20, 1, bytes([0x80 | channel, pitch(tone), 0])))
        tracks.append(track(events))
    with tempfile.TemporaryDirectory() as folder:
        score, raw = Path(folder) / "score.mid", Path(folder) / "raw.wav"
        score.write_bytes(b"MThd" + struct.pack(">IHHH", 6, 1, len(tracks), 1000) + b"".join(tracks))
        room = {"room-size": 0.55, "damp": 0.35, "width": 0.9, "level": 0.35}
        subprocess.run(["fluidsynth", "-ni", "-q", "-g", "0.6", "-r", str(RATE), *(x for k, v in room.items() for x in ("-o", f"synth.reverb.{k}={v}")),
                        "-F", raw, SOUNDFONT, score], check=True)
        sound = wavfile.read(raw)[1].astype(float) / 32768
    first = max(0, np.argmax(np.abs(sound).max(axis=1) > 0.004) - int(0.004 * RATE))
    sound = sound[first:first + int(seconds * RATE)]
    count = int(fade * RATE)
    x = np.linspace(0, 1, count)
    sound[-count:] *= ((1 - x) ** 2.4 if fades_early else np.cos(np.pi * x) * 0.5 + 0.5)[:, None]
    save(name, sound, peak)


def melodies():
    # Zwei Hörner steigen auf, ein Glockenspiel setzt den Punkt. Die Töne sind länger als das Ausklingen, sonst risse der Schluss ab.
    melody("win-1", [
        (HORN, 112, 52, [(0, 0.17, "G3 C4", 84), (0.19, 0.17, "C4 E4", 88), (0.38, 0.17, "E4 G4", 92), (0.57, 3.2, "G4 C5", 104)]),
        (TROMBONE, 72, 76, [(0.57, 3.2, "C3 G3 E4", 84)]),
        (GLOCKENSPIEL, 64, 70, [(0.60, 2.5, "C6", 70), (0.70, 2.5, "E6", 66), (0.80, 2.5, "G6", 72)]),
        (TIMPANI, 84, 64, [(0.57, 2.0, "C3", 96)]),
    ], 3.8, 2.6, 0.6, fades_early=True)
    # Dieselben letzten beiden Töne, aber nur auf Holz: Der große Klang bleibt dem Sieg.
    melody("solved-1", [(MARIMBA, 112, 60, [(0, 0.2, "G4", 80), (0.12, 0.5, "C5", 92)]), (MARIMBA, 70, 72, [(0.12, 0.5, "E5", 70)])], 0.9, 0.4, 0.4)


if __name__ == "__main__":
    TARGET.mkdir(exist_ok=True)
    pieces()
    message()
    melodies()
