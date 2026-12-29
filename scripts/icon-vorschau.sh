#!/bin/bash
# Rendert alle Entwürfe mit Apples ictool. Bevorzugt Icon Composer 2, sonst das neueste vorhandene.
pfad="Contents/Applications/Icon Composer.app/Contents/Executables/ictool"
brew install --cask icon-composer >/dev/null 2>&1 || echo "kein Cask"
for t in /Applications/Xcode*.app/"$pfad" "/Applications/Icon Composer.app/Contents/Executables/ictool"; do
  [ -x "$t" ] && echo "$t: $("$t" --version | tr -d '\n ')"
done
tool="/Applications/Icon Composer.app/Contents/Executables/ictool"
[ -x "$tool" ] || tool=$(ls -d /Applications/Xcode_2*.app | sort -V | tail -1)/$pfad
echo "nehme $tool"
mkdir -p bilder; fehler=0; gen="--design-generation 26"
# Icon Composer 1 kennt die Lage der Glanzkante nicht und lehnt die Datei sonst ganz ab.
case $("$tool" --version | tr -d '\n ') in *'"short-bundle-version":"1.'*)
  gen=
  for j in icon-entwurf/*.icon/icon.json; do jq 'del(.features)|del(.groups[]["specular-highlight-placement"])' "$j" > t.json && mv t.json "$j"; done ;;
esac
bild() { # Name, Datei, Größe, Maßstab, Rest
  local n=$1 i=$2 g=$3 s=$4; shift 4
  "$tool" "$i" --export-image --output-file "bilder/$n.png" --platform iOS --width "$g" --height "$g" --scale "$s" "$@" >>aus.txt 2>&1 || { echo "Fehler $n: $(tail -2 aus.txt)"; fehler=1; }
}
for i in icon-entwurf/*.icon; do n=$(basename "$i" .icon)
  for r in Default Dark TintedLight TintedDark ClearLight ClearDark; do bild "$n-$r" "$i" 1024 1 --rendition $r; done
  bild "$n-26" "$i" 1024 1 --rendition Default $gen
  for s in 60 40 29; do bild "$n-klein$s" "$i" $s 3 --rendition Default; done
done
ls bilder | wc -l; exit $fehler
