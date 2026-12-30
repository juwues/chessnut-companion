"""Hintergrund der Einführungsbilder in zwei Ebenen: ein weicher Verlauf in frischem Grün und ein großer Lichtkegel, der von links oben einfällt.
Das Licht der gerenderten Szenen kommt von derselben Seite. Der Kegel liegt getrennt, damit er auf der Titelkarte einmal aufgehen kann. Farben ändern geht so ohne neues Rendern."""
import pathlib, sys
import numpy as np
from PIL import Image

LIN = lambda h: (np.array([int(h[i:i + 2], 16) for i in (0, 2, 4)]) / 255) ** 2.2
DEEP, MID, FRESH, WARM = map(LIN, ("1C4228", "3A7D42", "6CB85F", "F4F3B4"))
GLOW = np.array((0xCD, 0xF2, 0xA6))
REACH = 440  # Breite, auf die sich der Verlauf bezieht.
smooth = lambda a, b, x: (lambda t: t * t * (3 - 2 * t))(np.clip((x - a) / (b - a), 0, 1))

def grid(w, h, scale):
    y, x = np.mgrid[0:h * scale, 0:w * scale] / scale
    return x / REACH, y / REACH

def ground(w, h, scale=3):
    u, v = grid(w, h, scale)
    mix = lambda a, b, t: a + (b - a) * t[..., None]
    d = np.hypot(u * 0.9, v * 1.25)
    c = mix(FRESH * np.ones(3), MID, smooth(0.0, 0.62, d)); c = mix(c, DEEP, smooth(0.45, 1.25, d))
    # Zweiter, sehr weicher Schein in der Mitte, er trägt Brett und Telefon.
    c = mix(c, FRESH, 0.28 * np.exp(-(((u - 0.62) / 0.34) ** 2 + ((v - 0.42) / 0.26) ** 2)))
    c = c + WARM * (0.22 * np.exp(-(np.hypot(u + 0.1, v + 0.16) / 0.32) ** 2))[..., None]
    out = np.clip(c, 0, 1) ** (1 / 2.2)
    # Feines Korn, sonst zeigt der Verlauf Stufen.
    out += np.random.default_rng(1).normal(0, 0.009, out.shape[:2])[..., None]
    return Image.fromarray((np.clip(out, 0, 1) * 255).astype("uint8"))

def light(w, h, scale=1):
    """Ein einziger breiter Lichtkegel wie von einer Lampe links oben außerhalb des Bilds. Mehrere Strahlen wirkten wie unter Wasser."""
    u, v = grid(w, h, scale)
    a, r = np.arctan2(v + 0.30, u + 0.22), np.hypot(u + 0.22, v + 0.30)
    # Innen gleichmäßig hell, zu beiden Seiten ein sehr weicher Rand, nach unten verliert sich das Licht.
    side = 1 / (1 + (np.abs(a - 0.80) / 0.30) ** 4)
    alpha = np.clip(0.62 * side * np.exp(-((r - 0.25) / 0.72) ** 2), 0, 0.8)
    rgba = np.concatenate([np.broadcast_to(GLOW, alpha.shape + (3,)), (alpha * 255)[..., None]], -1)
    return Image.fromarray(np.round(rgba).astype("uint8"), "RGBA")
