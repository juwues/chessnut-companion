#!/usr/bin/env python3
"""Wählt für einen Pull-Request, was außer den Kern-Tests läuft. Nachts und vor jedem Build läuft alles (siehe ci.yml).

Aufruf: scripts/select-tests.py <Vergleichsstand>, etwa origin/main
Ausgabe: ui=<leer | Tests wie BoardTests/testPlayOnBoard> und engines=<true | false>

Es laufen der Rauchtest und genau die UI-Tests, die der Pull-Request ändert oder deren Hilfsfunktion er ändert. Bewusst ohne
Zuordnung von Quelldateien zu Tests: Fast jeder Pull-Request ändert auch Gemeinsames, damit liefe doch meist alles.
"""
import re
import subprocess
import sys

# Eine Partie am Brett und eine auf dem Bildschirm. Ob sich alle anderen Bildschirme öffnen, zeigt schon scripts/pictures.sh.
SMOKE = ["BoardTests/testPlayOnBoard", "PlayTests/testPlayMaiaOnScreen"]
ENGINES = ("Packages/EngineAdapters/", "Packages/CompanionCore/Package.", "Packages/CompanionCore/Sources/EngineKit/",
           "Packages/CompanionCore/Sources/ChessDomain/", "scripts/fetch-engines.sh")
# Kommt nicht in die App.
OUTSIDE = re.compile(r"\.md$|^LICENSE$|^\.gitignore$|^\.claude/|^Packages/[^/]+/Tests/|^scripts/.*\.(py|tsv)$"
                     r"|^scripts/testflight\.sh$|^\.github/workflows/(?!ci\.yml$)")


def functions(source):
    """(Name, erste Zeile, letzte Zeile, Text) jeder Funktion der Klasse, Zeilen ab 1 gezählt."""
    lines, found, start = source.split("\n"), [], None
    for number, line in enumerate(lines, 1):
        if match := re.match(r"    (?:@?\w+ )*func (\w+)", line):
            start = (match[1], number)
        if start and (line == "    }" or number == start[1] and line.endswith("}")):
            found.append((*start, number, "\n".join(lines[start[1] - 1:number])))
            start = None
    return found


def changed_tests(source, changed):
    """Tests, in denen eine der Zeilen liegt, und solche, die eine geänderte Hilfsfunktion derselben Datei benutzen."""
    all_functions = functions(source)
    touched = {name for name, first, last, _ in all_functions if any(first <= line <= last for line in changed)}
    helpers = {name for name in touched if not name.startswith("test")}
    return [name for name, _, _, text in all_functions if name.startswith("test")
            and (name in touched or any(re.search(rf"\b{helper}\(", text) for helper in helpers))]


def changed_lines(diff):
    lines = set()
    for start, count in re.findall(r"^@@ -\S+ \+(\d+)(?:,(\d+))? @@", diff, re.M):
        # Reine Löschungen haben die Länge 0 und zählen zur Zeile davor.
        lines.update(range(int(start), int(start) + max(int(count or 1), 1)))
    return lines


def git(*arguments):
    return subprocess.run(["git", *arguments], check=True, capture_output=True, text=True).stdout


def main(base):
    tests, engines, app = [], False, False
    for file in git("diff", "--name-only", "--no-renames", base, "HEAD").splitlines():
        engines |= file.startswith(ENGINES)
        app |= not OUTSIDE.search(file)
        if match := re.match(r"AppUITests/(\w+Tests)\.swift$", file):
            if not git("ls-tree", "HEAD", file):
                continue  # gelöscht
            changed = changed_lines(git("diff", "-U0", "--no-renames", base, "HEAD", "--", file))
            tests += [f"{match[1]}/{name}" for name in changed_tests(git("show", f"HEAD:{file}"), changed)]
    print("ui=" + (" ".join(dict.fromkeys(SMOKE + tests)) if app else ""))
    print("engines=" + str(engines).lower())


if __name__ == "__main__":
    main(sys.argv[1])
