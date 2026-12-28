#!/usr/bin/env bash
# Wählt für einen Pull-Request, was außer den Kern-Tests läuft. In main läuft immer alles.
# Aufruf: git diff --name-only --no-renames origin/main... | scripts/select-tests.sh
# Ausgabe: ui=<leer | querschnitt und geänderte Testklassen> und engines=<true | false>
#
# Bewusst ohne Zuordnung von Quelldateien zu Tests: Fast jeder Pull-Request ändert auch Gemeinsames, damit liefe
# doch meist alles. Wer einen Bereich ändert, ändert in aller Regel auch dessen Tests. Den Rest deckt der
# Querschnitt ab, ein kurzer Test je Bereich (siehe ci.yml).
set -euo pipefail
cd "$(dirname "$0")/.."

ui=""
classes=""
engines=false
while IFS= read -r file; do
  case "$file" in
    Packages/EngineAdapters/*|Packages/CompanionCore/Package.*|Packages/CompanionCore/Sources/EngineKit/*|\
    Packages/CompanionCore/Sources/ChessDomain/*|scripts/fetch-engines.sh) engines=true ;;
  esac
  case "$file" in
    # Kommt nicht in die App.
    ""|*.md|LICENSE|.gitignore|.claude/*|Packages/*/Tests/*|scripts/*.py|scripts/*.tsv) continue ;;
    AppUITests/*Tests.swift)
      # Eine gelöschte Klasse gibt es nicht mehr zu testen.
      if [ -f "$file" ]; then classes="$classes $(basename "$file" .swift)"; fi ;;
  esac
  ui=querschnitt
done

echo "ui=$ui$classes"
echo "engines=$engines"
