#!/usr/bin/env python3
"""Macht aus den Logos von Lichess und Chess.com einfarbige Symbole, die neben SF Symbols stehen.

Aufruf: pip install svgpathtools && scripts/platform-symbols.py
Die Formen sind unverändert, nur ohne Farbe: Die gibt die App ihnen wie jedem anderen Symbol.
Es sind Marken der Plattformen, siehe THIRD_PARTY.md. Die Umrisse stammen aus Simple Icons (Dateien unter CC0),
das sie von https://lichess.org/about und https://www.chess.com/article/view/chess-com-brand-resources hat.
"""
import json
import pathlib

from svgpathtools import Arc, parse_path

ASSETS = pathlib.Path(__file__).parent.parent / "App/Assets.xcassets/Symbols"
LOGOS = {
    # Umriss und Höhe in Apples Vorlage. Der gefüllte Bauer wirkt schwerer als der gezeichnete Springer, deshalb ist er etwas kleiner.
    "lichess": ("M10.457 6.161a.237.237 0 0 0-.296.165c-.8 2.785 2.819 5.579 5.214 7.428.653.504 1.216.939 1.591 1.292 1.745 1.642 2.564 2.851 2.733 3.178a.24.24 0 0 0 .275.122c.047-.013 4.726-1.3 3.934-4.574a.257.257 0 0 0-.023-.06L18.204 3.407 18.93.295a.24.24 0 0 0-.262-.293c-1.7.201-3.115.435-4.5 1.425-4.844-.323-8.718.9-11.213 3.539C.334 7.737-.246 11.515.085 14.128c.763 5.655 5.191 8.631 9.081 9.532.993.229 1.974.34 2.923.34 3.344 0 6.297-1.381 7.946-3.85a.24.24 0 0 0-.372-.3c-3.411 3.527-9.002 4.134-13.296 1.444-4.485-2.81-6.202-8.41-3.91-12.749C4.741 4.221 8.801 2.362 13.888 3.31c.056.01.115 0 .165-.029l.335-.197c.926-.546 1.961-1.157 2.873-1.279l-.694 1.993a.243.243 0 0 0 .02.202l6.082 10.192c-.193 2.028-1.706 2.506-2.226 2.611-.287-.645-.814-1.364-2.306-2.803-.422-.407-1.21-.941-2.124-1.56-2.364-1.601-5.937-4.02-5.391-5.984a.239.239 0 0 0-.165-.295z", 90),
    "chess-com": ("M12 0a3.85 3.85 0 0 0-3.875 3.846A3.84 3.84 0 0 0 9.73 6.969l-2.79 1.85c0 .622.144 1.114.434 1.649H9.83c-.014.245-.014.549-.014.925 0 .025.003.048.006.071-.064 1.353-.507 3.472-3.62 5.842-.816.625-1.423 1.495-1.806 2.533a.33.33 0 0 0-.045.084 8.124 8.124 0 0 0-.39 2.516c0 .1.216 1.561 8.038 1.561s8.038-1.46 8.038-1.561c0-2.227-.824-4.048-2.24-5.133-4.034-3.08-3.586-5.74-3.644-6.838h2.458c.29-.535.434-1.027.434-1.649l-2.79-1.836a3.86 3.86 0 0 0 1.604-3.123A3.873 3.873 0 0 0 13.445.275c-.004-.002-.01.004-.015.004A3.76 3.76 0 0 0 12 0Z", 86),
}
SCALES = {"S": (696, 0.79), "M": (1126, 1), "L": (1556, 1.28)}  # Grundlinie in Apples Vorlage, Größe
COLUMNS = {"Regular": 1403, "Semibold": 1993}  # Ein Logo wird bei fetter Schrift nicht fetter.
CAP_HEIGHT = 70.459
MARGIN = 8


def curves(outline):
    """Bögen als kubische Kurven: Die lassen sich verschieben und vergrößern, ohne sie neu zu rechnen."""
    path = parse_path(outline)
    path.approximate_arcs_with_cubics()
    assert not any(isinstance(part, Arc) for part in path)
    return path


def symbol(outline, height):
    """Apples Vorlage für eigene Symbole, siehe „Creating custom symbol images for your app“."""
    guides, shapes = [], []
    for scale, (baseline, _) in SCALES.items():
        for name, y in ("Baseline", baseline), ("Capline", baseline - CAP_HEIGHT):
            guides.append(f'<line id="{name}-{scale}" x1="263" x2="3036" y1="{y:.3f}" y2="{y:.3f}" style="fill:none;stroke:#27AAE1;stroke-width:0.5"/>')
    path = curves(outline)
    left, right, top, bottom = path.bbox()
    middle = complex((left + right) / 2, (top + bottom) / 2)
    for weight, column in COLUMNS.items():
        for scale, (baseline, factor) in SCALES.items():
            zoom = height * factor / (bottom - top)

            def place(point):
                moved = (point - middle) * zoom
                return f"{moved.real:.3f} {moved.imag - CAP_HEIGHT / 2:.3f}"

            half = (right - left) * zoom / 2 + MARGIN * factor
            for side, x in ("left", -half), ("right", half):
                guides.append(f'<line id="{side}-margin-{weight}-{scale}" x1="{column + x:.3f}" x2="{column + x:.3f}" '
                              f'y1="{baseline - 95.2:.3f}" y2="{baseline + 24.1:.3f}" style="fill:none;stroke:#00AEEF;stroke-width:0.5"/>')
            data = f"M{place(path[0].start)}" + "".join("LC"[len(part.bpoints()) == 4] + " ".join(place(point) for point in part.bpoints()[1:]) for part in path) + "Z"
            shapes.append(f'<g id="{weight}-{scale}" transform="matrix(1 0 0 1 {column} {baseline})"><path d="{data}"/></g>')
    return "\n".join([
        '<?xml version="1.0" encoding="UTF-8"?>',
        '<svg version="1.1" xmlns="http://www.w3.org/2000/svg" width="3300" height="2200">',
        '<g id="Notes"><text id="template-version" transform="matrix(1 0 0 1 3036 1933)" style="font-size:13;text-anchor:end">Template v.3.0</text></g>',
        '<g id="Guides">', *guides, "</g>", '<g id="Symbols">', *shapes, "</g>", "</svg>", ""])


for name, (outline, height) in LOGOS.items():
    target = ASSETS / f"{name}.symbolset"
    target.mkdir(parents=True, exist_ok=True)
    contents = {"symbols": [{"filename": f"{name}.svg", "idiom": "universal"}], "info": {"author": "xcode", "version": 1}}
    (target / "Contents.json").write_text(json.dumps(contents, indent=2) + "\n")
    (target / f"{name}.svg").write_text(symbol(outline, height))
