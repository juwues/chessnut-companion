"""Hintergrund der Einführungsbilder und des Films einer Partie in zwei Ebenen: ein weicher Verlauf und ein großer Lichtkegel, der von links oben einfällt.
Das Licht der gerenderten Szenen kommt von derselben Seite. Der Kegel liegt getrennt, damit er auf der Titelkarte einmal aufgehen kann. Farben ändern geht so ohne neues Rendern.
Im Dunklen ist es das Grün der Hauptaktion (`MainTop`, `MainBottom`), zum Licht hin wird es frischer und heller, als es auf einer Fläche der App sein dürfte."""
import pathlib, sys
import numpy as np
from PIL import Image

LIN = lambda h: (np.array([int(h[i:i + 2], 16) for i in (0, 2, 4)]) / 255) ** 2.2
DEEP, MID, FRESH, WARM = map(LIN, ("163A29", "32784F", "6DB57C", "F5EFC0"))
GLOW = np.array((0xD8, 0xF0, 0xB8))
smooth = lambda a, b, x: (lambda t: t * t * (3 - 2 * t))(np.clip((x - a) / (b - a), 0, 1))

def grid(w, h, scale):
    y, x = np.mgrid[0:h * scale, 0:w * scale] / scale
    return x / w, y / w

def ground(w, h, scale=3, fall=0.9, shine=(0.28, 0.62, 0.42)):
    """`fall`: wie schnell es nach rechts dunkler wird. `shine`: ein zweiter, sehr weicher Schein, er trägt Brett und Telefon: Stärke und Mitte."""
    u, v = grid(w, h, scale)
    mix = lambda a, b, t: a + (b - a) * t[..., None]
    d = np.hypot(u * fall, v * 1.25)
    c = mix(FRESH * np.ones(3), MID, smooth(0.0, 0.62, d)); c = mix(c, DEEP, smooth(0.45, 1.25, d))
    c = mix(c, FRESH, shine[0] * np.exp(-(((u - shine[1]) / 0.34) ** 2 + ((v - shine[2]) / 0.26) ** 2)))
    c = c + WARM * (0.22 * np.exp(-(np.hypot(u + 0.1, v + 0.16) / 0.32) ** 2))[..., None]
    out = np.clip(c, 0, 1) ** (1 / 2.2)
    # Feines Korn, sonst zeigt der Verlauf Stufen.
    out += np.random.default_rng(1).normal(0, 0.009, out.shape[:2])[..., None]
    return Image.fromarray((np.clip(out, 0, 1) * 255).astype("uint8"))

def light(w, h, scale=1, aim=0.80):
    """Ein einziger breiter Lichtkegel wie von einer Lampe links oben außerhalb des Bilds. Mehrere Strahlen wirkten wie unter Wasser.
    `aim`: wohin sie zeigt, 0 nach rechts, 1.57 nach unten."""
    u, v = grid(w, h, scale)
    a, r = np.arctan2(v + 0.30, u + 0.22), np.hypot(u + 0.22, v + 0.30)
    # Innen gleichmäßig hell, zu beiden Seiten ein sehr weicher Rand, nach unten verliert sich das Licht.
    side = 1 / (1 + (np.abs(a - aim) / 0.30) ** 4)
    alpha = np.clip(0.62 * side * np.exp(-((r - 0.25) / 0.72) ** 2), 0, 0.8)
    rgba = np.concatenate([np.broadcast_to(GLOW, alpha.shape + (3,)), (alpha * 255)[..., None]], -1)
    return Image.fromarray(np.round(rgba).astype("uint8"), "RGBA")

def film():
    """Hochkant und fertig zusammengesetzt für den Film einer Partie (`FilmCard`). Rechts oben dunkler als in der Einführung, dort steht helle Schrift.
    Hell ist nur die Lampe links oben, ein zweiter Schein lenkte vom Brett ab."""
    whole = ground(360, 450, fall=1.2, shine=(0, 0.5, 0.5)).convert("RGBA")
    whole.alpha_composite(light(360, 450, aim=1.0).resize(whole.size, Image.BICUBIC))
    return whole.convert("RGB")
