#!/usr/bin/env python3
"""Zeichnet das App-Icon als Icon-Composer-Datei, zeigt Entwürfe und rendert sie mit Apples Glanz.

    pip install shapely pillow
    scripts/app-icon.py entwurf             alle Fassungen aus VARIANTS nach icon-entwurf/
    scripts/app-icon.py zeigen bild.png     Entwürfe nebeneinander, flach, sofort (oder Pfade zu .icon-Ordnern angeben)
    scripts/app-icon.py holen bild.png      nach dem Push: Bilder mit Glanz von GitHub holen, als Übersicht
    scripts/app-icon.py einbauen            Fassung „aktuell“ nach App/AppIcon.icon
    scripts/app-icon.py film hell.png       FilmIcon aus dem gerenderten hellen Bild erneuern
    scripts/app-icon.py rendern ziel/       nur auf einem Mac mit Xcode: alle Darstellungen mit Apples ictool
    scripts/app-icon.py uebersicht ziel/ bild.png   Übersicht aus diesen Bildern

Ablauf, Vorgaben von Apple und Fallstricke stehen im Skill `app-icon` (.claude/skills/app-icon/SKILL.md).
"""
import io
import json
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile
import time
import zipfile
from dataclasses import dataclass, field

ROOT = pathlib.Path(__file__).resolve().parent.parent
APP_ICON = ROOT / "App/AppIcon.icon"
FILM_ICON = ROOT / "App/Assets.xcassets/FilmIcon.imageset/film-icon.png"
DRAFTS = ROOT / "icon-entwurf"
SIZE = 1024
CENTER = SIZE / 2
APPEARANCES = ("hell", "dark", "tinted")  # „hell“ ist der Grundwert in icon.json
RENDITIONS = {"Default": "Hell", "Dark": "Dunkel", "TintedLight": "Getönt hell", "TintedDark": "Getönt dunkel",
              "ClearLight": "Klar hell", "ClearDark": "Klar dunkel"}
SMALL = (60, 40, 29)  # Startbildschirm, Suche, Einstellungen

# --- Gestaltung: hier ändern ------------------------------------------------------------------------------------------

# Farben je Darstellung, jeweils oben und unten im Verlauf (Felder: helles und dunkles Feld).
COLORS = {
    "hell": dict(green=("#458B67", "#327253"), cream=("#FCF6E6", "#EFE2C3"), wood=("#C28D5C", "#9F6A41"),
                 side=("#7D4C2C", "#54321B"), pawn=("#FFFFFF", "#F1E4C8"), king=("#2F7350", "#1B5238")),
    "dark": dict(green=("#2C6147", "#214D38"), cream=("#D9CDB0", "#C6B791"), wood=("#7A5232", "#5A3A22"),
                 side=("#4B2E19", "#35200F"), pawn=("#FBF4E4", "#DCCBA6"), king=("#1F5B3C", "#0D3221")),
    # Getönt färbt iOS selbst ein, es zählt nur die Helligkeit.
    "tinted": dict(green=("#6A6A6A", "#525252"), cream=("#F0F0F0", "#D6D6D6"), wood=("#A6A6A6", "#868686"),
                   side=("#7A7A7A", "#626262"), pawn=("#FFFFFF", "#F2F2F2"), king=("#262626", "#0A0A0A")),
}


@dataclass(frozen=True)
class Design:
    """Maße in Pixeln des 1024er-Bildes. Für eine Variante nur nennen, was anders ist."""
    king_shift: float = 45  # König nach rechts. 45 zeigt genau den ganzen Kreuzbalken, mehr macht nur den Balken plump.
    cross_half: float = 48  # halbe Breite des Kreuzbalkens, in Einheiten der Figur
    cross_arm: float = 104
    figure_scale: float = 0.94
    figure_foot: float = 1050  # unter dem Bildrand, der Fuß läuft aus dem Icon
    figure_rounding: float = 11  # Apple rät von scharfen Ecken ab
    board_side: float = 84  # sichtbare Höhe des Bretts unten
    margins: tuple = (68, 62, 72)  # Rahmen seitlich, oben, unten
    field_radius: float = 150
    squares: int = 4
    colors: dict = field(default_factory=dict)  # etwa {"hell": {"king": ("#…", "#…")}}

    def palette(self, appearance):
        return COLORS[appearance] | self.colors.get(appearance, {})


# „aktuell“ ist das Icon der App. Varianten zum Vergleichen kurz daneben eintragen: "a": Design(king_shift=60)
VARIANTS = {"aktuell": Design()}

# Umrisse der rechten Hälfte: x ab der Mittelachse, y von 0 (Spitze) bis 1000 (Boden). Selbst gezeichnet.
FOOT = "M0 1000 L250 1000 C264 1000 272 990 272 974 L272 936 C272 906 246 896 226 880 "
PAWN = FOOT + ("C150 820 98 740 86 616 L140 616 C158 616 158 572 140 572 L88 572 "
               "C128 540 148 498 148 452 C148 370 82 304 0 304")


def king(half, arm, top=54, bottom=112):
    return FOOT + (f"C150 810 104 640 94 436 L150 436 C168 436 168 392 150 392 L104 392 "
                   f"C108 330 146 262 172 206 C124 174 82 164 {half} 159 "
                   f"L{half} {bottom} L{arm} {bottom} L{arm} {top} L{half} {top} L{half} 0 L0 0")


# --- Formen -----------------------------------------------------------------------------------------------------------

def outline(path):
    """Tastet einen Pfad aus M, L und C in Punkte ab."""
    points = []
    for command, numbers in re.findall(r"([MLC])([^MLC]*)", path):
        n = [float(v) for v in numbers.split()]
        if command in "ML":
            points.append((n[0], n[1]))
            continue
        x, y = points[-1]
        for k in range(1, 33):
            u = k / 32
            v = 1 - u
            points.append(tuple(v**3 * s + 3 * v * v * u * a + 3 * v * u * u * b + u**3 * e
                                for s, a, b, e in ((x, n[0], n[2], n[4]), (y, n[1], n[3], n[5]))))
    return points


def figure(path, design, side, shift=0):
    """Eine Figur, an der Brettmitte abgeschnitten. side: 1 rechts, -1 links; shift rückt ihre Achse nach außen."""
    from shapely.geometry import Polygon, box
    half = outline(path)
    # Die ganze Figur runden, sonst würde auch die Schnittkante rund.
    shape = Polygon(half + [(-x, y) for x, y in reversed(half)]).buffer(0)
    r = design.figure_rounding
    shape = shape.buffer(r, quad_segs=24).buffer(-2 * r, quad_segs=24).buffer(r, quad_segs=24)
    cut = -shift / design.figure_scale
    if shift:  # Balken an der Schnittkante gerade, sonst blitzt an seinen Rundungen das Brett durch.
        shape = shape.union(box(cut, 0, 0, 300))
    shape = shape.intersection(box(cut, -50, 600, 1100))
    if shape.geom_type != "Polygon":
        shape = max(shape.geoms, key=lambda part: part.area)
    s, foot = design.figure_scale, design.figure_foot
    return Polygon([(CENTER + side * (shift + x * s), foot - 1000 * s + y * s) for x, y in shape.exterior.coords])


def rounded(x0, y0, x1, y1, radius):
    from shapely.geometry import box
    return box(x0 + radius, y0 + radius, x1 - radius, y1 - radius).buffer(radius, quad_segs=48)


def path(shape, fill):
    parts = [shape] if shape.geom_type == "Polygon" else shape.geoms
    d = " ".join("M" + " L".join(f"{x:.2f} {y:.2f}" for x, y in p.simplify(0.02).exterior.coords[:-1]) + " Z" for p in parts)
    return f'<path d="{d}" fill="{fill}"/>'


def svg(body, gradient=None):
    """gradient: (Name, (oben, unten), x1, y1, x2, y2)"""
    defs = ""
    if gradient:
        name, (start, stop), x1, y1, x2, y2 = gradient
        defs = (f'<defs><linearGradient id="{name}" x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}" gradientUnits="userSpaceOnUse">'
                f'<stop offset="0" stop-color="{start}"/><stop offset="1" stop-color="{stop}"/></linearGradient></defs>')
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{SIZE}" height="{SIZE}" viewBox="0 0 {SIZE} {SIZE}">'
            f"{defs}{body}</svg>\n")


def layers(design, colors):
    """Die Ebenen als flache, deckende SVGs. Glanz und Schatten macht iOS."""
    from shapely.geometry import box
    n = design.squares
    side, top, bottom = design.margins
    height = SIZE - design.board_side
    board = rounded(side, top, SIZE - side, height - bottom, design.field_radius)
    dx, dy = (SIZE - 2 * side) / n, (height - top - bottom) / n

    def dark_squares(columns, fill):
        return "".join(path(box(side + c * dx, top + r * dy, side + (c + 1) * dx, top + (r + 1) * dy).intersection(board), fill)
                       for r in range(n) for c in columns if (r + c) % 2)

    # Erst die ganze Hälfte, dann die dunklen Felder darauf: So bleiben zwischen den Feldern keine Haarlinien.
    squares = (path(board.intersection(box(0, 0, CENTER, SIZE)), colors["green"][0])
               + dark_squares(range(n // 2), colors["green"][1])
               + path(board.intersection(box(CENTER, 0, SIZE, SIZE)), colors["cream"][0])
               + dark_squares(range(n // 2, n), colors["cream"][1]))
    # Das Holz ist breiter als das Icon, sonst beginnt seine Glanzkante am Rand mit einem hellen Punkt.
    wood = rounded(-16, -400, SIZE + 16, height, 246)
    king_shape = figure(king(design.cross_half, design.cross_arm), design, 1, design.king_shift)
    return {
        "0-seite": svg(path(box(0, 0, SIZE, SIZE), "url(#s)"), ("s", colors["side"], 0, 860, 0, SIZE)),
        "1-brett": svg(path(wood, "url(#h)"), ("h", colors["wood"], 0, 0, 0, height)),
        "2-felder": svg(squares),
        "3-bauer": svg(path(figure(PAWN, design, -1), "url(#b)"), ("b", colors["pawn"], 0, 390, 0, SIZE)),
        "4-koenig": svg(path(king_shape, "url(#k)"), ("k", colors["king"], 430, 180, 790, 900)),
    }


# --- Icon-Composer-Datei ----------------------------------------------------------------------------------------------

def group(names, specular=True, shadow=0.5):
    """names: {Ebene: Glas ja oder nein}, vorderste zuerst."""
    def images(name):
        return [{"value": f"{name}-hell.svg"}] + [{"appearance": a, "value": f"{name}-{a}.svg"} for a in APPEARANCES[1:]]
    return {"specular": specular,
            "shadow": {"kind": "neutral" if shadow else "none", "opacity": shadow},
            "translucency": {"enabled": False, "value": 0},
            "layers": [{"name": n, "image-name-specializations": images(n), "glass": glass} for n, glass in names.items()]}


# Von vorn nach hinten, höchstens vier Gruppen.
GROUPS = [
    group({"4-koenig": True}, specular=False),  # Seine Glanzkante stünde als heller Strich vor dem Brett.
    group({"3-bauer": True}),
    group({"2-felder": False}, specular=False, shadow=0),
    group({"1-brett": True, "0-seite": False}, shadow=0),  # Die Seite als Ebene: Den Hintergrund ersetzt iOS bei getönt und klar.
]


def write_icon(target, design):
    def background(appearance):
        def color(value):
            return "srgb:" + ",".join(f"{int(value[i:i + 2], 16) / 255:.5f}" for i in (1, 3, 5)) + ",1.00000"
        return {"linear-gradient": [color(c) for c in design.palette(appearance)["side"]],
                "orientation": {"start": {"x": 0.5, "y": 0.84}, "stop": {"x": 0.5, "y": 1}}}

    shutil.rmtree(target, ignore_errors=True)
    (target / "Assets").mkdir(parents=True)
    for appearance in APPEARANCES:
        for name, content in layers(design, design.palette(appearance)).items():
            (target / "Assets" / f"{name}-{appearance}.svg").write_text(content)
    document = {
        "fill-specializations": [{"value": background("hell")}]
        + [{"appearance": a, "value": background(a)} for a in APPEARANCES[1:]],
        "groups": GROUPS,
        "supported-platforms": {"squares": "shared"},
    }
    (target / "icon.json").write_text(json.dumps(document, indent=2, ensure_ascii=False))


# --- Ansehen ----------------------------------------------------------------------------------------------------------

STYLE = """<style>body{margin:0;background:#DDE3EA;font:500 17px Inter,Helvetica,Arial,sans-serif;color:#1C1B19}
.row{display:flex;gap:44px;padding:44px}.col{width:340px;text-align:center}h2{font-size:22px;margin:16px 0}
.line{display:flex;gap:20px;justify-content:center;align-items:end;margin:0 0 22px}.icon{position:relative;overflow:hidden;flex:none}
.icon img{position:absolute;inset:0;width:100%;height:100%}figure{margin:0}figcaption{font-size:13px;margin-top:6px}</style>"""


def screenshot(html, width, height, target):
    chrome = next((c for c in ("/opt/pw-browsers/chromium", shutil.which("chromium"), shutil.which("google-chrome"),
                               "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome") if c and pathlib.Path(c).exists()), None)
    if not chrome:
        sys.exit("Kein Chromium gefunden.")
    with tempfile.TemporaryDirectory() as folder:
        page = pathlib.Path(folder) / "seite.html"
        page.write_text(STYLE + html)
        subprocess.run([chrome, "--headless", "--no-sandbox", "--hide-scrollbars", "--disable-background-networking",
                        "--disable-component-update", "--force-device-scale-factor=2",
                        "--allow-file-access-from-files", f"--window-size={width},{height}",
                        f"--screenshot={pathlib.Path(target).resolve()}", page.as_uri()], check=True, capture_output=True)
    print(target)


def flat(icon, appearance, width):
    """Setzt die Ebenen einer beliebigen .icon-Datei aus Bildern übereinander, ohne Glanz und Schatten."""
    document = json.loads((icon / "icon.json").read_text())
    html = ""
    for item in reversed([layer for g in document["groups"] for layer in g["layers"]]):
        images = item.get("image-name-specializations") or [{"value": item["image-name"]}]
        name = next((i["value"] for i in images if i.get("appearance") == appearance), images[0]["value"])
        html += f'<img src="{(icon / "Assets" / name).resolve().as_uri()}">'
    return f'<div class="icon" style="width:{width}px;height:{width}px;border-radius:{width * 0.225}px">{html}</div>'


def show(target, icons):
    icons = [pathlib.Path(i) for i in icons] or sorted(DRAFTS.glob("*.icon")) or [APP_ICON]
    columns = "".join(
        f'<div class="col">{flat(i, "hell", 340)}<h2>{i.stem}</h2>'
        f'<div class="line">{"".join(flat(i, "hell", s) for s in SMALL)}</div>'
        f'<div class="line">{flat(i, "dark", 110)}{flat(i, "tinted", 110)}</div></div>' for i in icons)
    screenshot(f'<div class="row">{columns}</div>', len(icons) * 384 + 44, 680, target)


# --- Glanz von Apple --------------------------------------------------------------------------------------------------

def render(target):
    """Rendert Entwürfe, sonst das Icon der App, mit dem neuesten ictool auf diesem Mac."""
    inside = "Contents/Applications/Icon Composer.app/Contents/Executables/ictool"
    tools = [p / inside for p in pathlib.Path("/Applications").glob("Xcode*.app") if (p / inside).exists()]
    if not tools:
        sys.exit("Kein Xcode mit Icon Composer gefunden.")
    tool = max(tools, key=lambda t: [int(n) for n in re.findall(r"\d+", t.parts[2])])
    print(tool, subprocess.run([tool, "--version"], capture_output=True, text=True).stdout)
    target.mkdir(parents=True, exist_ok=True)
    failed = False
    for icon in sorted(DRAFTS.glob("*.icon")) or [APP_ICON]:
        jobs = [(r, SIZE, 1, r) for r in RENDITIONS] + [(f"klein{s}", s, 3, "Default") for s in SMALL]
        for name, size, scale, rendition in jobs:
            result = subprocess.run([tool, icon, "--export-image", "--output-file", target / f"{icon.stem}-{name}.png",
                                     "--platform", "iOS", "--rendition", rendition, "--width", str(size), "--height", str(size),
                                     "--scale", str(scale)], capture_output=True, text=True)
            if result.returncode:
                failed = True
                print(f"Fehler {icon.stem} {name}: {(result.stdout + result.stderr).strip()[-400:]}")
    sys.exit(failed)


def srgb(file):
    """ictool schreibt Display P3."""
    from PIL import Image, ImageCms
    image = Image.open(file)
    profile = image.info.get("icc_profile")
    image = image.convert("RGBA")
    if profile:
        alpha = image.getchannel("A")
        image = ImageCms.profileToProfile(image.convert("RGB"), ImageCms.ImageCmsProfile(io.BytesIO(profile)),
                                          ImageCms.createProfile("sRGB")).convert("RGBA")
        image.putalpha(alpha)
    return image


def overview(folder, target):
    """Übersicht aus den Bildern von `render`."""
    names = sorted(p.name.removesuffix("-Default.png") for p in folder.glob("*-Default.png"))
    for file in folder.glob("*.png"):
        srgb(file).save(file)

    def picture(name, kind, width):
        return f'<img src="{(folder / f"{name}-{kind}.png").resolve().as_uri()}" width="{width}">'
    columns = "".join(
        f'<div class="col">{picture(n, "Default", 340)}<h2>{n}</h2>'
        f'<div class="line">{"".join(picture(n, f"klein{s}", s) for s in SMALL)}</div>'
        + "".join('<div class="line">' + "".join(f"<figure>{picture(n, r, 150)}<figcaption>{RENDITIONS[r]}</figcaption></figure>"
                                                 for r in pair) + "</div>"
                  for pair in (("Dark", "TintedDark"), ("TintedLight", "ClearLight"), ("ClearDark",))) + "</div>" for n in names)
    screenshot(f'<div class="row">{columns}</div>', len(names) * 384 + 44, 1150, target)


def fetch(target):
    """Wartet auf den Lauf „Icon-Vorschau“ zum letzten Commit und holt seine Bilder."""
    def run(*command):
        return subprocess.run(command, check=True, capture_output=True, cwd=ROOT).stdout
    head = run("git", "rev-parse", "HEAD").decode().strip()
    remote = run("git", "remote", "get-url", "origin").decode().strip()
    api = "repos/" + "/".join(re.split(r"[/:]", remote.removesuffix(".git"))[-2:]) + "/actions"
    deadline = time.monotonic() + 50
    while True:
        runs = json.loads(run("gh", "api", f"{api}/runs?head_sha={head}"))["workflow_runs"]
        found = next((r for r in runs if r["name"] == "Icon-Vorschau"), None)
        if found and found["status"] == "completed":
            break
        if time.monotonic() > deadline:
            sys.exit(f"Noch nicht fertig: {found['status'] if found else 'kein Lauf zu diesem Commit'}. Gleich noch einmal aufrufen.")
        time.sleep(6)
    artifacts = json.loads(run("gh", "api", f"{api}/runs/{found['id']}/artifacts"))["artifacts"]
    if not artifacts:
        sys.exit(f"Lauf ohne Bilder ({found['conclusion']}): {found['html_url']}")
    folder = pathlib.Path(target).with_suffix("")
    shutil.rmtree(folder, ignore_errors=True)
    zipfile.ZipFile(io.BytesIO(run("gh", "api", f"{api}/artifacts/{artifacts[0]['id']}/zip"))).extractall(folder)
    if found["conclusion"] != "success":
        print(f"Achtung, der Lauf meldet {found['conclusion']}: {found['html_url']}")
    overview(folder, target)


def main():
    command, *rest = sys.argv[1:] or [""]
    if command == "entwurf":
        shutil.rmtree(DRAFTS, ignore_errors=True)
        for name, design in VARIANTS.items():
            write_icon(DRAFTS / f"{name}.icon", design)
    elif command == "einbauen":
        write_icon(APP_ICON, VARIANTS["aktuell"])
    elif command == "zeigen" and rest:
        show(rest[0], rest[1:])
    elif command == "holen" and rest:
        fetch(rest[0])
    elif command == "film" and rest:
        from PIL import Image
        srgb(rest[0]).resize((252, 252), Image.LANCZOS).save(FILM_ICON, optimize=True)
    elif command == "uebersicht" and len(rest) == 2:
        overview(pathlib.Path(rest[0]), rest[1])
    elif command == "rendern" and rest:
        render(pathlib.Path(rest[0]))
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
