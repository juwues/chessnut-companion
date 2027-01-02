#!/usr/bin/env bash
# Führt UI-Tests in der CI aus und nimmt die Bewegungen auf. Aufruf: scripts/ui-tests.sh <Tests oder Klassen …>
# Braucht $DEVICE und eine mit .github/actions/build-app gebaute App. Bilder und Filme landen in Screenshots/.
set -uo pipefail
mkdir -p Screenshots
status=0

# Fällt ein Test durch, läuft nur er ein zweites Mal: Der Simulator verschluckt gelegentlich eine Berührung (Issue #152).
# Bestehen muss er trotzdem, und wer erst im zweiten Anlauf besteht, steht als Warnung am Lauf.
# In Screenshots/ablauf.txt steht jeder Schritt mit Uhrzeit, auch worauf ein Test gewartet hat.
# Nicht mit -retry-tests-on-failure: Seit Xcode 26 wiederholt das UI-Tests nicht mehr (developer.apple.com/forums/thread/813680).
attempt() {
  rm -rf Result.xcresult
  xcodebuild test-without-building -project ChessnutCompanion.xcodeproj -scheme Companion \
    -destination "id=$DEVICE" -derivedDataPath DerivedData -clonedSourcePackagesDirPath SourcePackages \
    -resultBundlePath Result.xcresult "$@" \
    | tee -a Screenshots/ablauf.txt | grep --line-buffered -E "error:|Test Case|EXECUTE" | tee attempt.log
}
# Vor jedem weiteren Start von xcodebuild: Beim Neuinstallieren beendet iOS eine übrige Live-Aktivität und startet dafür die App,
# ohne die Argumente des Tests. Der Start hier räumt sie vorher ab.
tidy() {
  local bundle; bundle=$(plutil -extract CFBundleIdentifier raw "$APP/Info.plist")
  xcrun simctl launch --terminate-running-process "$DEVICE" "$bundle" -demo < /dev/null && sleep 3
  xcrun simctl terminate "$DEVICE" "$bundle" || true
}
# Aufruf: run <Ordner für die Bilder oder leer> <Auswahl …>
run() {
  local pictures=$1 name again=(); shift
  attempt "$@" && { keep "$pictures"; return; }
  keep "$pictures"
  while read -r name; do again+=("-only-testing:CompanionUITests/$name"); done \
    < <(sed -nE "s/.*\[CompanionUITests\.([^ ]+) ([^]]+)\]' failed.*/\1\/\2/p" attempt.log | sort -u)
  # Ohne durchgefallenen Test lag es nicht an einem Test, etwa am Bau oder am Simulator.
  [ ${#again[@]} -gt 0 ] || { status=1; return; }
  echo "Zweiter Anlauf: ${again[*]#*/}"
  tidy
  if attempt "${again[@]}"; then
    for name in "${again[@]#*/}"; do echo "::warning::$name bestand erst im zweiten Anlauf"; done
  else
    status=1
  fi
  keep "${pictures:+$pictures/zweiter-anlauf}"
}
keep() { [ -z "$1" ] || { mkdir -p "$1" && xcrun xcresulttool export attachments --path Result.xcresult --output-path "$1"; } || status=1; }

# Tests, von denen es einen Film gibt: Test und Dateiname.
films='
MotionTests/testMotion bewegungen
MotionTests/testAnalysisMotion analyse
MotionTests/testExerciseMotion aufgabe
MotionTests/testIntroMotion einfuehrung
MotionTests/testGameMotion partie
MotionTests/testKeyMoments schluesselmomente
MotionTests/testAppStart app-start
MotionTests/testCoachMotion jess
MotionTests/testLivelyJess jess-lebendig
MotionTests/testBoardMotion am-brett
TwoPlayerTests/testBoardFollowsSeating sitzweise
PlayTests/testLiveCoach live-coach
BoardTests/testBoardComesAndGoes brett-kommt-und-geht
InvitationTests/testInvitationAndRematch einladung
'
tests=() filmed=()
for name in "$@"; do
  if film=$(grep "^$name " <<< "$films"); then
    filmed+=("$film")
  elif [ "$name" = MotionTests ]; then
    while read -r film; do filmed+=("$film"); done < <(grep "^MotionTests/" <<< "$films")
  else
    tests+=("-only-testing:CompanionUITests/$name")
  fi
done

if [ ${#tests[@]} -gt 0 ]; then
  run Screenshots "${tests[@]}"
fi
for film in ${filmed[@]+"${filmed[@]}"}; do
  tidy
  xcrun simctl io "$DEVICE" recordVideo --codec h264 --force "Screenshots/${film#* }.mp4" & recorder=$!
  run "" -only-testing:"CompanionUITests/${film% *}"
  kill -INT $recorder; wait $recorder || true
done

if [ $status != 0 ]; then
  # Was im Hintergrund oder auf dem Sperrbildschirm schiefgeht, zeigt kein Bild. Bleibt ein Tipp ohne Wirkung (Issue #152),
  # zeigt der Weg der Berührung, wo sie verloren ging: XCTest, System oder App.
  xcrun simctl spawn "$DEVICE" log show --last 130m --style compact \
    --predicate '(process == "testmanagerd" AND eventMessage BEGINSWITH "touch ") OR (process == "backboardd" AND category == "TouchEvents") OR category == "EventDispatch"' > Screenshots/beruehrungen.txt || true
  xcrun simctl spawn "$DEVICE" log show --last 60m --style compact \
    --predicate 'subsystem == "io.github.juwues.chessnutcompanion" OR subsystem == "com.apple.activitykit" OR (process == "SpringBoard" AND category CONTAINS[c] "activit")' > Screenshots/protokoll.txt || true
fi
exit $status
