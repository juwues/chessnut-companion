#!/usr/bin/env bash
# Build-Schritt von Xcode, vor dem Signieren: entfernt die leere Hülle von ONNX Runtime.
# Die Bibliothek ist auf iOS statisch und steckt schon im Programm. Xcode legt trotzdem ein
# Framework ohne Code bei: Programm für iOS 26.0, Info.plist mit 15.1. Apple lehnt das beim
# Hochladen ab („does not support the minimum OS Version“).
set -euo pipefail
framework="$TARGET_BUILD_DIR/$FRAMEWORKS_FOLDER_PATH/onnxruntime.framework"
program="$TARGET_BUILD_DIR/$EXECUTABLE_PATH"
# In Debug steht der Code in der zweiten Datei.
for binary in "$program" "$program.debug.dylib"; do
  [ -f "$binary" ] || continue
  linked="$(xcrun otool -L "$binary")"
  if [[ "$linked" == *onnxruntime.framework* ]]; then
    echo "error: ONNX Runtime wird dynamisch geladen, das Framework muss in der App bleiben."
    exit 1
  fi
done
rm -rf "$framework"
# Leer bliebe der Ordner sonst übrig.
rmdir "$TARGET_BUILD_DIR/$FRAMEWORKS_FOLDER_PATH" 2>/dev/null || true
