# Chessnut Companion

iOS-Schach-App auf Deutsch für das Chessnut Go, als Beta auch für Air, Air+, Pro und Move. Du spielst am echten Brett gegen Stockfish oder Maia-3, die LEDs zeigen den Gegnerzug, danach geht die App die Partie mit dir durch.

- Gegner: Stockfish (1320 bis volle Stärke) und Maia-3 (600 bis 2600, zieht wie ein Mensch dieser Stärke)
- Partien, die du ohne App am Brett gespielt hast, lassen sich importieren und auswerten
- Ohne Brett ist alles auch auf dem Bildschirm spielbar, verbinden und trennen geht auch mitten in der Partie
- Auswertung mit Stockfish, auf Wunsch ausführlicher erklärt von einer KI (mit Einladungscode oder eigenem Claude-Schlüssel)
- Auf Wunsch landen beendete Partien in deinem Lichess-Konto
- Partien von Lichess und Chess.com lassen sich holen und auswerten

## Auf das iPhone bringen

Nötig sind ein Mac mit Xcode 26 und ein iPhone mit iOS 26.

1. Repo klonen, `ChessnutCompanion.xcodeproj` öffnen.
2. Unter *Target Companion → Signing & Capabilities* dein Team wählen. Eine kostenlose Apple-ID reicht. Ist die Bundle-ID vergeben, eine eigene als `APP_ID` in `Config/Local.xcconfig` eintragen.
3. Am iPhone *Einstellungen → Datenschutz & Sicherheit → Entwicklermodus* einschalten.
4. iPhone anschließen, als Ziel wählen, starten. Der erste Build lädt rund 150 MB für Stockfish und Maia.
5. Beim ersten Start am iPhone unter *Einstellungen → Allgemein → VPN & Geräteverwaltung* dem Entwickler vertrauen.

Mit kostenloser Apple-ID läuft die App sieben Tage, danach einmal neu aus Xcode starten.

Trenne das Brett vorher von der Chessnut-App, es nimmt nur eine Verbindung an.

## Entwickeln

- Anforderungen: [docs/SPEC.md](docs/SPEC.md), Gestaltung: [docs/DESIGN.md](docs/DESIGN.md), Oberfläche im Einzelnen: [docs/UI.md](docs/UI.md), Hinweise für Agents: [CLAUDE.md](CLAUDE.md)
- Kern testen (macOS oder Linux): `swift test --package-path Packages/CompanionCore`
- Engines testen (macOS): `scripts/fetch-engines.sh`, dann `ENGINE_ASSETS=$PWD/Engines swift test --package-path Packages/EngineAdapters`
- Kennung, Name, Version und Quellcode-Stand: `Config/App.xcconfig`, eigene Werte in `Config/Local.xcconfig`. Wer die App weitergibt, setzt `SOURCE_REVISION` auf den genauen Commit
- Zusatzpaket: Ohne Eintrag in `Config/App.xcconfig` (`PACKAGE_ID`, `PACKAGE_FOR_TESTERS`) ist nichts gesperrt
- Einladungscodes: Die Adresse der Funktion dahinter gehört in `Config/Local.xcconfig` (`COACH_HOST = …`, ohne `https://`). Ohne sie bietet die App nur den eigenen Claude-Schlüssel an
- Simulator ohne Brett: Startargument `-demo` im Scheme einschalten und als Debug bauen

## Lizenz

GPL-3.0. Fremde Bestandteile stehen in [THIRD_PARTY.md](THIRD_PARTY.md), ihre Lizenztexte in `App/Licenses`.
