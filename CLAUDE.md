# Hinweise für Agents

- Lies zuerst dein Issue, dann nur die dort genannten Abschnitte aus `docs/SPEC.md`. Kein breites Durchsuchen des Repos nötig.
- Test zuerst. Kern-Tests: `swift test --package-path Packages/CompanionCore --filter <Modul>Tests`. Der Kern muss unter Linux bauen: keine Apple-Frameworks, `FoundationNetworking` bedingt importieren.
- UI-Tests: Im Pull-Request laufen ein Querschnitt und ganz die Testklassen, die du änderst (`scripts/select-tests.sh`). Wirkt deine Änderung auf einen weiteren Bereich, dessen Klasse selbst laufen lassen, auf dem Mac mit `-only-testing:CompanionUITests/<Klasse>`. Alles läuft in main und mit „Run workflow“. Nach der Übernahme den Lauf in main ansehen, ein Fehler dort geht vor.
- `*Types.swift` sind Verträge zwischen Modulen. Nicht ändern, ohne es im Issue zu begründen.
- Swift 6 mit strikter Nebenläufigkeit. Kein `@unchecked Sendable` ohne Kommentar, warum es sicher ist. Kein `try!` und kein `!` auf Laufzeitdaten.
- Oberflächentexte und Kommentare auf Deutsch, Bezeichner auf Englisch. Kommentare nur, wo das Warum nicht im Code steht.
- Gestaltung: `docs/DESIGN.md` ganz lesen, sie ist kurz. Aus `docs/UI.md` nur den Abschnitt zu deinem Bildschirm oder Baustein, und ihn mitändern, wenn du etwas änderst. Vor Arbeit an der Oberfläche den Skill `impeccable` laden (Ziel ist `ios`, Produktfakten in `PRODUCT.md`). Geänderte Bildschirme vor dem Pull-Request mit `/impeccable critique` anhand der CI-Screenshots prüfen, Bewegungen mit dem Agent `impeccable-motion-reviewer`.
- Rückmeldung zu einer einzelnen Stelle: erst fragen, welcher Grundsatz aus `docs/DESIGN.md` dahintersteckt, dann alle Bildschirme danach prüfen. Lieber einen Grundsatz schärfen als eine Regel ergänzen. `docs/DESIGN.md` bleibt unter 1.000 Wörtern: Was nur einen Bildschirm betrifft, gehört nach `docs/UI.md` oder in den Code.
- Coach-Texte: Züge mit `MovePhrase` beugen, nie `MoveWording.text` in einen Satz setzen. Wer einen besseren Zug nennt, nennt den Grund (`LocalCoach.betterAdvice`).
- Zwischenstände und offene Fragen als kurzer Kommentar ins eigene Issue, nicht in neue Dateien.
- In Threads des Claude-Projekts: nach jeder Übernahme in main und vor jedem neuen Auftrag im selben Thread die eigene Länge messen (`get_session` ohne ID, Feld `external_metadata.context_usage`). Ab 250.000 `used_tokens` oder sobald dort `after_boundary` steht (Verlauf wurde schon gekürzt): Stand im Projektgedächtnis sichern und dem Koordinator mit `message_coordinator` einen frischen Thread vorschlagen. Nie mitten in Tests oder einer Installation.
- Fremdcode nur mit GPL-3.0-verträglicher Lizenz, Eintrag in `THIRD_PARTY.md`.
