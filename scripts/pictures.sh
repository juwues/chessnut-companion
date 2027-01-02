#!/usr/bin/env bash
# Fotografiert die Bildschirme der App in Sekunden je Bild: Die App öffnet sie über Startargumente selbst, ohne UI-Test.
# Aufruf: scripts/pictures.sh <Simulator> <Companion.app> <Zielordner> [nur diese Namen …]
# Was im Zielordner schon liegt, kommt nicht noch einmal dran. So gehen die geänderten Bildschirme voraus (scripts/first-pictures.py).
# Zugleich der schnellste Rauchtest: Stürzt die App auf einem Bildschirm ab, schlägt das Skript fehl.
#
# Neuer Bildschirm oder Zustand? Hier eine Zeile ergänzen: Name | Startargumente (siehe App/Demo/Demo.swift).
# Was mit „quer-“ beginnt, öffnet sich im Querformat (`-quer`) und kommt auch so ins Bild.
# Was mit „telefon-“ beginnt, kommt auf die Telefone in den Bildern der Einführung und nur dran, wenn es genannt ist (scripts/intro-pictures/phones.py).
# Stellt sich der Zustand erst nach einer Weile ein, dahinter: | Sekunden bis zum Bild.
set -euo pipefail
screens='
start |
start-erster-besuch | -einfuehrung
start-erster-besuch-brett | -einfuehrung -seite board
start-erster-besuch-jess | -einfuehrung -seite coach
start-erster-besuch-zu-zweit | -einfuehrung -seite together
start-einrichten | -einfuehrung -seite setup
start-neuerungen | -neuerungen
start-brett | -boardMoves e2e4
start-brett-weg | -brett-weg | 3
start-brett-weg-gross | -brett-weg -UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityL | 3
start-weiterspielen | -partie e2e4,e7e5,g1f3,d7d6
start-gross | -UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityL
neue-partie | -zeige neue-partie
neue-partie-brett-weg | -brett-weg -zeige neue-partie | 3
auswahl | -zeige auswahl
auswahl-gross | -zeige auswahl -UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityL
zu-zweit | -zeige zu-zweit
zwei-geraete | -zeige zwei-geraete
online | -zeige online -online
partie | -partie e2e4,e7e5,g1f3,d7d6,d2d4,c8g4 -zeige partie
partie-brett | -partie e2e4,e7e5,g1f3,d7d6 -zeige partie -brettstellung rnbqkbnr/ppp2ppp/3p4/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R
partie-vorsatz | -verlauf -zeige partie
partie-vorsatz-gross | -verlauf -zeige partie -UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityL
partie-stoert | -stoert -partie e2e4,d7d5 -zeige partie | 20
partie-stoert-gross | -stoert -partie e2e4,d7d5 -zeige partie -UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityL | 20
brett-aufstellen | -partie e2e4,e7e5,g1f3,d7d6 -zeige partie -boardMoves d2d4
partie-geschlagen | -partie d2d4,g8f6,d1d3,b7b6,g1h3,b8a6,c1e3,f6h5,d3a6,d7d5,b2b3,e7e5,a6b6,c7b6,d4e5,c8h3,e3b6,h3g2,b6d8,g2h1,e5e6,a7a6,e6f7,e8d7,e2e4,d7d8,e4e5,f8c5,f1a6,c5f2,e1f2,h1f3,a2a3,a8a6,f2f3,a6a3,a1a3,d8e7 -restzeit 200 -zeige partie
partie-nebeneinander | -partie e2e4,e7e5,g1f3 -sitzweise nebeneinander -zeige partie
partie-gegenueber | -partie e2e4,e7e5,g1f3 -sitzweise gegenueber -zeige partie
partie-gegenueber-uhr | -partie d2d4,g8f6,d1d3,b7b6,g1h3,b8a6,c1e3,f6h5,d3a6,d7d5,b2b3,e7e5,a6b6 -sitzweise gegenueber -restzeit 200 -zeige partie
partie-gegenueber-tipp | -partie e2e4,e7e5,g1f3 -sitzweise gegenueber -tipp -zeige partie | 6
partie-gegenueber-gross | -partie e2e4,e7e5,g1f3 -sitzweise gegenueber -zeige partie -UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityL
quer-gegenueber | -partie e2e4,e7e5,g1f3 -sitzweise gegenueber -quer | 5
partie-sieg | -partie e2e4,e7e5,f1c4,b8c6,d1h5,g8f6 -zeige partie -zuege h5f7 | 11
partie-sieg-gross | -partie e2e4,e7e5,f1c4,b8c6,d1h5,g8f6 -zeige partie -zuege h5f7 -UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityL | 11
partie-uhr | -partie e2e4,e7e5,g1f3,d7d6 -restzeit 200 -zeige partie
quer-partie | -partie e2e4,e7e5,g1f3,d7d6,d2d4,c8g4 -quer | 5
quer-partie-gross | -partie e2e4,e7e5,g1f3,d7d6,d2d4,c8g4 -quer -UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityL | 5
quer-brett | -partie e2e4,e7e5,g1f3,d7d6 -quer -brettstellung rnbqkbnr/ppp2ppp/3p4/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R | 6
quer-brett-aufstellen | -partie e2e4,e7e5,g1f3,d7d6 -quer -boardMoves d2d4 | 6
quer-sieg | -partie e2e4,e7e5,f1c4,b8c6,d1h5,g8f6 -quer -zuege h5f7 | 13
quer-geraete | -geraete verloren -quer | 14
zwei-geraete-verbunden | -geraete verbunden | 3
zwei-geraete-schwach | -geraete schwach | 8
zwei-geraete-weg | -geraete weg | 4
zwei-geraete-verloren | -geraete verloren | 14
zwei-geraete-gesucht | -geraete gesucht | 5
zwei-geraete-grosse-schrift | -geraete verloren -UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityXL | 14
zwei-geraete-hier | -geraete hier | 5
zwei-geraete-zusehen | -geraete zusehen | 4
zwei-geraete-dazuholen | -geraete dazuholen | 4
zwei-geraete-zwei-staende | -geraete zwei-staende | 4
zwei-geraete-teilen | -geraete teilen | 23
zwei-geraete-dazuholen-gross | -geraete dazuholen -UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityXL | 4
zwei-geraete-zwei-staende-gross | -geraete zwei-staende -UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityXL | 4
zwei-geraete-wartet | -geraete wartet | 4
zwei-geraete-einladen | -zeige zwei-geraete -einladen partie://partie?v=1&i=11111111-2222-4333-8444-555555555555&k=AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8&f=white | 23
zwei-geraete-einladen-gross | -zeige zwei-geraete -einladen partie://partie?v=1&i=11111111-2222-4333-8444-555555555555&k=AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8&f=white -UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityXL | 23
zwei-geraete-beitreten | -zeige zwei-geraete -beitreten partie://partie?v=1&i=11111111-2222-4333-8444-555555555555&k=AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8&f=white | 11
zwei-geraete-hilfe | -zeige zwei-geraete -beitreten partie://partie?v=1&i=11111111-2222-4333-8444-555555555555&k=AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8&f=white -verbindungshilfe | 11
zwei-geraete-hilfe-gross | -zeige zwei-geraete -beitreten partie://partie?v=1&i=11111111-2222-4333-8444-555555555555&k=AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8&f=white -verbindungshilfe -UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityXL | 11
partien | -verlauf -zeige partien
partien-vom-brett | -speicher -zeige partien
partien-vom-brett-gross | -speicher -zeige partien -UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityL
partiedetails | -verlauf -zeige partiedetails
partiedetails-nach-partie | -verlauf -zeige partiedetails-nach-partie
partiedetails-zu-zweit | -verlauf -zu-zweit -zeige partiedetails
partiedetails-gross | -verlauf -zeige partiedetails -UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityL
analyse | -verlauf -zeige analyse
analyse-zug | -ausgewertet -zeige analyse -zug 6 | 8
analyse-fehler | -ausgewertet -zeige analyse -zug 13 | 8
analyse-jess | -ausgewertet -zeige analyse -zug 6 -karte jess | 3
analyse-was-waere-wenn | -ausgewertet -zeige analyse -zug 13 -karte probieren | 12
analyse-blaettern | -ausgewertet -zeige analyse -zug 13 -karte blaettern | 14
analyse-gross | -ausgewertet -zeige analyse -zug 13 -UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityL | 8
analyse-was-waere-wenn-gross | -ausgewertet -zeige analyse -zug 13 -karte probieren -UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityL | 12
besprechung | -verlauf -zeige besprechung
einstellungen | -zeige einstellungen
neuerungen | -neuerungen -zeige neuerungen
profil | -name Mika -online -zeige profil
brett | -zeige brett
brett-weg | -brett-weg -zeige brett | 3
brett-beta | -zeige brett -brettmodell air
brett-beta-gross | -zeige brett -brettmodell air -UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityL
brett-beta-verbunden | -brettmodell air -brettsuche | 3
brett-pruefen-figuren | -brettmodell air -pruefung figuren -brettstellung rnbqkbnr/pppppppp/8/8/8/8/PPPP4/RNBQKBNR | 3
brett-pruefen-leds | -brettmodell air -pruefung leds | 3
brett-pruefen-ton | -brettmodell air -pruefung ton | 3
brett-pruefen-fertig | -brettmodell move -pruefung fertig | 3
brett-pruefen-fehler | -brettmodell air -pruefung fehler | 3
brett-pruefen-fehler-gross | -brettmodell air -pruefung fehler -UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityL | 3
brettdesign | -tester -zeige brettdesign
gegner | -zeige gegner
gegner-exakter | -zeige gegner -exakter
gegner-modell | -zeige gegner -modell 79m
gegner-modell-laedt | -zeige gegner -modell 79m -modell-laden | 8
gegner-modell-geladen | -zeige gegner -modell 23m -modell-laden | 12
gegner-modell-gross | -zeige gegner -modell 79m -UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityL
coach | -schluessel -zeige coach
zusatzpaket | -tester -zeige zusatzpaket
teilen | -film
komponenten | -galerie
telefon-start | -telefon start | 4
telefon-partie | -telefon partie | 4
telefon-anna | -telefon anna | 5
telefon-ben | -telefon ben | 5
'
device="$1" app="$2" target="$3"
shift 3
only="$*"
bundle=$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")
[ -d "$target" ] || xcrun simctl install "$device" "$app"
mkdir -p "$target"
# Feste Uhrzeit und voller Akku, sonst gälte beim Vergleich mit main jedes Bild als geändert.
xcrun simctl status_bar "$device" override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4 || true

# Fotografiert, sobald sich nichts mehr bewegt. Vor dem ersten Bild der App ist der Bildschirm leer, solche Bilder sind sehr klein.
# Kurz nach dem Hochfahren des Simulators brauchte ein Start schon 30 Sekunden, deshalb großzügig warten, solange die App läuft.
# Manches bewegt sich immer (Uhr, Fortschritt des Videos), deshalb nach sechs Versuchen genug.
shoot() {
  local last="" now tries=0 deadline=$((SECONDS + 90))
  while [ $tries -lt 6 ]; do
    xcrun simctl io "$device" screenshot --type=png "$1" < /dev/null > /dev/null 2>&1 || true
    if [ "$(wc -c < "$1" || echo 0)" -le 100000 ]; then
      if [ $SECONDS -ge $deadline ] || ! kill -0 "$pid" 2> /dev/null; then echo "error: $(basename "$1") ist leer geblieben"; status=1; return; fi
      sleep 0.5
      continue
    fi
    now=$(cksum < "$1")
    if [ "$now" = "$last" ]; then return; fi
    last="$now"
    tries=$((tries + 1))
  done
}

status=0
while IFS='|' read -r name arguments delay; do
  name=$(echo $name)
  [ -n "$name" ] && [ ! -e "$target/$name-hell.png" ] || continue
  [ -n "$only" ] || [ "${name#telefon-}" = "$name" ] || continue
  case " ${only:-$name} " in *" $name "*) ;; *) continue ;; esac
  xcrun simctl ui "$device" appearance dark < /dev/null
  # shellcheck disable=SC2086
  pid=$(xcrun simctl launch --terminate-running-process "$device" "$bundle" -demo -wie-system -AppleLanguages "(de)" -AppleLocale de_DE $arguments < /dev/null | awk '{print $NF}')
  sleep $((delay))
  shoot "$target/$name-dunkel.png"
  xcrun simctl ui "$device" appearance light < /dev/null
  sleep 0.5
  shoot "$target/$name-hell.png"
  # Der Simulator fotografiert immer hochkant, auch wenn die App quer steht.
  case "$name" in quer-*)
    for picture in "$target/$name-dunkel.png" "$target/$name-hell.png"; do
      if [ "$(sips -g pixelWidth "$picture" | awk '/pixelWidth/ { print $2 }')" -lt "$(sips -g pixelHeight "$picture" | awk '/pixelHeight/ { print $2 }')" ]; then
        sips --rotate 270 "$picture" > /dev/null
      fi
    done ;;
  esac
  # Programme im Simulator sind gewöhnliche Prozesse des Mac.
  if ! kill -0 "$pid" 2> /dev/null; then echo "error: Die App ist auf „$name“ abgestürzt"; status=1; fi
done <<< "$screens"
xcrun simctl terminate "$device" "$bundle" || true
xcrun simctl status_bar "$device" clear || true
echo "$(ls "$target" | wc -l | tr -d ' ') Bilder"
exit $status
