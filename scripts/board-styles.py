#!/usr/bin/env python3
"""Texturen der Brettdesigns aus dem Zusatzpaket, frei berechnet, ohne fremde Bilder.

    pip install numpy scipy pillow
    python3 scripts/board-styles.py [walnut|slate|bog-oak]

Schreibt je Design Spielfläche und Rahmen nach App/Assets.xcassets/BoardStyles. Jedes Feld ist ein eigenes Stück Material.
Licht und Schatten des Rahmens zeichnet die App, denn sie drehen sich beim Drehen des Bretts nicht mit.
"""
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter, map_coordinates

CELL = 192
BOARD = 8 * CELL
# Rand des großen Bretts in der Partie: 14 zu 344 Punkten.
RIM = 14 / 344
ASSETS = Path(__file__).resolve().parent.parent / "App/Assets.xcassets/BoardStyles"


def linear(color):
    color = np.array([int(color[i:i + 2], 16) / 255 for i in (1, 3, 5)])
    return np.where(color <= 0.04045, color / 12.92, ((color + 0.055) / 1.055) ** 2.4)


def srgb(color):
    color = np.clip(color, 0, 1)
    return np.where(color <= 0.0031308, color * 12.92, 1.055 * color ** (1 / 2.4) - 0.055)


def noise(rng, h, w, fy, fx):
    """Glattes Rauschen mit fy mal fx Schwingungen über die Fläche."""
    grid = rng.standard_normal((int(np.ceil(fy)) + 4, int(np.ceil(fx)) + 4))
    y = np.linspace(1, 1 + fy, h) + rng.random()
    x = np.linspace(1, 1 + fx, w) + rng.random()
    return map_coordinates(grid, np.meshgrid(y, x, indexing="ij"), order=3, mode="reflect")


def layered(rng, h, w, fy, fx, octaves=5, gain=0.5):
    total, power, weight = 0, 0, 1
    for i in range(octaves):
        total = total + weight * noise(rng, h, w, fy * 2 ** i, fx * 2 ** i)
        power += weight * weight
        weight *= gain
    return total / np.sqrt(power)


def normalized(a):
    return (a - a.mean()) / a.std()


def wood(rng, h, w, rings, figure=1.0, pores=1.0, fibre=1.0):
    """Schnitt durch einen Stamm, Maserung senkrecht. Liefert Ton (dunkel bis hell), Poren und Höhe."""
    v, u = h / CELL, w / CELL
    y, x = np.linspace(0, v, h)[:, None], np.linspace(0, u, w)[None, :]
    # Abstand zum Kern: Ein flacher Schnitt ergibt Fladern, ein seitlicher gerade Streifen.
    center, depth = rng.uniform(-1.6, 2.6), rng.uniform(0.35, 1.1)
    tilt, lean = rng.uniform(-0.10, 0.10), rng.uniform(-0.05, 0.05)
    across = (x - center + lean * (y - v / 2) + 0.05 * figure * noise(rng, h, w, 0.55 * v, 0.7 * u)
              + 0.007 * figure * noise(rng, h, w, 3 * v, 5 * u))
    down = depth + tilt * (y - v / 2) * 2 + 0.06 * figure * noise(rng, h, w, 0.5 * v, 0.6 * u)
    radius = np.sqrt(across ** 2 + down ** 2)
    # Jahre sind verschieden breit, und Fasern fransen die Ringe aus.
    radius = radius + 0.035 * noise(rng, h, w, 0.25 * v, 3 * u)
    radius = radius * rings + 0.10 * noise(rng, h, w, 2.5 * v, 40 * u)
    phase = radius % 1
    ring = 1 - np.where(phase < 0.80, (phase / 0.80) ** 2.2, np.clip((1 - phase) / 0.20, 0, 1) ** 1.3)
    ring = (ring - 0.62) * (0.55 + 0.45 * np.tanh(noise(rng, h, w, 0.4 * v, 3 * u) + 0.2))
    fibres = 0.55 * layered(rng, h, w, 3 * v, 46 * u, 3, 0.7) + 0.45 * layered(rng, h, w, 1.2 * v, 14 * u, 3, 0.6)
    cloud = layered(rng, h, w, 1.1 * v, 1.6 * u, 3)
    spots = noise(rng, h, w, 7 * v, 92 * u) + 0.35 * noise(rng, h, w, 2 * v, 6 * u)
    pore = np.clip((spots - 1.25) / 0.9, 0, 1) * (0.45 + 0.55 * np.clip(phase * 1.3, 0, 1))
    tone = 0.95 * ring + 0.34 * fibre * fibres + 0.34 * cloud
    return normalized(tone), pore * pores, 0.35 * fibres * fibre - 1.6 * pore * pores


def slate(rng, h, w):
    """Gespaltener Schiefer: ruhige Platten, wenige flache Bruchkanten, feines Korn."""
    v, u = h / CELL, w / CELL
    base = layered(rng, h, w, 0.7 * v, 0.55 * u, 5, 0.42) + 0.10 * layered(rng, h, w, 9 * v, 7 * u, 3, 0.6)
    steps = np.floor(base * 1.15)
    terraces = (steps + np.clip((base * 1.15 - steps - 0.93) / 0.07, 0, 1)) / 1.15 * 0.55 + 0.16 * base
    grain = 0.6 * layered(rng, h, w, 55 * v, 40 * u, 2, 0.7) + 0.4 * layered(rng, h, w, 20 * v, 5 * u, 3, 0.6)
    return terraces, grain, base


def marble(rng, h, w):
    angle = rng.uniform(-0.9, 0.9)
    y, x = np.mgrid[0:h, 0:w] / CELL
    path = (1.5 * (np.cos(angle) * (y - rng.uniform(0.2, 0.8)) + np.sin(angle) * (x - 0.5))
            + 0.42 * layered(rng, h, w, 1.3 * h / CELL, 1.3 * w / CELL))
    strength = layered(rng, h, w, 1.1 * h / CELL, 0.9 * w / CELL, 4)
    veins = np.exp(-np.abs(path) * 9) * np.clip(0.4 + 0.6 * strength, 0, 1)
    veins += 0.45 * np.exp(-np.abs(path - 0.35 - 0.25 * strength) * 22)
    return veins, layered(rng, h, w, 0.8 * h / CELL, 0.8 * w / CELL, 4)


def lit(height, strength):
    """Streiflicht von links oben."""
    gy, gx = np.gradient(height)
    gy, gx = strength * gy, strength * gx
    return ((0.80 + gx * 0.28 + gy * 0.52) / (0.80 * np.sqrt(1 + gx ** 2 + gy ** 2)))[..., None]


def painted(base, tone, amount, hue=(0, 0, 0)):
    tone = (amount * tone)[..., None]
    return linear(base) * np.exp(tone) * np.exp(np.asarray(hue) * tone)


def averaging(image, base):
    """Im Mittel genau die Farbe aus der Gestaltung, damit der Kontrast zu den Figuren stimmt."""
    return image * linear(base) / image.reshape(-1, 3).mean(0)


def wood_square(rng, base, amount, rings, pores, fibre, hue=(0, 0.12, 0.3)):
    tone, pore, height = wood(rng, CELL, CELL, rings, 1.0, pores, fibre)
    color = painted(base, np.clip(tone, -2.6, 2.2), amount, hue) * (1 - 0.50 * pore)[..., None]
    return averaging(color, base) * lit(gaussian_filter(height, 0.7), 0.10) * np.exp(rng.normal(0, 0.055))


def slate_square(rng, base):
    terraces, grain, tone = slate(rng, CELL, CELL)
    color = painted(base, 0.75 * normalized(tone) + 0.55 * grain, 0.10, (0.12, 0.02, -0.12))
    rust = np.clip(noise(rng, CELL, CELL, 1.3, 1.3) - 1.0, 0, 1)[..., None] * 0.10
    color = color * (1 - rust) + rust * linear("#A08A70")
    return averaging(color * lit(gaussian_filter(terraces * 7 + grain * 0.9, 0.8), 0.26), base) * np.exp(rng.normal(0, 0.05))


def marble_square(rng, base):
    veins, cloud = marble(rng, CELL, CELL)
    color = painted(base, 0.35 * cloud, 0.06) * (1 - 0.20 * veins[..., None] * np.array([1, 0.93, 0.86]))
    return averaging(color, base) * np.exp(rng.normal(0, 0.02))


def inlaid(image, strength):
    """Eingelegtes Feld: ringsum eine dunkle Fuge, oben ein heller und unten ein dunkler Grat."""
    y, x = np.arange(CELL)[:, None], np.arange(CELL)[None]
    last = CELL - 1
    distance = np.minimum(np.minimum(y, last - y), np.minimum(x, last - x))
    joint = 1 - 0.42 * strength * np.exp(-(distance / 1.3) ** 2)

    def ridge(offset):
        return np.exp(-(offset / 1.6) ** 2) * strength

    bright = 0.16 * ridge(y - 3) + 0.07 * ridge(x - 3)
    dark = 0.14 * ridge(last - 3 - y) + 0.07 * ridge(last - 3 - x)
    return image * (joint + bright - dark)[..., None]


def board(light, dark, seed, strength=1.0):
    image = np.zeros((BOARD, BOARD, 3))
    for y in range(8):
        for x in range(8):
            square = (light if (x + y) % 2 == 0 else dark)(np.random.default_rng(seed * 1000 + y * 8 + x))
            image[y * CELL:(y + 1) * CELL, x * CELL:(x + 1) * CELL] = inlaid(square, strength)
    return image


def frame(bar, seed):
    """Vier Leisten auf Gehrung, die Maserung läuft mit der Leiste."""
    size = round(BOARD * (1 + 2 * RIM))
    # Breiter als nötig: Kleine Bretter haben im Verhältnis mehr Rand, am meisten die Kacheln zur Wahl.
    width = round(BOARD * RIM * 4)
    y, x = np.mgrid[0:size, 0:size]
    sides = np.stack([y, size - 1 - x, size - 1 - y, x])
    nearest = np.argmin(sides, 0)
    image = np.zeros((size, size, 3))
    for i in range(4):
        piece = bar(np.random.default_rng(seed + i), size, width)
        layer = np.zeros_like(image)
        if i == 0:
            layer[:width] = piece.transpose(1, 0, 2)
        elif i == 1:
            layer[:, size - width:] = piece
        elif i == 2:
            layer[size - width:] = piece.transpose(1, 0, 2)
        else:
            layer[:, :width] = piece
        image = np.where((nearest == i)[..., None], layer, image)
    order = np.sort(sides, 0)
    return image * (1 - 0.35 * np.exp(-((order[1] - order[0]) / 1.6) ** 2))[..., None]


def wood_bar(base, rings, figure, amount, hue, pores):
    def bar(rng, h, w):
        tone, pore, height = wood(rng, h, w, rings, figure)
        color = painted(base, np.clip(tone, -2.4, 2.2), amount, hue) * (1 - pores * pore)[..., None]
        return color * lit(gaussian_filter(height, 0.7), 0.11)
    return bar


def slate_bar(base):
    def bar(rng, h, w):
        terraces, grain, tone = slate(rng, h, w)
        color = painted(base, 0.5 * normalized(tone) + 0.5 * grain, 0.12)
        return color * lit(gaussian_filter(terraces * 9 + grain * 0.5, 0.9) * 2.6, 0.11)
    return bar


STYLES = {
    "walnut": lambda: (
        board(lambda r: wood_square(r, "#E9DBC3", 0.05, 13, 0.25, 0.8), lambda r: wood_square(r, "#A67B58", 0.19, 10, 0.8, 1.0), 11),
        frame(wood_bar("#5A3C28", 5, 0.5, 0.24, (0, 0.1, 0.25), 0.4), 21)),
    "slate": lambda: (
        board(lambda r: marble_square(r, "#E3E6E8"), lambda r: slate_square(r, "#808F9C"), 12, 0.9),
        frame(slate_bar("#49535C"), 22)),
    "bog-oak": lambda: (
        board(lambda r: wood_square(r, "#D9D4CA", 0.05, 14, 0.3, 0.8, (0, 0.05, 0.12)),
              lambda r: wood_square(r, "#8A827A", 0.17, 11, 0.9, 1.1, (0, 0.04, 0.1)), 13),
        frame(wood_bar("#34302D", 9, 0.4, 0.30, (0, -0.05, -0.12), 0.3), 23)),
}


def save(image, name):
    folder = ASSETS / f"{name}.imageset"
    folder.mkdir(parents=True, exist_ok=True)
    # Etwas Rauschen gegen Stufen in den glatten Flächen.
    pixels = srgb(image) * 255 + np.random.default_rng(1).uniform(-0.5, 0.5, image.shape)
    Image.fromarray(np.clip(pixels, 0, 255).astype("uint8")).save(folder / f"{name}.jpg", quality=90)
    contents = {"images": [{"filename": f"{name}.jpg", "idiom": "universal"}], "info": {"author": "xcode", "version": 1}}
    (folder / "Contents.json").write_text(json.dumps(contents, indent=2) + "\n")


if __name__ == "__main__":
    ASSETS.mkdir(parents=True, exist_ok=True)
    (ASSETS / "Contents.json").write_text(json.dumps({"info": {"author": "xcode", "version": 1}}, indent=2) + "\n")
    for style in sys.argv[1:] or STYLES:
        surface, rim = STYLES[style]()
        save(surface, f"board-{style}")
        save(rim, f"frame-{style}")
