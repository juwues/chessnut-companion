---
name: app-icon
description: App-Icon entwerfen, ändern, rendern oder einbauen (App/AppIcon.icon, Icon Composer, ictool, Liquid Glass, FilmIcon). Vor jeder Arbeit am Icon oder Logo der App laden, statt den Weg neu zu erkunden.
---

# App-Icon

Das Icon ist ein 3D-Bild aus Blender: zwei Springer auf einem Brett, das selbst das Icon ist. Motiv, Material, Licht und Farben stehen in `scripts/icon_scene.py`, Ablage und Vorschau in `scripts/app-icon.py`. Nicht neu recherchieren, kein Zeichenprogramm nötig. Die Bilder in `App/AppIcon.icon` nie von Hand ändern.

Zuerst im Projektgedächtnis `/channel_private/app-icon.md` lesen: gültige Entscheidung, Geschmack, Verworfenes.

## Ablauf für eine Änderung

1. **Einrichten:** `python3 -m venv /tmp/icon && /tmp/icon/bin/pip -q install bpy numpy scipy shapely scikit-image pillow`, danach das Skript mit `/tmp/icon/bin/python` aufrufen. Ein Rechner ohne Grafikkarte genügt.
2. **Ändern:** Maße in `Design`, Farben in `PALETTES`, der Springer in `NECK`, `HEAD` und `knight()`. Fassungen zum Vergleichen kurz in `VARIANTS` eintragen, zum Beispiel `"a": dict(squares=8)`.
3. **Ansehen (30 Sekunden je Fassung):** `entwurf --schnell`, dann `zeigen flach.png`. Das reicht für Form, Farbe und Lesbarkeit in 60, 40 und 29 Punkt. Hier iterieren, nicht bei GitHub.
4. **Mit Apples Darstellungen ansehen (rund 1 Minute, wenn ein Rechner frei ist):** `entwurf` ohne `--schnell` im Hintergrund (4 Minuten), `icon-entwurf/` auf dem eigenen Zweig committen und pushen, solange noch kein Pull-Request offen ist. Das startet den Lauf „Icon-Vorschau“. `holen glanz.png` wartet bis zu 50 Sekunden (sonst noch einmal aufrufen) und baut die Übersicht aller sechs Darstellungen, die einzelnen Bilder liegen im Ordner daneben. Selbst ansehen, auch vergrößert an den Kanten.
5. **Einbauen:** gewählte Fassung als Standard in `Design` und `PALETTES` übernehmen, `VARIANTS` wieder nur `aktuell`. Dann `entwurf`, `einbauen` und `film <Ordner>/aktuell-Default.png`, sonst zeigt der geteilte Film das alte Icon.
6. **Aufräumen:** `git rm -r icon-entwurf`, es darf nicht in main. Pull-Request, Tests, Merge.
7. **Festhalten:** Entscheidung und Verworfenes ins Projektgedächtnis, die Bilder in die Projektdateien.

## Ein neues Motiv

`render()` und was es aufstellt ersetzen, Brett, Holz, Keramik und Licht bleiben. Alle Figuren der App gibt es in `table-board.py`. Erst zwei bis vier Motive nur in einer Größe zeigen, Feinschliff nach der Wahl.

Was Apple verlangt und was sich bewährt hat:
- 1024 × 1024, volle Fläche, deckend, keine eigene Rundung. Bis zu den Ecken läuft das Holz weiter (`fill_corners`).
- Eine einzige Ebene ohne Glas, Glanz und Schatten von Apple: Das alles ist schon im Bild und läge sonst doppelt darauf. Den schmalen Lichtrand um das ganze Icon setzt iOS trotzdem.
- Je Darstellung ein Bild: hell, `dark` und `tinted`. Bei getönt und klar zählt nur die Helligkeit, deshalb steht jede Figur auf der Hälfte mit dem größten Unterschied: Elfenbein auf Grün, Grün auf Elfenbein.
- Nichts in den Hintergrund (`fill`) legen: Bei getönt und klar ersetzt iOS ihn.
- Wenige große Formen. Was in 29 Punkt nicht zu erkennen ist, weglassen. Ebene, geschnitzte Flächen bleiben klein lesbar, feine Schnitzereien werden zu Flimmern.
- Keine fremden Figurensätze übernehmen, die Formen sind selbst modelliert.

## Fallstricke

- **Zu ausgerichtet:** Spitzen und Kanten einer Figur nie genau auf eine Feldlinie setzen, das wirkt künstlich.
- **Dunkle Figur auf dunklem Feld** geht klein unter, auch mit Glanz. Auf die helle Hälfte stellen.
- **Graues Elfenbein oder graues Grün:** Der Himmel spiegelt sich. Flächen matter machen oder den warmen Schein von vorn heben, nicht die Farbe nachziehen.
- **Gebogene Feldlinien:** Die Fase zieht Ecken ein, wenn eine Kante zu wenige Punkte hat (`segmentize` in `slab`).
- **Nur Schlüssel aus Icon Composer 1.** `features`, `specular-highlight-placement` und Brechung aus Icon Composer 2 lehnt Xcode 26 ganz ab, und damit baut die CI. Auch `color-space-for-untagged-svg-colors: "srgb"` lehnt ictool ab.
- **Farben:** Bilder von ictool sind in Display P3. `holen` und `film` wandeln sie nach sRGB, wer sie anders verwendet, muss das selbst tun.
- **Lichtrand bei GitHub ist der von iOS 26.** iOS 27 zeichnet ihn schmaler und weiter außen.

## Darstellung von iOS 27

Nur nötig, wenn sich Ebenen oder der Rand ändern. Auf dem Mac mit Xcode 27: `python3 scripts/app-icon.py rendern <Ordner>`, die Bilder über die Ordnerfreigabe holen und mit `uebersicht <Ordner> bild.png` zusammenstellen. `ictool` stürzt in der Sandbox ab (kein Zugriff auf die Grafikkarte) und braucht je Lauf die Bestätigung des Nutzers, also alle Fassungen in einem Lauf.

Getönt und klar vor dem eigenen Hintergrundbild lassen sich nur auf dem echten iPhone beurteilen. Das offen dazusagen.
