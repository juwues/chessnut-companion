#!/usr/bin/env python3
"""Rendert die Figur des Coachs als bewegte 3D-Figur für `CoachFigure`.

Aufruf: pip install bpy numpy pillow pillow-heif scikit-image && scripts/coach-figure.py
Rund eine Stunde auf vier Kernen. Mit `--preview bild.png` entstehen nur die Mienen und das Blinzeln nebeneinander, zum Ansehen,
mit `--film concerned` nur dieser eine Film, mit `--sheet water bild.png` jedes zweite seiner Bilder klein und grob auf einem Blatt.

Jede Miene ist eine Haltung (`Pose`) desselben Modells. Alle Filme beginnen beim selben Bild mit geschlossenen Augen: So führt der
Weg von jeder Miene in jede andere über ein Blinzeln, und ein Film je Miene genügt. `glance` lässt beim Überlegen den Blick wandern.

Dazu kommen kleine Szenen (`SCENES`) für die eigene Seite von Jess: Regungen, die von selbst kommen, und Überraschungen beim Antippen.
Sie beginnen und enden in der ruhigen Miene. Welche Bilder darin stehen bleiben oder sich wiederholen, steht in `CoachScene`.
"""
import math
import multiprocessing
import pathlib
import sys
import tempfile
from dataclasses import dataclass, fields, replace

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFilter

TARGET = pathlib.Path(__file__).parent.parent / "App/Jess"
WIDTH, HEIGHT = 288, 346  # Der Kreis ist so breit wie das Bild, darüber ist Platz für die Ohren. Steht auch in `CoachFilm`.
FRAMES = {"calm": 14, "thinking": 14, "pleased": 14, "concerned": 14, "surprised": 14, "glance": 9}  # 30 Bilder je Sekunde
COLUMNS = 14  # So viele Bilder stehen in einer Zeile. Breiter als 8192 Punkte liest nicht jedes iPhone. Steht auch in `CoachFilm`.
STEP = 0.01  # Feinheit des Netzes, der Kopf ist rund eine Einheit groß


@dataclass(frozen=True)
class Pose:
    """Haltung und Miene. Winkel in Grad, Längen in Einheiten des Modells."""
    pitch: float = 0  # Kopf heben
    roll: float = 0  # Kopf neigen
    yaw: float = 0  # Kopf drehen
    ear: float = 0  # Ohren anlegen
    lid: float = 0.098  # Höhe des Oberlids über der Mitte des Auges
    lid_tilt: float = 0
    shut: float = 0  # 0 Auge offen, 1 nur noch ein Bogen
    arc: float = -0.04  # Wölbung dieses Bogens, nach oben lacht er
    eye: float = 0.09
    gaze_x: float = 0
    gaze_y: float = 0
    brow: float = 0.03
    brow_tilt: float = 0.08  # Außen tiefer. Fallen die Brauen innen ab, wirkt Jess böse.
    mouth: float = 0  # Höhe des Mundwinkels vorn
    smile: float = 0.031  # Um so viel steigt der Mund nach hinten an
    open: float = 0  # 1 ist ein rundes O
    flare: float = 0  # Geblähte Nüstern

    def toward(self, other, amount):
        return Pose(*(a + (b - a) * amount for a, b in ((getattr(self, f.name), getattr(other, f.name)) for f in fields(self))))


MOODS = {
    "calm": Pose(),
    "thinking": Pose(pitch=5, roll=-6, ear=4, lid=0.126, gaze_x=0.02, gaze_y=0.03, brow=0.045, brow_tilt=0.176, mouth=0.035, smile=-0.1),
    "pleased": Pose(pitch=6, ear=-6, shut=1, arc=0.076, brow=0.045, brow_tilt=0.064, smile=0.061),
    "concerned": Pose(pitch=-6, ear=-24, lid=0.081, lid_tilt=0.4, brow=0.045, brow_tilt=0.416, mouth=0.055, smile=-0.2),
    "surprised": Pose(pitch=5, ear=8, lid=0.148, eye=0.097, gaze_y=0.012, brow=0.085, brow_tilt=0.096, smile=0, open=1),
}
CLOSED = Pose(pitch=-2, shut=1, brow=0, brow_tilt=0.064, smile=0.02)
GLANCE = replace(MOODS["thinking"], yaw=9, roll=-3, pitch=3, gaze_x=-0.025, gaze_y=0.02)


def spring(t):
    """Feder mit leichtem Überschwingen, t von 0 bis 1."""
    return 1 - math.exp(-6.2 * t) * (math.cos(7.2 * t) + 6.2 / 7.2 * math.sin(7.2 * t)) if t < 1 else 1


def pose(film, frame):
    t = frame / (FRAMES[film] - 1)
    if film == "glance":
        return MOODS["thinking"].toward(GLANCE, t * t * (3 - 2 * t))
    mood = MOODS[film]
    result = CLOSED.toward(mood, spring(t))
    # Die Augen gehen schneller auf, als der Kopf in seine Haltung findet, und schwingen nicht über.
    lids = 1 - (1 - min(t / 0.42, 1)) ** 2
    return replace(result, **{name: getattr(CLOSED.toward(mood, lids), name) for name in ("lid", "lid_tilt", "shut", "arc", "eye")},
                   open=max(result.open, 0))


# Kleine Szenen. Zeit in Bildern: Bei 0 und nach dem letzten Bild steht die Figur ruhig da, diese beiden sind nicht im Film.

CALM = MOODS["calm"]


def smoothstep(t):
    return t * t * (3 - 2 * t)


def track(t, *keys, ease=smoothstep):
    """Wert zur Zeit t zwischen den Stützstellen (Bild, Wert), für Zahlen, Tupel und Haltungen."""
    if t <= keys[0][0]:
        return keys[0][1]
    for (start, a), (end, b) in zip(keys, keys[1:]):
        if t < end:
            share = ease((t - start) / (end - start))
            if isinstance(a, Pose):
                return a.toward(b, share)
            return tuple(x + (y - x) * share for x, y in zip(a, b)) if isinstance(a, tuple) else a + (b - a) * share
    return keys[-1][1]


def look(t):
    """Sieht erst zu dir, dann in die Ferne."""
    near = replace(CALM, yaw=-17, roll=-5, pitch=1, gaze_x=0.02, brow=0.05)
    far = replace(CALM, yaw=13, roll=2, pitch=8, gaze_x=0.02, gaze_y=0.025, brow=0.045)
    return track(t, (0, CALM), (9, near), (20, far), (30, CALM)), []


def wink(t):
    """Nur ein Auge ist zu sehen. Erst der schräge Kopf und das Lächeln machen aus dem Blinzeln ein Zwinkern."""
    return track(t, (0, CALM), (7, replace(CALM, roll=-9, yaw=-7, pitch=2, shut=1, arc=0.05, brow=0.005, brow_tilt=0.02, smile=0.064))), []


def brows(t):
    return track(t, (0, CALM), (5, replace(CALM, brow=0.125, brow_tilt=0.02, pitch=3, lid=0.14, smile=0.053))), []


def puffs(t, start, strength, motion):
    """Atem aus den Nüstern: kleine Wolken aus Kugeln, die wachsen, nach vorn davonziehen und wieder schrumpfen.

    `motion` ist die Haltung zu jeder Zeit: Eine Wolke beginnt, wo die Nüstern gerade sind, und zieht dann ohne den Kopf weiter."""
    result = []
    for delay, size, rise in ((0, 0.8, 0), (3, 1, 0.05), (6, 0.7, -0.04)):
        age = (t - start - delay) / 11
        if 0 < age < 1:
            way, size = 1 - (1 - age) ** 2, math.sin(math.pi * age ** 0.7) * size * strength
            if size > 0.25:  # Kleinere sähen aus wie Krümel.
                result.append(("puff", motion(start + delay), (0.08 + 0.3 * way, -0.04 - 0.2 * way + rise * age), size))
    return result


def breath(t):
    """Holt Luft und schnauft einmal zufrieden aus."""
    full = replace(CALM, pitch=6, flare=0.5, lid=0.07, brow=0.045)
    out = replace(CALM, pitch=-5, flare=1, lid=0.05, brow=0.01, ear=-6)
    motion = lambda t: track(t, (0, CALM), (9, full), (14, out), (19, out), (28, CALM))
    return motion(t), puffs(t, 11, 0.75, motion)


def snort(t):
    """Prustet los und schüttelt den Kopf."""
    full = replace(CALM, pitch=13, flare=0.7, lid=0.05, brow=0.06, ear=8, smile=0)
    out = replace(CALM, pitch=-9, flare=1.2, shut=1, arc=-0.05, brow=0, ear=-24, smile=0.015)

    def motion(t):
        result = track(t, (0, CALM), (9, full), (13, out), (27, replace(out, pitch=-3)), (36, CALM))
        shake = track(t, (11, 0.0), (14, 1.0), (23, 1.0), (30, 0.0))
        return replace(result, yaw=result.yaw + 12 * shake * math.sin((t - 12) * 0.7), roll=result.roll + 5 * shake * math.sin((t - 13) * 0.7),
                       ear=result.ear + 14 * shake * math.sin((t - 15) * 0.7), open=0.22 * shake)

    return motion(t), puffs(t, 12, 1.25, motion) + puffs(t, 19, 1.0, motion)


# Was hereinfliegt, kommt durch den rechten Rand des Kreises, dort schneidet ihn die App ab. So steht nie etwas über dem Text daneben.
BITE = -18  # So tief neigt sich der Kopf zum Bauern.
OUTSIDE = (0, 1.05, 0.1)  # Weg vom Platz bis hinter den Rand, dazu ein Bogen nach oben


def flight(share, reach=1.0, drop=0.0):
    """Lage auf dem Weg herein, 0 draußen, 1 am Platz."""
    x, y, z = (a * reach * (1 - share) for a in OUTSIDE)
    return x, y, z - drop * (1 - share) + 0.18 * math.sin(math.pi * min(share, 1))


def landing(t):
    """Kommt schnell an und federt ein wenig nach."""
    return 0 if t <= 0 else 1 if t >= 1 else 1 - (1 - t) ** 3 * math.cos(4.2 * t)


def leaving(t):
    return 1 - min(max(t, 0), 1) ** 2.2


def water(t):
    """Ein Glas Wasser kommt geflogen, der Coach trinkt es durch den Strohhalm leer, und es fliegt wieder hinaus."""
    seen = replace(CALM, pitch=-3, brow=0.075, lid=0.13, gaze_y=-0.01, ear=8)
    sip = replace(CALM, pitch=-9, open=0.22, lid=0.06, brow=0.05, smile=0, ear=-4)
    joy = replace(MOODS["pleased"], pitch=8)
    result = track(t, (0, CALM), (3, CALM), (10, seen), (15, seen), (21, sip), (51, sip), (58, joy), (63, joy), (72, CALM))
    if 21 <= t <= 51:  # Schlucke
        result = replace(result, pitch=result.pitch + 1.2 * math.sin((t - 21) * math.pi / 5), ear=result.ear + 5 * math.sin((t - 21) * math.pi / 5))
    way = landing(t / 13) if t < 52 else leaving((t - 55) / 11)
    return result, [("glass", flight(way), 16 * (1 - way), track(t, (22, 0.86), (51, 0.0), ease=lambda x: x))]


def pawn(t):
    """Ein Bauer kommt herein. Der Coach schaut weg, knabbert daran, merkt, dass du zusiehst, und stellt ihn mit Bissspur zurück."""
    seen = replace(CALM, pitch=-7, brow=0.06, lid=0.12, gaze_y=-0.02)
    innocent = replace(CALM, pitch=5, yaw=10, lid=0.126, gaze_y=0.03, brow=0.09, smile=0)
    ready = replace(CALM, pitch=-4, open=1, lid=0.1, brow=0.05)
    bite = replace(CALM, pitch=BITE, open=0.55, lid=0.06, brow=0.03)
    chew = replace(CALM, pitch=1, open=0.12, shut=1, arc=0.05, brow=0.04, smile=0.015)
    caught = replace(MOODS["surprised"], pitch=1, yaw=-13, open=0.12, ear=14)
    back = replace(caught, pitch=BITE, yaw=0, open=0.55)
    sorry = replace(MOODS["concerned"], pitch=-2, yaw=-10, smile=-0.05, lid=0.11, ear=-18)
    result = track(t, (0, CALM), (3, CALM), (10, seen), (14, seen), (21, innocent), (25, innocent), (30, ready), (34, bite), (40, chew), (52, chew),
                   (56, caught), (60, caught), (66, back), (71, sorry), (78, sorry), (87, CALM))
    if 40 <= t <= 52:  # Zwei Bisse, danach steht wieder das erste Bild da, so lassen sie sich wiederholen.
        chewing = math.sin((t - 40) * math.pi / 6)
        result = replace(result, pitch=result.pitch + 2.5 * chewing, open=0.12 + 0.1 * chewing)
    way = landing(t / 12) if t < 60 else leaving((t - 74) / 9)
    held = 34 <= t <= 66
    return result, [("pawn", flight(way), 20 * (1 - way), held, t > 34)]


def shades(t):
    """Eine Sonnenbrille setzt sich auf, der Coach hebt lässig die Braue."""
    waits = replace(CALM, pitch=2, brow=0.07)
    hit = replace(CALM, pitch=8, brow=0.05)
    cool = replace(CALM, pitch=9, roll=-7, yaw=-9, brow=0.02, brow_tilt=0, smile=0.068)
    nod = replace(cool, pitch=2, brow=0.12)
    off = replace(CALM, pitch=-6, brow=0.03)
    result = track(t, (0, CALM), (5, waits), (10, waits), (13, hit), (20, cool), (25, nod), (30, cool), (34, off), (37, replace(CALM, pitch=9)), (45, CALM))
    way = min(landing((t - 5) / 13), 1) if t < 30 else leaving((t - 34) / 9)
    return result, [("shades", flight(way, reach=1.65, drop=0.8), 25 * (1 - way))]


# Szene und Zahl ihrer Bilder
SCENES = {"look": (look, 29), "wink": (wink, 7), "brows": (brows, 5), "breath": (breath, 27),
          "snort": (snort, 35), "water": (water, 71), "pawn": (pawn, 86), "shades": (shades, 44)}
FRAMES |= {name: count for name, (_, count) in SCENES.items()}


def moment(film, frame):
    """Haltung und Dinge in einem Bild."""
    return SCENES[film][0](frame + 1) if film in SCENES else (pose(film, frame), [])


# Form: Abstandsfelder, mit gefasten Kanten verschnitten. Quer x, nach vorn y, nach oben z. Die Umrisse sind Punkte (y, z) in der
# Seitenansicht: ein Springer aus einem Block, mit wenigen geraden Schnitten.

NECK = np.array([0, -0.12, -0.45], np.float32)
BACK = [(-0.66, -1.5), (-0.62, -1.12), (-0.575, -0.8), (-0.545, -0.55), (-0.47, -0.08), (-0.31, 0.3), (-0.1, 0.58), (0.14, 0.6)]
MUZZLE = [(0.69, 0), (0.64, -0.3), (0.52, -0.41), (0.1, -0.28)]
MUZZLE_OPEN = [(0.69, 0.01), (0.61, -0.37), (0.49, -0.48), (0.1, -0.29)]
CHEST = [(0.03, -0.43), (0.36, -0.95), (0.38, -1.5)]
# Die Mähne endet spitz am Hals, wie beim echten Pferd. Liefe sie unten aus dem Bild, sähe der ganze Körper behaart aus.
MANE = [(0.07, 0.74), (-0.17, 0.7), (-0.4, 0.4), (-0.58, -0.02), (-0.665, -0.42), (-0.655, -0.66), (-0.585, -0.93)]
MANE_INSIDE = [(-0.5, -0.72), (-0.4, -0.44), (-0.31, -0.1), (-0.18, 0.17), (-0.02, 0.38), (0.08, 0.6)]
MANE_FLOW = [(-0.04, 0.87)] + MANE[1:4] + [(-0.67, -0.5), (-0.67, -1.5)]  # Daran laufen die Kerben entlang und oben gerade hinaus, statt am Scheitel abzuknicken.
FRINGE = [(-0.03, 0.6), (-0.01, 0.735), (0.13, 0.735), (0.45, 0.4), (0.4, 0.335), (0.3, 0.42), (0.13, 0.56)]
BROW = [(-0.106, -0.038), (-0.092, 0), (-0.028, 0.026), (0.046, 0.026), (0.101, -0.004), (0.092, -0.03), (0.028, -0.004), (-0.028, -0.007)]
# Breite, Tiefe von und bis, Höhe: Das Ohr läuft zu und ist oben gerade abgeschnitten.
EAR = [(0.06, -0.06, 0.07, -0.05, -0.05), (0.078, -0.09, 0.085, 0.1, 0.09), (0.045, -0.06, 0, 0.335, 0.3)]
EAR_PLACE = np.array([0.215, 0, 0.6], np.float32)  # Näher beieinander sähe der Coach aus wie ein Einhorn, mit längeren Ohren wie ein Hase.
EYE_PLACE, BROW_PLACE, NOSTRIL = (0.11, 0.15), (0.115, 0.335), (0.565, -0.01)
MOUTH, MOUTH_ANGLE, MOUTH_SIZE = (0.62, -0.235), math.radians(35), 0.95
# Farbe nach der Höhe, als käme das Licht von oben. Nach unten wird das Elfenbein nur schattiger: gleicher Farbton, nicht satter.
IVORY = [(-1.2, "D1C7B5"), (-0.65, "E5DDCA"), (-0.05, "F7EED9"), (0.6, "FFF8EB")]
GREEN = [(-1.1, "17603F"), (-0.3, "1F8558"), (0.7, "2AA870")]


def vec(*values):
    return np.array(values, np.float32)


def merge(a, b, k):
    h = np.maximum(k - np.abs(a - b), 0) / k
    return np.minimum(a, b) - h * h * k / 4


def cut(a, b, k):
    return -merge(-a, -b, k)


def smooth(x, a, b):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def turn(pitch, side, yaw):
    from mathutils import Euler
    return np.array(Euler((math.radians(pitch), math.radians(side), math.radians(yaw)), "XYZ").to_matrix(), np.float32)


def unbent(p, pose):
    """Dreht die Punkte in die gerade Haltung zurück. Der Fuß steht fest, dazwischen gibt der Hals nach."""
    share = smooth(p[..., 2], -1.0, -0.35)[..., None]
    return p * (1 - share) + ((p - NECK) @ turn(pose.pitch, pose.roll, pose.yaw) + NECK) * share


def outline(u, v, points):
    """Abstand zu einem Vieleck, innen negativ."""
    nearest, sign = np.full(u.shape, 1e9, np.float32), np.ones(u.shape, np.float32)
    for (au, av), (bu, bv) in zip(points, points[-1:] + points[:-1]):
        eu, ev, wu, wv = bu - au, bv - av, u - au, v - av
        t = np.clip((wu * eu + wv * ev) / (eu * eu + ev * ev), 0, 1)
        nearest = np.minimum(nearest, (wu - eu * t) ** 2 + (wv - ev * t) ** 2)
        above, below, left = v >= av, v < bv, eu * wv > ev * wu
        sign = np.where((above & below & left) | ~(above | below | left), -sign, sign)
    return sign * np.sqrt(nearest)


def to_line(u, v, points):
    """Abstand zu einem Linienzug."""
    nearest = np.full(u.shape, 1e9, np.float32)
    for (au, av), (bu, bv) in zip(points, points[1:]):
        eu, ev = bu - au, bv - av
        t = np.clip(((u - au) * eu + (v - av) * ev) / (eu * eu + ev * ev), 0, 1)
        nearest = np.minimum(nearest, np.hypot(u - au - eu * t, v - av - ev * t))
    return nearest


def slope(y, z, place, angle, value, fall):
    """Ebene, die an `place` den Wert `value` hat und in Richtung `angle` steigt oder fällt."""
    return value + fall * ((y - place[0]) * math.cos(math.radians(angle)) + (z - place[1]) * math.sin(math.radians(angle)))


def slab(side, x, half, bevel, k=0.018):
    """Platte aus einem Umriss, mit gefaster Kante."""
    edge = np.abs(x) - half
    return cut(cut(side, edge, k), (side + edge + bevel) * 0.7071, k)


def thickness(y, z):
    """Halbe Breite: der Hals gleichmäßig, der Kopf zu Maul und Scheitel schmaler."""
    face = np.minimum(slope(y, z, (0.1, 0.1), -48, 0.265, -0.15), slope(y, z, (0.05, 0.42), 60, 0.25, -0.28))
    in_face = smooth(y * 0.75 + z * 0.66, -0.28, -0.14)
    return np.clip(slope(y, z, (0, -0.5), 90, 0.25, -0.04) * (1 - in_face) + face * in_face, 0.1, 0.272)


def within(p, half, back, front, top, shape):
    """Rechnet nur, wo der Körper sein kann, sonst genügt der Abstand zu seinem Kasten. Das spart zwei Drittel der Zeit."""
    side = np.maximum(np.maximum(np.abs(p[..., 0]) - half, p[..., 2] - top), np.maximum(p[..., 1] - front, back - p[..., 1]))
    close = side < 0.035
    side[close] = shape(p[close])
    return side


def head(p, open=0, flare=0):
    x, y, z = p[..., 0], p[..., 1], p[..., 2]
    muzzle = [(a + (c - a) * open, b + (d - b) * open) for (a, b), (c, d) in zip(MUZZLE, MUZZLE_OPEN)]
    half = thickness(y, z)
    # Ein schräger Tropfen, tiefer als breit: Flach sähe er unter dem Licht von oben aus wie ein Knopf.
    along, across = (y - NOSTRIL[0]) * 0.82 + (z - NOSTRIL[1]) * 0.57, (z - NOSTRIL[1]) * 0.82 - (y - NOSTRIL[0]) * 0.57
    nostril = np.hypot(np.hypot(along * 0.72, across * 1.1), (np.abs(x) - half) * 0.5) - 0.027 - 0.015 * flare
    return cut(slab(outline(y, z, BACK + muzzle + CHEST), x, half, 0.08), -nostril, 0.01)


def mouth(p, pose):
    """Schnitt ins Holz, der sich mit der Miene hebt oder senkt. Offen wächst darin ein Kreis, den das Maul vorn anschneidet.

    Liefert den Schnitt und das dunkle Holz dahinter."""
    y, z = (p[..., 1] - MOUTH[0]) / MOUTH_SIZE, (p[..., 2] - MOUTH[1]) / MOUTH_SIZE
    c, s = math.cos(MOUTH_ANGLE), math.sin(MOUTH_ANGLE)
    y, z = y * c - z * s, y * s + z * c
    back = np.clip(-y / 0.3, 0, 1.2)
    slit = np.abs(z - pose.mouth - pose.smile * back * back) - max(0.24 * pose.open * (1 - pose.open), 0)
    corner = -0.25 + 0.18 * min(pose.open / 0.4, 1) - y  # Der Mundwinkel rückt nach vorn, bis der Kreis ihn verdeckt.
    gap, behind = np.maximum(slit - 0.0153, corner), np.maximum(slit - 0.048, corner + 0.02)
    if pose.open > 0.05:
        circle = np.hypot(y + 0.018, z + 0.014) - 0.103 * pose.open
        gap, behind = np.minimum(gap, circle), np.minimum(behind, circle - 0.03)
    return gap * MOUTH_SIZE, behind * MOUTH_SIZE


def mane(p):
    """Ein Block, dessen Kanten dem Körper folgen, mit zwei Kerben der Länge nach. Der Pony greift über die Stirn, auch er gekerbt."""
    x, y, z = np.abs(p[..., 0]), p[..., 1], p[..., 2]
    inward = to_line(y, z, MANE_FLOW)
    # Wie mit dem Messer: zum Rücken hin steil, zum Gesicht hin flach. Die flache Seite fängt das Licht.
    groove = sum(smooth(np.minimum(1 + (inward - at) / 0.024, 1 - (inward - at) / 0.05), 0, 1) for at in (0.085, 0.17))
    groove = np.maximum(groove - smooth(z, 0.34, 0.62), 0) * 0.042  # Vor dem Ohr hebt sich das Messer: Die Kerbe wird schmal und läuft aus.
    half = 0.267 + 0.055 * smooth(z, -0.93, -0.35)  # Zur Spitze hin flacher, so schmiegt sie sich an den Hals.
    fringe = slab(outline(y, z, FRINGE), x, np.maximum(slope(y, z, (0.1, 0.6), -50, 0.27, -0.2), 0.1), 0.035, 0.012)
    depth = 0.7 * (y - 0.13) + 0.72 * (z - 0.735)  # Unter der Oberseite der Schräge
    notch = np.maximum(np.abs(x - 0.085) - 0.02 + np.maximum(-depth, 0) * 0.25, np.maximum(-0.04 - depth, 0.1 - y))
    return np.minimum(slab(outline(y, z, MANE + MANE_INSIDE), x, half - groove, 0.05, 0.012), cut(fringe, -notch, 0.008))


def ear(q):
    """Zwei gestapelte Stümpfe, als Schnitt ihrer Ebenen."""
    from scipy.spatial import ConvexHull
    corners = np.array([(x, y, z) for half, near, far, low, high in EAR for x in (-half, half) for y, z in ((near, low), (far, high))])
    planes = []
    for plane in ConvexHull(corners).equations:
        if not any(np.allclose(plane, known, atol=1e-3) for known in planes):
            planes.append(plane)
    result = None
    for plane in planes:
        d = q @ plane[:3].astype(np.float32) + np.float32(plane[3])
        result = d if result is None else cut(result, d, 0.016)
    # Vorn flach ausgehöhlt, der Schräge nach.
    back, up = q[..., 1] - 0.062 + 0.42 * (q[..., 2] - 0.15), q[..., 2] - 0.15
    hollow = (np.sqrt((q[..., 0] / 0.042) ** 2 + (back / 0.03) ** 2 + (up / 0.125) ** 2) - 1) * 0.03
    return cut(result, -hollow, 0.012)


def lids(u, pose):
    """Kante des Oberlids und des Unterlids. Schließt sich das Auge, treffen sie sich als Bogen."""
    line = pose.arc * (1 - (u / 0.115) ** 2) - 0.02
    lid, below = pose.lid + pose.lid_tilt * u, -0.2
    # Erst fällt das Oberlid, das Unterlid kommt ihm ganz zuletzt entgegen.
    return lid + (line + 0.024 - lid) * pose.shut, below + (line - 0.024 - below) * pose.shut ** 3


def eye(u, v, pose):
    """Fläche zwischen den Lidern."""
    upper, lower = lids(u, pose)
    steep = np.sqrt(1 + (pose.lid_tilt * (1 - pose.shut) - 2 * pose.arc * u / 0.115 ** 2 * pose.shut) ** 2)
    width, ends = pose.eye + 0.02 * pose.shut, pose.shut ** 6
    side = (np.hypot(u, v / 1.3) - width) * (1 - ends) + (np.abs(u) - 0.112) * ends
    return cut(cut(side, (v - upper) / steep, 0.012), (lower - v) / steep, 0.012)


def round_body(p, points, soft=0.012):
    """Gedrechselter Körper aus einem Umriss (Radius, Höhe), mit gerundeten Kanten."""
    return outline(np.hypot(p[..., 0], p[..., 1]), p[..., 2], points) - soft


PAWN = [(0, 0), (0.17, 0), (0.17, 0.07), (0.125, 0.12), (0.06, 0.3), (0.055, 0.36), (0.105, 0.385), (0.105, 0.41), (0, 0.41)]
PAWN_PLACE, PAWN_HEAD = (0.03, 0.61, -0.985), 0.51  # Höhe des Kopfs
GLASS_PLACE, GLASS_HEIGHT = (0.68, 0.68, -1.0), 0.5


def pawn_shape(p, bitten):
    """Bauer. Nach dem Knabbern fehlt oben am Kopf ein Stück, mit den Spuren von drei Zähnen."""
    x, y, z = p[..., 0], p[..., 1], p[..., 2] - PAWN_HEAD
    result = merge(round_body(p, PAWN), np.sqrt(x * x + y * y + z * z) - 0.125, 0.02)
    return cut(result, -bite_mark(p), 0.006) if bitten else result


def bite_mark(p):
    # Quer zum Blick der Kamera, damit man es sieht: `a` geht im Bild nach rechts.
    a, b, z = 0.87 * p[..., 1] - 0.5 * p[..., 0], 0.87 * p[..., 0] + 0.5 * p[..., 1], p[..., 2] - PAWN_HEAD
    teeth = [np.sqrt((a - at) ** 2 + (z - up) ** 2 + (b - 0.09) ** 2 * 0.4) - 0.052 for at, up in ((-0.005, 0.115), (0.06, 0.075), (0.115, 0.01))]
    return np.minimum(np.minimum(*teeth[:2]), teeth[2])


def eyebrow(u, v, pose):
    v = v - pose.brow + 0.03
    c, s = math.cos(pose.brow_tilt), math.sin(pose.brow_tilt)
    return outline(u * c + v * s, v * c - u * s, BROW)


# Aufbau in Blender

class Studio:
    # Kamera fast von der Seite, wie man einen Springer erkennt: Jess blickt nach rechts, zur Sprechblase.
    TURN, TILT, CENTER, FRAME, DISTANCE = 60, 5, (0, -0.04, -0.03), 1.96, 7

    def __init__(self):
        import bpy
        from mathutils import Matrix, Vector
        self.bpy, self.Matrix, self.Vector = bpy, Matrix, Vector
        bpy.ops.wm.read_factory_settings(use_empty=True)
        self.scene, self.things = bpy.context.scene, []
        self.cream, self.green = self.faded(IVORY, 0.42, 0.3, soft=0.12), self.faded(GREEN, 0.45, 0.1, shine=0.3)
        self.brown, self.dark = self.material("3B2A20", 0.45, 0.2), self.material("2E1D14", 0.5, 0.2)
        self.straw = self.material("2E8B57", 0.5)
        self.black, self.white = self.material("16110F", 0.2, 0.5), self.material("FFFFFF", 0.2)
        self.lens = self.material("16110F", 0.08, 0.4, shine=0.35)
        self.cloud, self.walnut = self.material("FFFFFF", 0.9, soft=0.3), self.material("6A4024", 0.35, 0.4)
        self.fresh_wood = self.material("E2B77E", 0.6)
        self.water, self.glass = self.material("2E97E6", 0.15, 0.5), self.material("F4FAFF", 0.05, 1, alpha=0.17)
        self.eyes, self.brows = self.seat(*EYE_PLACE), self.seat(*BROW_PLACE)
        self.set_up()

    @staticmethod
    def color(hex):
        parts = [int(hex[i:i + 2], 16) / 255 for i in (0, 2, 4)]
        return tuple(p / 12.92 if p <= 0.04045 else ((p + 0.055) / 1.055) ** 2.4 for p in parts) + (1,)

    def material(self, hex, roughness, coat=0.0, soft=0.0, alpha=1.0, shine=0.5):
        result = self.bpy.data.materials.new("m")
        result.use_nodes = True
        inputs = result.node_tree.nodes["Principled BSDF"].inputs
        for name, value in {"Base Color": self.color(hex), "Roughness": roughness, "Specular IOR Level": shine, "Coat Weight": coat, "Coat Roughness": 0.2,
                            "Subsurface Weight": soft, "Subsurface Radius": (0.05, 0.04, 0.028), "Subsurface Scale": 1, "Alpha": alpha}.items():
            inputs[name].default_value = value
        return result

    def faded(self, colors, *look, **more):
        """Material mit einem Verlauf nach der Höhe. Er steht im Raum: Hebt sich der Kopf, kommt er ins Licht."""
        result = self.material(colors[0][1], *look, **more)
        nodes, links = result.node_tree.nodes, result.node_tree.links
        place, split, share, ramp = (nodes.new(f"ShaderNode{kind}") for kind in ("NewGeometry", "SeparateXYZ", "MapRange", "ValToRGB"))
        low, high = colors[0][0], colors[-1][0]
        share.inputs["From Min"].default_value, share.inputs["From Max"].default_value = low, high
        for source, target in ((place.outputs["Position"], split.inputs[0]), (split.outputs["Z"], share.inputs["Value"]),
                               (share.outputs["Result"], ramp.inputs[0]), (ramp.outputs[0], nodes["Principled BSDF"].inputs["Base Color"])):
            links.new(source, target)
        # Blender sortiert die Stufen beim Verschieben um, deshalb gleich an ihrem Platz anlegen.
        for height, hex in colors[1:-1]:
            ramp.color_ramp.elements.new((height - low) / (high - low))
        for stop, (_, hex) in zip(ramp.color_ramp.elements, colors):
            stop.color = self.color(hex)
        return result

    def direction(self, turn, tilt):
        a, b = math.radians(turn), math.radians(tilt)
        return self.Vector((math.sin(a) * math.cos(b), math.cos(a) * math.cos(b), math.sin(b)))

    def place(self, data, toward, distance, center=(0, 0, 0)):
        thing = self.bpy.data.objects.new("o", data)
        self.scene.collection.objects.link(thing)
        thing.location = self.Vector(center) + toward * distance
        thing.rotation_euler = (-toward).to_track_quat("-Z", "Y").to_euler()
        return thing

    def set_up(self):
        camera = self.bpy.data.cameras.new("c")
        camera.sensor_fit, camera.angle = "HORIZONTAL", 2 * math.atan(self.FRAME / 2 / self.DISTANCE)
        self.scene.camera = self.place(camera, self.direction(self.TURN, self.TILT), self.DISTANCE, self.CENTER)
        world = self.scene.world = self.bpy.data.worlds.new("w")
        world.use_nodes = True
        sky = world.node_tree.nodes["Background"].inputs
        sky[0].default_value, sky[1].default_value = (1, 0.97, 0.92, 1), 0.45
        # Hauptlicht von rechts oben, Aufhellung von links, zwei Lichter von hinten für die Kanten.
        for turn, tilt, size, power in ((-38, 48, 2.6, 92), (60, 15, 3, 42), (150, 45, 2, 60), (-150, 40, 2, 50)):
            light = self.bpy.data.lights.new("l", "AREA")
            light.energy, light.size, light.color = power, size, (1, 0.95, 0.89)
            self.place(light, self.direction(self.TURN + turn, tilt), 4)
        render = self.scene.render
        render.engine, render.film_transparent, render.filter_size = "CYCLES", True, 1.2
        render.resolution_x, render.resolution_y = WIDTH, HEIGHT
        render.image_settings.color_mode = "RGBA"
        self.scene.view_settings.view_transform = "Standard"
        # Festes Rauschen, sonst flimmert der Film.
        self.scene.cycles.use_denoising, self.scene.cycles.seed = True, 1

    def mesh(self, points, faces, paint, matrix=None):
        data = self.bpy.data.meshes.new("d")
        # Auf diesem Weg kommen die Zahlen viel schneller hinein als mit `from_pydata`.
        data.vertices.add(len(points))
        data.vertices.foreach_set("co", np.asarray(points, np.float32).ravel())
        data.loops.add(faces.size)
        data.loops.foreach_set("vertex_index", faces.astype(np.int32).ravel())
        data.polygons.add(len(faces))
        data.polygons.foreach_set("loop_start", np.arange(0, faces.size, 3, dtype=np.int32))
        data.update(calc_edges=True)
        data.polygons.foreach_set("use_smooth", [True] * len(data.polygons))
        data.materials.append(paint)
        thing = self.bpy.data.objects.new("o", data)
        self.scene.collection.objects.link(thing)
        if matrix is not None:
            thing.matrix_world = matrix
        self.things.append(thing)
        return thing

    def surface(self, field, corner, paint, matrix=None, step=STEP):
        from skimage import measure
        # Wo eine ebene Fläche fast genau auf einer Lage des Gitters liegt, entstünden winzige Dreiecke, zu sehen als dunkle Linien und Punkte.
        # Deshalb bleibt jede Ecke ein wenig vom Gitterpunkt weg.
        apart = np.where(np.abs(field) < step * 0.06, np.where(field < 0, -step, step) * 0.06, field)
        points, faces, _, _ = measure.marching_cubes(apart, 0, spacing=(step,) * 3)
        thing = self.mesh(points + np.array(corner), faces, paint, matrix)
        # Die Richtung der Flächen kommt aus dem Abstandsfeld, nicht aus den Dreiecken: So bleiben Ebenen eben und Fasen ruhig.
        thing.data.normals_split_custom_set_from_vertices(steepest(field, points / step))
        return thing

    def ball(self, matrix, paint):
        self.bpy.ops.mesh.primitive_uv_sphere_add(segments=64, ring_count=48, radius=1)
        thing = self.bpy.context.object
        thing.data.materials.append(paint)
        thing.data.polygons.foreach_set("use_smooth", [True] * len(thing.data.polygons))
        thing.matrix_world = matrix
        self.things.append(thing)

    def seat(self, y, z):
        """Platz auf der Seite des Kopfes: u nach vorn, v nach oben, n nach außen."""
        def distance(point):
            return float(head(point[None])[0])
        spot = vec(0.8, y, z)
        while (gap := distance(spot)) > 0.001:
            spot[0] -= gap * 0.6
        steps = np.eye(3, dtype=np.float32) * 0.03
        n = self.Vector([distance(spot + step) - distance(spot - step) for step in steps]).normalized()
        u = self.Vector((0, 1, 0))
        u = (u - n * n.dot(u)).normalized()
        v = n.cross(u)
        return self.Matrix([(u[i], v[i], n[i], spot[i]) for i in range(3)] + [(0, 0, 0, 1)])

    def plate(self, shape, size, thick, dome, rounding, paint, matrices):
        """Flache Einlage, die leicht aus dem Holz steht."""
        low = (-size, -size, -0.06)
        grid = lattice(low, (size, size, thick + 0.03), 0.006)
        u, v, n = grid[..., 0], grid[..., 1], grid[..., 2]
        d = cut(np.maximum(shape(u, v), -n - 0.05), n - thick + dome * (u * u + v * v), rounding)
        for matrix in matrices:
            self.surface(d, low, paint, matrix, 0.006)

    def joint(self, pose):
        """Bewegt alles mit, was starr am Kopf sitzt."""
        neck = self.Matrix.Translation(self.Vector(NECK))
        return neck @ self.Matrix(turn(pose.pitch, pose.roll, pose.yaw).tolist()).to_4x4() @ neck.inverted()

    def build(self, pose, props=()):
        from scipy.ndimage import gaussian_filter
        for thing in self.things:
            data = thing.data
            self.bpy.data.objects.remove(thing, do_unlink=True)
            self.bpy.data.meshes.remove(data)
        self.things = []

        low = (-0.62, -1.12, -1.45)
        p = unbent(lattice(low, (0.62, 1.0, 1.12), STEP), pose)
        solid = within(p, 0.272, -0.66, 0.69, 0.6, lambda p: head(p, pose.open, pose.flare))
        gap, behind = mouth(p, pose)
        self.surface(cut(solid, -gap, 0.018), low, self.cream)
        self.surface(np.maximum(solid + 0.035 + 0.02 * pose.open, behind), low, self.dark)
        # Weich gezeichnet, sonst hätten die Kerben gezackte Ränder.
        self.surface(gaussian_filter(within(p, 0.322, -0.67, 0.45, 0.74, mane), 0.009 / STEP), low, self.green)

        # Ohren, Augen und Brauen sind starr und folgen dem Kopf.
        Matrix = self.Matrix
        near = self.joint(pose)
        both = near, near @ Matrix.Diagonal((-1, 1, 1, 1))
        low = (0, EAR_PLACE[1] - 0.32, EAR_PLACE[2] - 0.16)
        ears = ear((lattice(low, (0.5, EAR_PLACE[1] + 0.32, 1.12), 0.006) - EAR_PLACE) @ turn(pose.ear, 15, 0))
        for side in both:
            self.surface(ears, low, self.cream, side, 0.006)

        shut = pose.shut
        self.plate(lambda u, v: eye(u, v, pose), 0.15, 0.03 - 0.008 * shut, 1.5 * (1 - shut), 0.02 - 0.008 * shut, self.black,
                   [side @ self.eyes for side in both])
        x, y = 0.022 + pose.gaze_x, 0.018 + pose.gaze_y
        # Unter dem Lid ist kein Lichtpunkt, auf dem Bogen des geschlossenen Auges auch nicht.
        size = min(lids(x, pose)[0] - y - 0.006, 0.06 * (1 - shut), 0.021)
        if size > 0.002:
            for side in both:
                self.ball(side @ self.eyes @ Matrix.Translation((x, y, 0.026)) @ Matrix.Diagonal((size, size, 0.008, 1)), self.white)
        # Nur die nahe Braue, die ferne stünde als Zacke über den Umriss.
        self.plate(lambda u, v: eyebrow(u, v, pose), 0.21, 0.042, 0, 0.017, self.brown, [near @ self.brows])

        for name, *values in props:
            getattr(self, f"add_{name}")(near, *values)

    # Was in den Szenen dazukommt

    def add_puff(self, near, pose, place, size):
        """Wolke vor den Nüstern. `pose` ist die Haltung, in der sie entstand, `place` ihr Abstand nach vorn und nach oben."""
        for x, y, z, radius in ((0, 0, 0, 0.11), (0.02, 0.11, 0.02, 0.08), (0.01, -0.1, 0.015, 0.07), (0.03, 0.015, 0.09, 0.075)):
            spot = self.joint(pose) @ self.Vector((0.3, 0.6, 0)) + self.Vector((0, *place)) + self.Vector((x, y, z)) * size
            self.ball(self.Matrix.Translation(spot) @ self.Matrix.Diagonal((radius * size,) * 3 + (1,)), self.cloud)

    def body(self, shape, low, high, paint, matrix, step=0.008):
        self.surface(shape(lattice(low, high, step)), low, paint, matrix, step)

    def flying(self, place, offset, tilt):
        return self.Matrix.Translation(self.Vector(place) + self.Vector(offset)) @ self.Matrix.Rotation(math.radians(-tilt), 4, "X")

    def add_glass(self, near, offset, tilt, level):
        """Glas mit Strohhalm. `level` ist, wie voll es ist."""
        matrix = self.flying(GLASS_PLACE, offset, tilt)
        low, high = (-0.26, -0.26, -0.05), (0.26, 0.26, 0.6)
        side = lambda z, inset: 0.165 + 0.05 * z / GLASS_HEIGHT - inset
        self.body(lambda p: cut(round_body(p, [(0, 0), (side(0, 0), 0), (side(0.5, 0), 0.5), (0, 0.5)]),
                                -round_body(p, [(0, 0.06), (side(0.06, 0.035), 0.06), (side(0.6, 0.035), 0.6), (0, 0.6)]), 0.006), low, high, self.glass, matrix)
        if level > 0.03:
            top = 0.075 + 0.4 * level
            self.body(lambda p: round_body(p, [(0, 0.075), (side(0.075, 0.055), 0.075), (side(top, 0.055), top), (0, top)]), low, high, self.water, matrix)
        # Der Halm endet dort, wo beim Trinken der Mund ist.
        mouth = self.Vector((0.27, 0.66, -0.33)) - self.Vector(GLASS_PLACE)
        points = [np.array(point, np.float32) for point in ((0.03, 0.06, 0.09), (-0.1, 0.02, 0.5), tuple(mouth))]
        def straw(p):
            result = None
            for a, b in zip(points, points[1:]):
                share = np.clip(((p - a) @ (b - a)) / ((b - a) @ (b - a)), 0, 1)[..., None]
                d = np.linalg.norm(p - a - (b - a) * share, axis=-1) - 0.028
                result = d if result is None else np.minimum(result, d)
            return result
        self.body(straw, (-0.5, -0.2, 0), (0.15, 0.2, 0.8), self.straw, matrix)

    def add_pawn(self, near, offset, tilt, held, bitten):
        """Bauer. Festgehalten folgt er dem Kopf, gerechnet ab der Haltung beim Zubeißen."""
        matrix = self.flying(PAWN_PLACE, offset, tilt)
        if held:
            matrix = near @ self.joint(Pose(pitch=BITE)).inverted() @ matrix
        self.body(lambda p: pawn_shape(p, bitten), (-0.22, -0.22, -0.03), (0.22, 0.22, 0.67), self.walnut, matrix)
        if bitten:  # Darunter kommt helles Holz zum Vorschein.
            low = (-0.14, -0.14, PAWN_HEAD - 0.14)
            self.body(lambda p: cut(np.linalg.norm(p - vec(0, 0, PAWN_HEAD), axis=-1) - 0.121, -bite_mark(p) - 0.008, 0.006),
                      low, (0.14, 0.14, PAWN_HEAD + 0.14), self.fresh_wood, matrix, 0.006)

    def add_shades(self, near, offset, tilt):
        """Sonnenbrille: zwei Gläser an den Seiten des Kopfs, vorn über die Nase verbunden."""
        matrix = near @ self.flying((0, 0.115, 0.125), offset, tilt)
        def frame(p):
            x, y, z = np.abs(p[..., 0]), p[..., 1], p[..., 2]
            ring = np.abs(np.maximum(x - 0.295 + 0.15 * np.maximum(y - 0.08, 0), y - 0.395)) - 0.016  # Folgt dem schmaler werdenden Gesicht.
            bar = np.maximum(np.maximum(ring, np.abs(z - 0.09) - 0.026), -0.33 - y)  # Die Bügel enden in der Mähne.
            lens = np.maximum(np.abs(x - 0.305) - 0.022, outline(y, z, [(-0.2, 0.12), (0.2, 0.12), (0.17, -0.1), (0.09, -0.16), (-0.08, -0.16), (-0.17, -0.1)]) - 0.02)
            return merge(bar, lens, 0.01)
        self.body(frame, (-0.42, -0.56, -0.22), (0.42, 0.5, 0.2), self.lens, matrix)
        glint = lambda p: np.maximum(np.abs(p[..., 0] - 0.328) - 0.006, np.maximum(np.abs(p[..., 1] - 0.45 * p[..., 2] + 0.06) - 0.018, np.abs(p[..., 2]) - 0.075)) - 0.004
        self.body(glint, (0.29, -0.2, -0.12), (0.37, 0.1, 0.12), self.white, matrix, 0.004)

    def photograph(self, pose, props, path):
        self.build(pose, props)
        self.scene.render.filepath = str(path)
        self.bpy.ops.render.render(write_still=True)


def steepest(field, spots):
    """Richtung, in der das Feld an diesen Stellen am steilsten steigt. `spots` zählt in Schritten des Gitters."""
    from scipy.ndimage import map_coordinates
    steps = np.eye(3) * 0.9
    result = np.stack([map_coordinates(field, (spots + step).T, order=1, mode="nearest") - map_coordinates(field, (spots - step).T, order=1, mode="nearest")
                       for step in steps], -1)
    return result / np.maximum(np.linalg.norm(result, axis=-1, keepdims=True), 1e-9)


def lattice(low, high, step):
    axes = [np.arange(a, b + step, step, np.float32) for a, b in zip(low, high)]
    return np.stack(np.meshgrid(*axes, indexing="ij"), -1)


# Bilder

def disc(scale=4):
    result = Image.new("L", (WIDTH * scale, HEIGHT * scale), 0)
    ImageDraw.Draw(result).ellipse((0, (HEIGHT - WIDTH) * scale, WIDTH * scale - 1, HEIGHT * scale - 1), fill=255)
    return result.resize((WIDTH, HEIGHT), Image.LANCZOS)


def inside(figure):
    """Was rechts hereinfliegt, erscheint erst im Kreis. Darüber und links davon bleibt alles frei, dort sind Ohren und Pony."""
    mask = Image.new("L", figure.size, 255)
    corner = round(WIDTH * 0.72), round(HEIGHT * 0.36)
    mask.paste(disc().crop((*corner, WIDTH, HEIGHT)), corner)
    figure.putalpha(ImageChops.multiply(figure.getchannel("A"), mask))
    return figure


def shaded(figure):
    """Legt den weichen Schatten der Figur auf den Kreis. Den Kreis selbst zeichnet die App, damit sein Rand in jeder Größe scharf ist."""
    alpha = figure.getchannel("A")
    shadow = Image.new("L", figure.size, 0)
    shadow.paste(alpha, (-round(WIDTH * 0.03), round(WIDTH * 0.035)))
    shadow = np.asarray(shadow.filter(ImageFilter.GaussianBlur(WIDTH * 0.035)), float) * np.asarray(disc(), float) / 255 * 0.34
    under = Image.new("RGBA", figure.size, (0x5A, 0x38, 0x18, 0))
    under.putalpha(Image.fromarray(shadow.round().astype(np.uint8)))
    return Image.alpha_composite(under, figure)


def open_studio(samples):
    global studio
    studio = Studio()
    studio.scene.cycles.samples = samples


def work(job):
    (target, props), path = job
    studio.photograph(target, props, path)


def render(moments, samples=96):
    with tempfile.TemporaryDirectory() as folder, multiprocessing.get_context("spawn").Pool(4, open_studio, [samples]) as pool:
        paths = [pathlib.Path(folder) / f"{i}.png" for i in range(len(moments))]
        for done, _ in enumerate(pool.imap_unordered(work, zip(moments, paths)), 1):
            print(f"Bild {done} von {len(moments)}", file=sys.stderr, flush=True)
        return [shaded(inside(Image.open(path)) if props else Image.open(path)) for (_, props), path in zip(moments, paths)]


def side_by_side(pictures, columns=COLUMNS):
    width, height = pictures[0].size
    result = Image.new("RGBA", (width * min(len(pictures), columns), height * -(-len(pictures) // columns)))
    for i, picture in enumerate(pictures):
        result.paste(picture, (i % columns * width, i // columns * height))
    return result


def sheet(film, path):
    """Zum Ansehen: der Film wie in der App auf dem hellen Kreis, kleiner und mit wenigen Strahlen gerechnet."""
    pictures = []
    for picture in render([moment(film, frame) for frame in range(0, FRAMES[film], 2)], samples=12):
        ground = Image.new("RGBA", picture.size, (0xF6, 0xF4, 0xEF, 255))
        ground.paste((0xDC, 0xDA, 0xD3, 255), mask=disc())
        window = disc()
        window.paste(255, (0, 0, WIDTH, HEIGHT - WIDTH // 2))
        picture.putalpha(ImageChops.multiply(picture.getchannel("A"), window))
        pictures.append(Image.alpha_composite(ground, picture).resize((WIDTH // 2, HEIGHT // 2)))
    side_by_side(pictures, 10).convert("RGB").save(path)


def main():
    if "--preview" in sys.argv:
        side_by_side(render([(pose, []) for pose in (*MOODS.values(), CLOSED)])).save(sys.argv[sys.argv.index("--preview") + 1])
        return
    if "--sheet" in sys.argv:
        sheet(*sys.argv[sys.argv.index("--sheet") + 1:][:2])
        return
    from pillow_heif import register_heif_opener
    register_heif_opener()
    TARGET.mkdir(exist_ok=True)
    for film in [sys.argv[sys.argv.index("--film") + 1]] if "--film" in sys.argv else FRAMES:
        pictures = render([moment(film, frame) for frame in range(FRAMES[film])])
        side_by_side(pictures).save(TARGET / f"jess-{film}.heic", quality=82)


if __name__ == "__main__":
    main()
