#!/usr/bin/env python3
"""Erzeugt alle Bilder der Einführung in App/Assets.xcassets/Intro, dazu den Grund für den Film einer Partie.

Aufruf: pip install bpy numpy pillow pillow-heif && scripts/intro-pictures/build.py [grund] [karte ...]
Ohne Angabe entsteht alles, das dauert rund zehn Minuten. „grund“ sind Verlauf und Licht, „film“ ist beides hochkant für den Film, die Karten stehen in scene.py.
Sieht die App inzwischen anders aus, zuerst die Bildschirme der Telefone erneuern: phones.py.
Die Glühbirne (intro-bulb) ist gezeichnet und entsteht nicht hier.
"""
import json
import pathlib
import subprocess
import sys
import tempfile

from PIL import Image
from pillow_heif import register_heif_opener

from grund import film, ground, light

HERE = pathlib.Path(__file__).resolve().parent
TARGET = HERE.parent.parent / "App/Assets.xcassets/Intro"
CARDS = {"titel": "title", "brett": "board", "brett-an": "board-lit", "gegner": "opponents", "zuzweit": "together", "online": "lichess"}
register_heif_opener()


def put(name, image, kind="heic", **options):
    folder = TARGET / f"intro-{name}.imageset"
    folder.mkdir(parents=True, exist_ok=True)
    file = f"intro-{name}.{kind}"
    image.save(folder / file, **options)
    content = {"images": [{"filename": file, "idiom": "universal", "scale": "3x"}], "info": {"author": "xcode", "version": 1}}
    (folder / "Contents.json").write_text(json.dumps(content, indent=2) + "\n")


for name in sys.argv[1:] or ["grund", "film", *CARDS]:
    if name == "grund":
        put("ground", ground(440, 345), quality=65)
        # Als PNG, damit der weiche Rand keine Stufen bekommt.
        put("light", light(440, 345).resize((1320, 1035), Image.BICUBIC), "png", optimize=True)
        continue
    if name == "film":
        put("film", film(), quality=65)
        continue
    with tempfile.TemporaryDirectory() as folder:
        picture = pathlib.Path(folder) / "bild.png"
        subprocess.run([sys.executable, str(HERE / "scene.py"), name, str(picture)], check=True)
        put(CARDS[name], Image.open(picture).convert("RGBA"), quality=82)
