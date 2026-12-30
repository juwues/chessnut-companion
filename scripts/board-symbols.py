#!/usr/bin/env python3
"""Zeichnet die beiden Brett-Symbole der App im Stil der SF Symbols.

Aufruf: pip install shapely && scripts/board-symbols.py
`physical-board` ist das Brett auf dem Tisch: Es liegt schräg und hat eine Dicke. Gezeichnet ist es in VectorCraft nach `graph.3d`
und `checkerboard.rectangle`, die fertigen Umrisse liegen in `scripts/symbols`. `screen-board` ist das auf dem Bildschirm und liegt flach.
Die Strichstärken sind an `cpu`, `globe` und `person.2` angepasst, neben denen sie stehen.
"""
import json
import pathlib
import re

from shapely import affinity
from shapely.geometry import box
from shapely.geometry.polygon import orient
from shapely.ops import unary_union

ASSETS = pathlib.Path(__file__).parent.parent / "App/Assets.xcassets/Symbols"
DRAWINGS = pathlib.Path(__file__).parent / "symbols"
WEIGHTS = {"Regular": 0.46, "Semibold": 0.56}  # Rahmen in Feldern
SCALES = {"S": (696, 0.79), "M": (1126, 1), "L": (1556, 1.28)}  # Grundlinie in Apples Vorlage, Größe
COLUMNS = {"Regular": 1403, "Semibold": 1993}
CAP_HEIGHT = 70.459
MARGIN = 8


def soften(shape, radius):
    """Rundet Ecken, innen wie außen."""
    return shape.buffer(-radius).buffer(2 * radius).buffer(-radius)


def scaled(shape, factor):
    return affinity.scale(shape, factor, factor, origin=(0, 0))


# Ein Feld ist eine Einheit breit

def frame(half, line, corner):
    outline = box(-half, -half, half, half).buffer(-corner).buffer(corner)
    return outline.difference(outline.buffer(-line))


def screen_board(line):
    fields = [box(x - 2, y - 2, x - 1, y - 1) for x in range(4) for y in range(4) if (x + y) % 2 == 0]
    return soften(unary_union([frame(2.36, line * .74, .7), *fields]), .015)


# Beide liefern je Gewicht den Umriss für eine Größe, mittig um den Ursprung, dazu die halbe Breite.

def drawn(name):
    def outline(weight, factor):
        path = re.search(r' d="([^"]+)"', (DRAWINGS / f"{name}-{weight.lower()}.svg").read_text()).group(1)
        # Nur M, L, C und Z mit absoluten Koordinaten, also wechseln sich x und y ab. Die Mitte der Zeichenfläche liegt bei 100, 70.
        numbers = [float(number) for number in re.findall(r"-?[\d.]+", path)]
        points = [(value - (100, 70)[index % 2]) * factor for index, value in enumerate(numbers)]
        rest = iter(points)
        return re.sub(r"-?[\d.]+", lambda _: f"{next(rest):.2f}", path), max(points[::2])
    return outline


def computed(draw, size):
    def outline(weight, factor):
        shape = draw(WEIGHTS[weight])
        left, top, right, bottom = shape.bounds
        shape = scaled(affinity.translate(shape, -(left + right) / 2, -(top + bottom) / 2), size / max(right - left, bottom - top))
        shape = scaled(shape, factor).simplify(0.02)
        # Löcher laufen andersherum als Umrisse, damit sie bei jeder Füllregel Löcher bleiben.
        rings = [ring for part in getattr(shape, "geoms", [shape]) for ring in (orient(part).exterior, *orient(part).interiors)]
        return "".join("M" + "L".join(f"{x:.2f} {y:.2f}" for x, y in list(ring.coords)[:-1]) + "Z" for ring in rings), shape.bounds[2]
    return outline


def symbol(draw):
    """Apples Vorlage für eigene Symbole, siehe „Creating custom symbol images for your app“."""
    guides, shapes = [], []
    for scale, (baseline, _) in SCALES.items():
        for name, y in ("Baseline", baseline), ("Capline", baseline - CAP_HEIGHT):
            guides.append(f'<line id="{name}-{scale}" x1="263" x2="3036" y1="{y:.3f}" y2="{y:.3f}" style="fill:none;stroke:#27AAE1;stroke-width:0.5"/>')
    for weight in WEIGHTS:
        for scale, (baseline, factor) in SCALES.items():
            path, half = draw(weight, factor)
            half += MARGIN * factor
            for side, x in ("left", -half), ("right", half):
                guides.append(f'<line id="{side}-margin-{weight}-{scale}" x1="{COLUMNS[weight] + x:.3f}" x2="{COLUMNS[weight] + x:.3f}" '
                              f'y1="{baseline - 95.2:.3f}" y2="{baseline + 24.1:.3f}" style="fill:none;stroke:#00AEEF;stroke-width:0.5"/>')
            shapes.append(f'<g id="{weight}-{scale}" transform="matrix(1 0 0 1 {COLUMNS[weight]} {baseline - CAP_HEIGHT / 2:.3f})"><path d="{path}"/></g>')
    return "\n".join([
        '<?xml version="1.0" encoding="UTF-8"?>',
        '<svg version="1.1" xmlns="http://www.w3.org/2000/svg" width="3300" height="2200">',
        '<g id="Notes"><text id="template-version" transform="matrix(1 0 0 1 3036 1933)" style="font-size:13;text-anchor:end">Template v.3.0</text></g>',
        '<g id="Guides">', *guides, "</g>", '<g id="Symbols">', *shapes, "</g>", "</svg>", ""])


def write(folder, contents):
    folder.mkdir(parents=True, exist_ok=True)
    (folder / "Contents.json").write_text(json.dumps({**contents, "info": {"author": "xcode", "version": 1}}, indent=2) + "\n")


write(ASSETS, {})
for name, draw in {"physical-board": drawn("physical-board"), "screen-board": computed(screen_board, 90)}.items():
    target = ASSETS / f"{name}.symbolset"
    write(target, {"symbols": [{"filename": f"{name}.svg", "idiom": "universal"}]})
    (target / f"{name}.svg").write_text(symbol(draw))
