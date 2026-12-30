---
name: app-icon
description: App-Icon entwerfen, ändern, rendern oder einbauen (App/AppIcon.icon, Icon Composer, ictool, Liquid Glass, FilmIcon). Vor jeder Arbeit am Icon oder Logo der App laden, statt den Weg neu zu erkunden.
---

# App-Icon

Alles steckt in `scripts/app-icon.py`: Formen, Farben, Icon-Composer-Datei, Vorschau. Nicht neu recherchieren, kein Zeichenprogramm nötig. Das Skript erzeugt `App/AppIcon.icon` Byte für Byte, also nie die SVGs von Hand ändern.

Zuerst im Projektgedächtnis `/channel_private/app-icon.md` lesen: gültige Entscheidung, Geschmack, Verworfenes.

## Ablauf für eine Änderung

1. **Einrichten:** `python3 -m venv /tmp/icon && /tmp/icon/bin/pip -q install shapely pillow`, danach das Skript mit `/tmp/icon/bin/python` aufrufen.
2. **Ändern:** Farben in `COLORS`, Maße in `Design`, Umrisse in `PAWN` und `king()`. Fassungen zum Vergleichen kurz in `VARIANTS` eintragen, zum Beispiel `"a": Design(cross_half=56)`. Mit `colors=` lassen sich Farben je Fassung überschreiben.
3. **Flach ansehen (1 Sekunde):** `entwurf`, dann `zeigen flach.png`. Das reicht für Form, Farbe und Lesbarkeit in 60, 40 und 29 Punkt. Hier iterieren, nicht bei GitHub.
4. **Mit Glanz ansehen (rund 1 Minute, wenn ein Rechner frei ist):** `icon-entwurf/` auf dem eigenen Zweig committen und pushen, solange noch kein Pull-Request offen ist. Das startet den Lauf „Icon-Vorschau“. `holen glanz.png` wartet bis zu 50 Sekunden (sonst noch einmal aufrufen) und baut die Übersicht aller sechs Darstellungen, die einzelnen Bilder liegen im Ordner daneben. Selbst ansehen, auch vergrößert an den Kanten.
5. **Einbauen:** gewählte Fassung als `Design`-Standard und in `COLORS` übernehmen, `VARIANTS` wieder nur `aktuell`. Dann `einbauen` und `film <Ordner>/<Name>-Default.png`, sonst zeigt der geteilte Film das alte Icon.
6. **Aufräumen:** `git rm -r icon-entwurf`, es darf nicht in main. Pull-Request, Tests, Merge.
7. **Festhalten:** Entscheidung und Verworfenes ins Projektgedächtnis, die Bilder in die Projektdateien.

## Ein neues Motiv

Den Teil `layers()` und `GROUPS` ersetzen, der Rest bleibt. Erst zwei bis vier Motive nur in einer Größe zeigen, Feinschliff nach der Wahl.

Was Apple verlangt und was sich bewährt hat:
- 1024 × 1024, volle Fläche, keine eigene Rundung oder Maske. Flache, deckende Ebenen als SVG, ohne gezeichneten Glanz, Schatten oder Unschärfe: Das macht iOS, und Nachgemachtes wirkt doppelt.
- Höchstens vier Gruppen, die vorderste steht in `icon.json` zuerst. Je Ebene ein Bild für hell, `dark` und `tinted`. Bei getönt zählt nur die Helligkeit.
- Glas (`glass`) für Körper wie Figuren und Brett, nicht für flache Muster. Ecken leicht runden.
- Wichtiges nie in den Hintergrund legen: Bei getönt und klar ersetzt iOS ihn. Deshalb ist die Brettseite eine eigene Ebene.
- Wenige große Formen mit starkem Hell-Dunkel-Unterschied. Was in 29 Punkt nicht zu erkennen ist, weglassen.
- Keine fremden Figurensätze übernehmen, die Umrisse sind selbst gezeichnet.

## Fallstricke

- **Dunkle Form vor hellem Grund:** Ihre Glanzkante erscheint als heller oder graubeiger Strich. In dieser Gruppe `specular=False`.
- **Heller Punkt am Bildrand:** Dort beginnt eine Glanzkante. Die Form über den Rand hinausziehen.
- **Haarlinien zwischen Flächen:** Flächen unterlegen statt aneinanderstoßen lassen.
- **Nur Schlüssel aus Icon Composer 1.** `features`, `specular-highlight-placement` und Brechung aus Icon Composer 2 lehnt Xcode 26 ganz ab, und damit baut die CI. Auch `color-space-for-untagged-svg-colors: "srgb"` lehnt ictool ab.
- **Farben:** Bilder von ictool sind in Display P3. `holen` und `film` wandeln sie nach sRGB, wer sie anders verwendet, muss das selbst tun.
- **Glanz bei GitHub ist der von iOS 26.** iOS 27 zeichnet die Kante schmaler und weiter außen. Für kleine Änderungen genügt GitHub.

## Darstellung von iOS 27

Nur nötig, wenn sich Glanz, Gruppen oder Kanten ändern. Auf dem Mac mit Xcode 27: `python3 scripts/app-icon.py rendern <Ordner>`, die Bilder über die Ordnerfreigabe holen und mit `uebersicht <Ordner> bild.png` zusammenstellen. `ictool` stürzt in der Sandbox ab (kein Zugriff auf die Grafikkarte) und braucht je Lauf die Bestätigung des Nutzers, also alle Fassungen in einem Lauf.

Getönt und klar vor dem eigenen Hintergrundbild lassen sich nur auf dem echten iPhone beurteilen. Das offen dazusagen.
