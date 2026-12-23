#!/usr/bin/env bash
# Lädt Stockfish-Netz und Maia-3-Modelle. Angaben wie in EngineKit/EngineAssets.swift.
# Aufruf: scripts/fetch-engines.sh [--with-large] [Zielverzeichnis]
set -euo pipefail

with_large=0
target=""
for argument in "$@"; do
  case "$argument" in
    --with-large) with_large=1 ;;
    -*) echo "Unbekannte Option: $argument" >&2; exit 2 ;;
    *) target="$argument" ;;
  esac
done
target="${target:-$(cd "$(dirname "$0")/.." && pwd)/Engines}"
mkdir -p "$target"

partial=""
trap '[ -z "$partial" ] || rm -f "$partial"' EXIT

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d' ' -f1
  else
    shasum -a 256 "$1" | cut -d' ' -f1
  fi
}

# verified <Datei> <Größe|-> <SHA-256|->
verified() {
  [ -s "$1" ] || return 1
  [ "$2" = "-" ] || [ "$(wc -c < "$1" | tr -d ' ')" = "$2" ] || return 1
  [ "$3" = "-" ] || [ "$(sha256_of "$1")" = "$3" ] || return 1
}

# fetch <Name> <URL-Basis> <Größe|-> <SHA-256|->
fetch() {
  local name="$1" url="$2$1" size="$3" sha="$4" file="$target/$1"
  if verified "$file" "$size" "$sha"; then
    echo "vorhanden: $name"
  else
    echo "lade: $name"
    partial="$(mktemp "$target/.$name.XXXXXX")"
    curl --fail --location --show-error --silent --proto '=https' --retry 3 --output "$partial" "$url"
    if ! verified "$partial" "$size" "$sha"; then
      echo "Prüfung fehlgeschlagen: $name" >&2
      exit 1
    fi
    chmod 644 "$partial"
    mv -f "$partial" "$file"
    partial=""
  fi
  if [ "$sha" = "-" ]; then
    echo "nicht festgeschrieben: $name Größe $(wc -c < "$file" | tr -d ' ') SHA-256 $(sha256_of "$file")"
  fi
}

maia="https://huggingface.co/bqrio/maia3-onnx/resolve/923df9a2e9396b54a09b168bb858ebbd5e5b76bc/"
fetch nn-f12a5c2e781c.nnue "https://tests.stockfishchess.org/api/nn/" 138360528 \
  f12a5c2e781cc2a11751a2773ecf4be9eb5e83b0c6512e03df6b971bda76c982
fetch maia3-5m.fp16.onnx "$maia" 10755531 \
  ca22fc3031975932e693f9758149302efc177749165443ed52de828add8864fa
if [ "$with_large" = 1 ]; then
  fetch maia3-23m.fp16.onnx "$maia" 45790054 \
    c093e4c54ead1ca51a4a52135c0f21f64b8639a0469d128fea0d0cdeb6fac1c7
  fetch maia3-79m.fp16.onnx "$maia" 156141484 \
    f0a383dbca0223dd9101bcc45a4094aaecfa45d535fc89b0064cdbbe30f06243
fi
