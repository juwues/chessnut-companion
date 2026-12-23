#!/usr/bin/env bash
# Build-Schritt von Xcode: holt fehlende Engine-Dateien und legt sie ins App-Bundle.
set -euo pipefail
source_dir="$SRCROOT/Engines"
target="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH"
"$SRCROOT/scripts/fetch-engines.sh" "$source_dir"
mkdir -p "$target"
# Nur diese beiden; ein lokal geladenes großes Modell soll die App nicht aufblähen.
for file in "$source_dir"/nn-*.nnue "$source_dir"/maia3-5m.fp16.onnx; do
  rsync -a "$file" "$target/"
done
