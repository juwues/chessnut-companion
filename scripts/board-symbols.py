#!/usr/bin/env python3
"""Zeichnet die beiden Brett-Symbole der App im Stil der SF Symbols.

Aufruf: pip install shapely && scripts/board-symbols.py
`physical-board` ist das Brett auf dem Tisch, schräg wie `TableBoard` und mit Figuren. `screen-board` ist das auf dem Bildschirm und liegt flach.
Die Strichstärken sind an `cpu`, `globe` und `person.2` angepasst, neben denen sie stehen.
"""
import json
import math
import pathlib

from shapely import affinity
from shapely.geometry import Point, Polygon, box
from shapely.geometry.polygon import orient
from shapely.ops import unary_union

ASSETS = pathlib.Path(__file__).parent.parent / "App/Assets.xcassets/Symbols"
# Gedreht wie das gerenderte Brett, aber etwas mehr von oben, damit das Symbol so hoch wie breit wird.
TURN, TILT = math.radians(32), math.radians(46)
WEIGHTS = {"Regular": 0.34, "Semibold": 0.43}  # Rahmen in Feldern
SCALES = {"S": (696, 0.79), "M": (1126, 1), "L": (1556, 1.28)}  # Grundlinie in Apples Vorlage, Größe
COLUMNS = {"Regular": 1403, "Semibold": 1993}
CAP_HEIGHT = 70.459
MARGIN = 8


def soften(shape, radius):
    """Rundet Ecken, innen wie außen."""
    return shape.buffer(-radius).buffer(2 * radius).buffer(-radius)


def without_slivers(shape, area):
    return unary_union([part for part in getattr(shape, "geoms", [shape]) if part.area > area])


def scaled(shape, factor):
    return affinity.scale(shape, factor, factor, origin=(0, 0))


# Figuren: Mitte des Fußes im Ursprung, eine Einheit hoch, y zeigt nach unten

def pawn():
    body = Polygon([(-.3, 0), (.3, 0), (.3, -.1), (.13, -.3), (.1, -.55), (-.1, -.55), (-.13, -.3), (-.3, -.1)])
    return soften(unary_union([body.buffer(.03), Point(0, -.74).buffer(.235), box(-.22, -.56, .22, -.47).buffer(.02)]), .03)


def king():
    body = Polygon([(-.25, 0), (.25, 0), (.25, -.08), (.12, -.2), (.1, -.42), (.21, -.74), (-.21, -.74), (-.1, -.42), (-.12, -.2), (-.25, -.08)])
    cross = [box(-.045, -1.03, .045, -.7), box(-.13, -.94, .13, -.85)]
    return soften(unary_union([body.buffer(.025), *cross, box(-.17, -.47, .17, -.4).buffer(.015)]), .012)


def rook():
    body = Polygon([(-.3, 0), (.3, 0), (.3, -.1), (.17, -.24), (.15, -.62), (-.15, -.62), (-.17, -.24), (-.3, -.1)])
    tower = box(-.25, -.95, .25, -.62).difference(unary_union([box(-.13, -1, -.05, -.82), box(.05, -1, .13, -.82)]))
    return soften(unary_union([body.buffer(.02), tower]), .012)


def bishop():
    body = Polygon([(-.27, 0), (.27, 0), (.27, -.09), (.12, -.24), (.09, -.5), (-.09, -.5), (-.12, -.24), (-.27, -.09)])
    head = [affinity.scale(Point(0, -.7).buffer(1), .17, .23), Point(0, -.95).buffer(.06)]
    return soften(unary_union([body.buffer(.025), box(-.17, -.53, .17, -.46).buffer(.015), *head]), .012)


# Bretter, ein Feld ist eine Einheit breit

def frame(half, line, corner, place=lambda x, y: (x, y)):
    outline = Polygon([place(x, y) for x, y in box(-half, -half, half, half).buffer(-corner).buffer(corner).exterior.coords])
    return outline.difference(outline.buffer(-line))


def physical_board(line):
    def place(x, y):
        return x * math.cos(TURN) + y * math.sin(TURN), (x * math.sin(TURN) - y * math.cos(TURN)) * math.sin(TILT)

    # Hinten steht auf jedem Feld eine Figur, davor bleibt das Karomuster frei.
    row = [affinity.translate(scaled(piece, height), *place(x, 1.5))
           for piece, height, x in ((rook(), 1.45, -1.5), (king(), 1.85, -.5), (bishop(), 1.65, .5), (pawn(), 1.3, 1.5))]
    gap = unary_union(row).buffer(.17)
    dark = [Polygon([place(x, y), place(x + 1, y), place(x + 1, y + 1), place(x, y + 1)]) for x in range(-2, 2) for y in range(-2, 2) if (x + y) % 2]
    # Angeschnittene Felder sähen in 20 Punkt Größe wie Pixelfehler aus, deshalb gibt es nur ganze.
    whole = [field for field in dark if field.difference(gap).area > .75 * field.area]
    board = soften(unary_union([frame(2.36, line, .5, place).difference(gap), *whole]), .06)
    for index, piece in enumerate(row):
        row[:index] = [behind.difference(piece.buffer(.136)) for behind in row[:index]]
    result = unary_union([without_slivers(board, .15), *row])
    return result, 102


def screen_board(line):
    fields = [box(x - 2, y - 2, x - 1, y - 1) for x in range(4) for y in range(4) if (x + y) % 2 == 0]
    return soften(unary_union([frame(2.36, line, .7), *fields]), .015), 90


def symbol(draw):
    """Apples Vorlage für eigene Symbole, siehe „Creating custom symbol images for your app“."""
    guides, shapes = [], []
    for scale, (baseline, _) in SCALES.items():
        for name, y in ("Baseline", baseline), ("Capline", baseline - CAP_HEIGHT):
            guides.append(f'<line id="{name}-{scale}" x1="263" x2="3036" y1="{y:.3f}" y2="{y:.3f}" style="fill:none;stroke:#27AAE1;stroke-width:0.5"/>')
    for weight, line in WEIGHTS.items():
        drawing, size = draw(line)
        left, top, right, bottom = drawing.bounds
        drawing = affinity.translate(drawing, -(left + right) / 2, -(top + bottom) / 2)
        drawing = scaled(drawing, size / max(right - left, bottom - top))
        for scale, (baseline, factor) in SCALES.items():
            shape = affinity.translate(scaled(drawing, factor), 0, -CAP_HEIGHT / 2).simplify(0.02)
            half = shape.bounds[2] + MARGIN * factor
            for side, x in ("left", -half), ("right", half):
                guides.append(f'<line id="{side}-margin-{weight}-{scale}" x1="{COLUMNS[weight] + x:.3f}" x2="{COLUMNS[weight] + x:.3f}" '
                              f'y1="{baseline - 95.2:.3f}" y2="{baseline + 24.1:.3f}" style="fill:none;stroke:#00AEEF;stroke-width:0.5"/>')
            # Löcher laufen andersherum als Umrisse, damit sie bei jeder Füllregel Löcher bleiben.
            rings = [ring for part in getattr(shape, "geoms", [shape]) for ring in (orient(part).exterior, *orient(part).interiors)]
            path = "".join("M" + "L".join(f"{x:.2f} {y:.2f}" for x, y in list(ring.coords)[:-1]) + "Z" for ring in rings)
            shapes.append(f'<g id="{weight}-{scale}" transform="matrix(1 0 0 1 {COLUMNS[weight]} {baseline})"><path d="{path}"/></g>')
    return "\n".join([
        '<?xml version="1.0" encoding="UTF-8"?>',
        '<svg version="1.1" xmlns="http://www.w3.org/2000/svg" width="3300" height="2200">',
        '<g id="Notes"><text id="template-version" transform="matrix(1 0 0 1 3036 1933)" style="font-size:13;text-anchor:end">Template v.3.0</text></g>',
        '<g id="Guides">', *guides, "</g>", '<g id="Symbols">', *shapes, "</g>", "</svg>", ""])


def write(folder, contents):
    folder.mkdir(parents=True, exist_ok=True)
    (folder / "Contents.json").write_text(json.dumps({**contents, "info": {"author": "xcode", "version": 1}}, indent=2) + "\n")


write(ASSETS, {})
for name, draw in {"physical-board": physical_board, "screen-board": screen_board}.items():
    target = ASSETS / f"{name}.symbolset"
    write(target, {"symbols": [{"filename": f"{name}.svg", "idiom": "universal"}]})
    (target / f"{name}.svg").write_text(symbol(draw))
