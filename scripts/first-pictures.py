#!/usr/bin/env python3
"""Nennt die Bildschirme, die ein Pull-Request vermutlich verändert, damit ihre Bilder vor allen anderen fertig sind.

Aufruf: scripts/first-pictures.py <Vergleichsstand>, etwa origin/main
Ausgabe: first=<Namen aus scripts/pictures.sh, leer bei der üblichen Reihenfolge>

Nur eine Reihenfolge, fotografiert wird immer alles. Gemeinsames (Design, Brett, Kern) ordnet das Skript bewusst nicht zu:
Das kann jeden Bildschirm treffen. Sonst zählen neue und geänderte Zeilen in pictures.sh und die Dateien hier.
"""
import re
import subprocess
import sys

# Datei ohne Endung → Anfang der Namen in pictures.sh. „$“ meint genau diesen Namen.
SCREENS = {
    "HomeView": "start",
    "Intro(View|Pictures)": "start-erster-besuch|start-einrichten",
    "NewsView": "start-neuerungen|neuerungen",
    "NewGameView|OpponentPicker": "neue-partie|auswahl|zu-zweit|zwei-geraete$",
    "OnlineView": "online",
    "Game(View|Finale)|CoachPanel|BoardHeadline": "partie$|partie-|brett-aufstellen|quer-",
    "BesideBoard": "quer-",
    "ClockView": "partie-uhr",
    "Nearby.*View": "zwei-geraete",
    "InvitationBanner": "zwei-geraete-(gesucht|hier|wartet)",
    "GamesView|BoardImportView": "partien",
    "Review(Overview|Parts).*|GameDetails|ExerciseSection": "partiedetails",
    "Analysis.*|Trial.*": "analyse",
    "GuidedReviewView": "besprechung",
    "SettingsView": "einstellungen|brett$|gegner|coach",
    "ProfileView": "profil",
    "Board(Check|Search)View": "brett-beta|brett-pruefen",
    "BoardStyleView": "brettdesign",
    "ShareGameView|Film.*|TableScene": "teilen",
    "GalleryView": "komponenten",
    "ExtraPackageCard": "zusatzpaket",
    # Jess auf jedem Grund: hell, dunkel, Hauptaktion und Bilder.
    "CoachFi(lm|gure)": "partiedetails|besprechung|coach|einstellungen|start-erster-besuch|zusatzpaket",
}
LIST = "scripts/pictures.sh"


def states(source):
    """Name → ganze Zeile, in der Reihenfolge der Liste."""
    lines = source.split("screens='\n", 1)[1].split("\n'\n", 1)[0].splitlines()
    return {line.split("|")[0].strip(): line for line in lines if line.strip()}


def choose(files, old, new):
    patterns = [names for file in files if (match := re.match(r"App/(?:.*/)?(\w+)\.swift$", file))
                for stem, names in SCREENS.items() if re.fullmatch(stem, match[1])]
    # Die Telefone in den Bildern der Einführung gibt es nur so.
    if any(re.match(r"scripts/intro-pictures/|App/Demo/DemoPhone", file) for file in files):
        patterns.append("telefon-")
    chosen = [name for name, line in new.items()
              if old.get(name) != line or any(re.match(pattern, name) for pattern in patterns)]
    # Trifft es die meisten, hilft vorziehen nicht.
    return chosen if len(chosen) <= len(new) / 2 else []


def git(*arguments):
    return subprocess.run(["git", *arguments], check=True, capture_output=True, text=True).stdout


def main(base, head="HEAD"):
    files = git("diff", "--name-only", "--no-renames", base, head).splitlines()
    print("first=" + " ".join(choose(files, states(git("show", f"{base}:{LIST}")), states(git("show", f"{head}:{LIST}")))))


if __name__ == "__main__":
    main(*sys.argv[1:])
