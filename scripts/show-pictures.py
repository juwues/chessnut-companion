#!/usr/bin/env python3
"""Holt die Bilder eines Pull-Requests aus der CI und stellt die geänderten Bildschirme neben den Stand in main.

Aufruf: scripts/show-pictures.py <Pull-Request> <Zielordner>
Ergebnis: vorher-nachher.png zum Zeigen, dazu alle Bilder einzeln. Gibt es sie noch nicht, endet das Skript mit 3.
Braucht `gh` und Pillow. Die Bilder macht scripts/pictures.sh, sie liegen schon vor den Tests als Artefakt „bilder“ bereit,
die vermutlich geänderten noch früher als „bilder-zuerst“. Solange es nur die gibt, sagt das Skript es dazu.
"""
import io
import json
import pathlib
import subprocess
import sys
import zipfile

from PIL import Image, ImageChops, ImageDraw, ImageFont

REPOSITORY = "repos/juwues/chessnut-companion"
# Kantenglättung und bewegte Kleinigkeiten zählen nicht als Änderung.
TOLERANCE, SHARE = 24, 0.0005


def api(path):
    return subprocess.run(["gh", "api", f"{REPOSITORY}/{path}"], check=True, capture_output=True).stdout


def artifact(name, matches):
    """Das neueste passende Artefakt, die Liste kommt schon so sortiert."""
    found = json.loads(api(f"actions/artifacts?name={name}&per_page=100"))["artifacts"]
    return next((item for item in found if not item["expired"] and matches(item["workflow_run"])), None)


def pictures(item):
    # Das Archiv kommt aus fremder Hand: nur flache PNG-Namen, nichts wird unter seinem Pfad ausgepackt.
    archive = zipfile.ZipFile(io.BytesIO(api(f"actions/artifacts/{item['id']}/zip")))
    names = [name for name in archive.namelist() if name.endswith(".png") and "/" not in name and "\\" not in name]
    return {name[:-4]: Image.open(io.BytesIO(archive.read(name))).convert("RGB") for name in names}


def is_changed(old, new):
    if old is None or old.size != new.size:
        return True
    histogram = ImageChops.difference(old, new).convert("L").histogram()
    return sum(histogram[TOLERANCE:]) > SHARE * new.width * new.height


def sheet(rows):
    """Je Bildschirm eine Spalte: oben vorher, darunter nachher."""
    width, height, gap, title = 360, max(new.height * 360 // new.width for _, _, new in rows), 24, 44
    canvas = Image.new("RGB", (gap + len(rows) * (width + gap), 2 * (height + title) + gap), "#8a8a8e")
    draw, font = ImageDraw.Draw(canvas), ImageFont.load_default(22)
    for column, (name, old, new) in enumerate(rows):
        x = gap + column * (width + gap)
        for row, (label, image) in enumerate([("vorher", old), ("nachher", new)]):
            y = row * (height + title)
            draw.text((x, y + 10), f"{name}, {label}" if image else f"{name}, neu", fill="white", font=font)
            if image:
                canvas.paste(image.resize((width, image.height * width // image.width)), (x, y + title))
    return canvas


def main(number, target):
    head = json.loads(api(f"pulls/{int(number)}"))["head"]["sha"]
    complete = artifact("bilder", lambda run: run["head_sha"] == head)
    item = complete or artifact("bilder-zuerst", lambda run: run["head_sha"] == head)
    if not item:
        print("Noch keine Bilder zu diesem Stand")
        return 3
    new, base = pictures(item), artifact("bilder", lambda run: run["head_branch"] == "main")
    old = pictures(base) if base else {}
    target = pathlib.Path(target)
    target.mkdir(parents=True, exist_ok=True)
    for name, image in new.items():
        image.save(target / f"{name}.png")
    changed = [(name, old.get(name), image) for name, image in sorted(new.items()) if is_changed(old.get(name), image)]
    if not complete:
        print("Vorab nur die vermutlich geänderten Bildschirme, die übrigen folgen")
    print(f"{len(changed)} von {len(new)} Bildern geändert:", ", ".join(name for name, _, _ in changed) or "keins")
    for part in range(0, len(changed), 6):
        path = target / f"vorher-nachher{'' if part == 0 else f'-{part // 6 + 1}'}.png"
        sheet(changed[part:part + 6]).save(path)
        print(path)
    return 0


if __name__ == "__main__":
    sys.exit(main(*sys.argv[1:]))
