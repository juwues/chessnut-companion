#!/usr/bin/env python3
"""Rendert das App-Icon in 3D, legt es als Icon-Composer-Datei ab und zeigt es mit Apples Darstellungen.

    pip install bpy numpy scipy shapely scikit-image pillow
    scripts/app-icon.py entwurf [--schnell]  alle Fassungen aus VARIANTS nach icon-entwurf/ (rund 4 Minuten je Fassung, --schnell 30 Sekunden)
    scripts/app-icon.py zeigen bild.png      Entwürfe nebeneinander, sofort (oder Pfade zu .icon-Ordnern angeben)
    scripts/app-icon.py holen bild.png       nach dem Push: Bilder aller Darstellungen von GitHub holen, als Übersicht
    scripts/app-icon.py einbauen             Entwurf „aktuell“ nach App/AppIcon.icon
    scripts/app-icon.py film hell.png        FilmIcon aus dem gerenderten hellen Bild erneuern
    scripts/app-icon.py rendern ziel/        nur auf einem Mac mit Xcode: alle Darstellungen mit Apples ictool
    scripts/app-icon.py uebersicht ziel/ bild.png   Übersicht aus diesen Bildern

Motiv, Farben und Maße stehen in `icon_scene.py`. Ablauf, Vorgaben von Apple und Fallstricke stehen im Skill `app-icon`
(.claude/skills/app-icon/SKILL.md).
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

ROOT = pathlib.Path(__file__).resolve().parent.parent
APP_ICON = ROOT / "App/AppIcon.icon"
FILM_ICON = ROOT / "App/Assets.xcassets/FilmIcon.imageset/film-icon.png"
DRAFTS = ROOT / "icon-entwurf"
SIZE = 1024
APPEARANCES = ("hell", "dark", "tinted")  # „hell“ ist der Grundwert in icon.json
RENDITIONS = {"Default": "Hell", "Dark": "Dunkel", "TintedLight": "Getönt hell", "TintedDark": "Getönt dunkel",
              "ClearLight": "Klar hell", "ClearDark": "Klar dunkel"}
SMALL = (60, 40, 29)  # Startbildschirm, Suche, Einstellungen

# „aktuell“ ist das Icon der App. Varianten zum Vergleichen kurz daneben eintragen: "a": dict(squares=8), Maße siehe `icon_scene.Design`.
VARIANTS = {"aktuell": {}}


# --- Icon-Composer-Datei ----------------------------------------------------------------------------------------------

def fill_corners(file):
    """Außerhalb des Bretts ist das Bild durchsichtig. iOS schneidet selbst zu und braucht es deckend, also läuft das Holz weiter."""
    import numpy as np
    from PIL import Image
    from scipy.ndimage import binary_erosion, distance_transform_edt
    pixels = np.array(Image.open(file).convert("RGBA"))
    solid = binary_erosion(pixels[..., 3] > 252, iterations=2, border_value=1)
    nearest = distance_transform_edt(~solid, return_distances=False, return_indices=True)
    return Image.fromarray(pixels[nearest[0], nearest[1], :3])


def tinted(image):
    """Getönt und klar färbt iOS selbst ein, es zählt nur die Helligkeit. Etwas mehr Kontrast hält die Figuren auseinander."""
    return image.convert("L").point(lambda value: round(min(max((value / 255 - 0.1) / 0.82, 0), 1) * 255)).convert("RGB")


def write_icon(target, changes, pixels, samples):
    import icon_scene
    shutil.rmtree(target, ignore_errors=True)
    (target / "Assets").mkdir(parents=True)
    with tempfile.TemporaryDirectory() as folder:
        images = {}
        for appearance in APPEARANCES[:2]:
            file = pathlib.Path(folder) / f"{appearance}.png"
            icon_scene.render(icon_scene.Design(**changes), appearance, file, pixels, samples)
            images[appearance] = fill_corners(file)
    images["tinted"] = tinted(images["hell"])
    for appearance, image in images.items():
        image.resize((SIZE, SIZE)).save(target / "Assets" / f"brett-{appearance}.png", optimize=True)
    # Eine einzige Ebene ohne Glas: Licht, Glanz und Schatten sind schon im Bild, Apples Effekte lägen doppelt darauf.
    layer = {"name": "brett", "glass": False, "image-name-specializations":
             [{"value": "brett-hell.png"}] + [{"appearance": a, "value": f"brett-{a}.png"} for a in APPEARANCES[1:]]}
    document = {
        "fill": {"solid": "srgb:0.30000,0.19000,0.12000,1.00000"},
        "groups": [{"specular": False, "shadow": {"kind": "none", "opacity": 0}, "translucency": {"enabled": False, "value": 0}, "layers": [layer]}],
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
    """Setzt die Ebenen einer beliebigen .icon-Datei aus Bildern übereinander, ohne Apples Glanz."""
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
        for name, changes in VARIANTS.items():
            write_icon(DRAFTS / f"{name}.icon", changes, *((512, 16) if "--schnell" in rest else (SIZE, 96)))
    elif command == "einbauen":
        shutil.rmtree(APP_ICON, ignore_errors=True)
        shutil.copytree(DRAFTS / "aktuell.icon", APP_ICON)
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
