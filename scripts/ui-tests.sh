#!/usr/bin/env bash
# Führt UI-Tests in der CI aus und nimmt die Bewegungen auf. Aufruf: scripts/ui-tests.sh <Tests oder Klassen …>
# Braucht $DEVICE und eine mit .github/actions/build-app gebaute App. Bilder und Filme landen in Screenshots/.
set -uo pipefail
mkdir -p Screenshots
status=0

# Fällt ein Test durch, läuft nur er ein zweites Mal: Der Simulator verschluckt gelegentlich eine Berührung (Issue #152).
# Bestehen muss er trotzdem, und wer erst im zweiten Anlauf besteht, steht als Warnung am Lauf.
run() {
  xcodebuild test-without-building -project ChessnutCompanion.xcodeproj -scheme Companion \
    -destination "id=$DEVICE" -derivedDataPath DerivedData -clonedSourcePackagesDirPath SourcePackages \
    -retry-tests-on-failure -test-iterations 2 "$@" \
    | grep --line-buffered -E "error:|Test Case|EXECUTE" | tee -a tests.log || status=1
}

# Tests, von denen es einen Film gibt: Test und Dateiname.
films='
MotionTests/testMotion bewegungen
MotionTests/testExerciseMotion aufgabe
MotionTests/testIntroMotion einfuehrung
MotionTests/testGameMotion partie
MotionTests/testCoachMotion jess
MotionTests/testLivelyJess jess-lebendig
MotionTests/testBoardMotion am-brett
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
  run "${tests[@]}" -resultBundlePath Result.xcresult
  xcrun xcresulttool export attachments --path Result.xcresult --output-path Screenshots || status=1
fi
for film in ${filmed[@]+"${filmed[@]}"}; do
  # Beim Neuinstallieren beendet iOS eine übrige Live-Aktivität und startet dafür die App, ohne die Argumente des Tests. Der Start hier räumt sie vorher ab.
  bundle=$(plutil -extract CFBundleIdentifier raw "$APP/Info.plist")
  xcrun simctl launch --terminate-running-process "$DEVICE" "$bundle" -demo < /dev/null && sleep 3
  xcrun simctl terminate "$DEVICE" "$bundle" || true
  xcrun simctl io "$DEVICE" recordVideo --codec h264 --force "Screenshots/${film#* }.mp4" & recorder=$!
  run -only-testing:"CompanionUITests/${film% *}"
  kill -INT $recorder; wait $recorder || true
done

sed -nE "s/.*\[CompanionUITests\.([^]]+)\]' failed.*/\1/p" tests.log | sort | uniq -c | while read -r count name; do
  [ "$count" -gt 1 ] || echo "::warning::$name bestand erst im zweiten Anlauf"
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
