#!/usr/bin/env python3
"""Macht aus den Bildern der CI die Bildschirme der Telefone (`screens/`), danach build.py starten.

Aufruf: scripts/intro-pictures/phones.py <Ordner mit telefon-*-dunkel.png>
Die Bilder entstehen in jedem Pull-Request, der etwas in diesem Ordner ändert, und kommen mit scripts/show-pictures.py.
Sie stammen vom iPhone 13 mini. Auf den gerenderten Telefonen sitzt oben die Dynamic Island, deshalb kommt ihre Statuszeile aus `screens/status.png`.
"""
import pathlib
import sys

from PIL import Image

SCREENS = pathlib.Path(__file__).resolve().parent / "screens"
SIZE = (1124, 2436)
NAMES = {"start": "start", "partie": "spiel", "anna": "anna", "ben": "ben", "online": "online", "details": "details"}

status = Image.open(SCREENS / "status.png").convert("RGB")
for source, target in NAMES.items():
    screen = Image.open(pathlib.Path(sys.argv[1]) / f"telefon-{source}-dunkel.png").convert("RGB").resize(SIZE, Image.LANCZOS)
    screen.paste(status, (0, 0))
    screen.save(SCREENS / f"{target}.jpg", quality=92)
