#!/usr/bin/env bash
# Baut die App für TestFlight und lädt sie hoch, siehe .github/workflows/testflight.yml. Die Protokolle dort sind öffentlich,
# deshalb geht die volle Ausgabe von Xcode nur in Dateien, die mit dem Rechner verschwinden.
#
#   scripts/testflight.sh archive          Braucht APP_SETTINGS (Inhalt für Config/Local.xcconfig), BUILD_NUMBER und SOURCE_REVISION.
#   scripts/testflight.sh export|upload    Braucht ASC_KEY, ASC_KEY_ID und ASC_ISSUER_ID. „export“ signiert nur, zum Ausprobieren.
set -euo pipefail
cd "$(dirname "$0")/.."
archive="$PWD/DerivedData/TestFlight.xcarchive"

fail() { echo "::error::$1"; exit 1; }

# Der Name des Kontos steht in Zertifikaten und Teams, er gehört nicht ins Protokoll.
report() {
  # Den Grund nennt Xcode oft erst in der Zeile nach dem Fehler.
  grep -E -A1 "error:|warning: .*(App|Packages)/|SUCCEEDED|FAILED|Upload" "$1" \
    | sed -E 's/((Apple|iOS|iPhone) (Distribution|Development)): [^("]*/\1: …/g; s/([Tt]eam) "[^"]*"/\1 "…"/g; s/[^ "<]+@[^ ">]+/…/g' \
    | awk '!seen[$0]++ && NF && $0 != "--"' | head -60 || true
}

setting() { sed -nE "s/^$1 *= *//p" Config/Local.xcconfig | tail -1; }

archive() {
  [ -n "${APP_SETTINGS:-}" ] || fail "Das Secret APP_SETTINGS fehlt."
  tr -d '\r' <<< "$APP_SETTINGS" | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//' > Config/Local.xcconfig
  # GitHub schwärzt mehrzeilige Secrets nur zeilenweise, Xcode zeigt aber die Werte. Kurze wie YES bleiben lesbar.
  while IFS= read -r value; do
    if [ ${#value} -ge 5 ]; then echo "::add-mask::$value"; fi
  done < <(sed -nE 's/^[A-Z_]+ *= *//p' Config/Local.xcconfig)
  for name in APP_ID APP_NAME DEVELOPMENT_TEAM; do
    [ -n "$(setting $name)" ] || fail "In APP_SETTINGS fehlt $name."
  done
  printf 'CURRENT_PROJECT_VERSION = %s\nSOURCE_REVISION = %s\n' "$BUILD_NUMBER" "$SOURCE_REVISION" >> Config/Local.xcconfig

  # Ohne Signatur: Sonst legte jeder Lauf auf seinem frischen Rechner ein neues Entwicklerzertifikat an. Signiert wird beim Export.
  xcodebuild archive -project ChessnutCompanion.xcodeproj -scheme Companion -configuration Release \
    -destination "generic/platform=iOS" -archivePath "$archive" \
    -derivedDataPath DerivedData -clonedSourcePackagesDirPath SourcePackages \
    CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO > archive.log 2>&1 || { report archive.log; fail "Bauen fehlgeschlagen."; }

  local apps=("$archive"/Products/Applications/*.app)
  [ ${#apps[@]} = 1 ] && [ -d "${apps[0]}" ] || fail "Im Archiv liegt nicht genau eine App."
  local app="${apps[0]}"
  # Beides hat Apple schon einmal abgelehnt oder verlangt es, siehe ci.yml.
  [ -f "$app/PrivacyInfo.xcprivacy" ] || fail "PrivacyInfo.xcprivacy fehlt in der App."
  [ ! -e "$app/Frameworks/onnxruntime.framework" ] || fail "Die leere Hülle onnxruntime.framework ist in der App."
  ls "$app"/nn-*.nnue "$app"/maia3-5m.fp16.onnx > /dev/null || fail "Eine Engine fehlt in der App."
  info() { plutil -extract "$1" raw "$app/Info.plist"; }
  [ "$(info CFBundleIdentifier)" = "$(setting APP_ID)" ] || fail "Die Kennung im Archiv ist nicht die aus APP_SETTINGS."
  [ "$(info CFBundleName)" = "$(setting APP_NAME)" ] || fail "Der Name im Archiv ist nicht der aus APP_SETTINGS."
  [ "$(info CFBundleVersion)" = "$BUILD_NUMBER" ] || fail "Die Buildnummer im Archiv stimmt nicht."
  [ "$(info SourceRevision)" = "$SOURCE_REVISION" ] || fail "Der Link zum Quelltext zeigt nicht auf den gebauten Stand."
  echo "Archiv fertig: $(info CFBundleShortVersionString) ($BUILD_NUMBER), $(du -sh "$app" | cut -f1), $(xcodebuild -version | head -1)" \
    | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
}

export_archive() {
  local destination="$1" name
  for name in ASC_KEY ASC_KEY_ID ASC_ISSUER_ID; do
    [ -n "${!name:-}" ] || fail "Das Secret $name fehlt."
  done
  # Global, damit der trap sie auch nach dem Ende der Funktion noch findet.
  secrets=$(mktemp -d)
  trap 'rm -rf "$secrets"' EXIT
  (umask 077; tr -d '\r' <<< "$ASC_KEY" > "$secrets/key.p8")
  grep -q "BEGIN PRIVATE KEY" "$secrets/key.p8" || fail "ASC_KEY ist nicht der Inhalt der .p8-Datei."
  cat > "$secrets/options.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>$destination</string>
  <key>signingStyle</key><string>automatic</string>
  <key>teamID</key><string>$(setting DEVELOPMENT_TEAM)</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
  <key>uploadSymbols</key><true/>
</dict></plist>
PLIST
  # Zertifikat und Profile verwaltet Apple („cloud signing“), auf dem Rechner liegt nie eins.
  env -u ASC_KEY xcodebuild -exportArchive -archivePath "$archive" -exportPath "$secrets/export" -exportOptionsPlist "$secrets/options.plist" \
    -allowProvisioningUpdates -authenticationKeyPath "$secrets/key.p8" \
    -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID" > export.log 2>&1 \
    || { report export.log; fail "Signieren oder Hochladen fehlgeschlagen."; }
  report export.log
  if [ "$destination" = upload ]; then
    echo "Hochgeladen. Apple verarbeitet den Build jetzt noch, danach steht er in TestFlight." | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
  else
    ls "$secrets"/export/*.ipa > /dev/null || fail "Es ist keine signierte App entstanden."
    echo "Signiert, aber nicht hochgeladen." | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
  fi
}

case "${1:-}" in
  archive) archive ;;
  export|upload) export_archive "$1" ;;
  *) echo "Aufruf: scripts/testflight.sh archive|export|upload" >&2; exit 2 ;;
esac
