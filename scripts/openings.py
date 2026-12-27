#!/usr/bin/env python3
"""Baut die Eröffnungssammlung der App aus den Namen von Lichess (CC0) und unseren deutschen Namen.

Aufruf: pip install chess && scripts/openings.py
Je Zeile: Stellung und Seite am Zug, dann der deutsche Name. Ohne Namen führt die Stellung nur zu einer benannten.
"""
import csv
import io
import pathlib
import urllib.request

import chess.pgn

COMMIT = "48a8c0e733facfdc9a3723fe882e51ec28014074"
ROOT = pathlib.Path(__file__).parent
TARGET = ROOT.parent / "Packages/CompanionCore/Sources/Analysis/Resources/openings.tsv"

german = dict(line.split("\t") for line in (ROOT / "openings-de.tsv").read_text("utf-8").splitlines())
used = set()


def translate(name):
    """Der genaueste übersetzte Name. Unübersetzte Varianten heißen wie ihre Eröffnung."""
    family, _, rest = name.partition(": ")
    parts = rest.split(", ") if rest else []
    for count in range(len(parts), -1, -1):
        key = family + (": " + ", ".join(parts[:count]) if count else "")
        if key in german:
            used.add(key)
            return german[key]
    # Bei wenigen Einträgen steht die Variante ohne Doppelpunkt hinter einem Komma.
    base = family.split(", ")[0]
    if base != family:
        return translate(base)
    raise SystemExit(f"Deutscher Name fehlt: {family}")


names, path = {}, set()
for volume in "abcde":
    url = f"https://raw.githubusercontent.com/lichess-org/chess-openings/{COMMIT}/{volume}.tsv"
    with urllib.request.urlopen(url) as response:
        rows = csv.DictReader(io.TextIOWrapper(response, "utf-8"), delimiter="\t")
        for row in rows:
            board = chess.Board()
            for move in chess.pgn.read_game(io.StringIO(row["pgn"])).mainline_moves():
                board.push(move)
                key = " ".join(board.fen().split()[:2])
                path.add(key)
            names[key] = translate(row["name"])

if unused := german.keys() - used:
    raise SystemExit(f"Nicht in der Sammlung: {sorted(unused)}")
TARGET.parent.mkdir(exist_ok=True)
TARGET.write_text("".join(f"{key}\t{names.get(key, '')}\n" for key in sorted(path)), "utf-8")
print(f"{len(path)} Stellungen, {len(names)} mit Namen")
