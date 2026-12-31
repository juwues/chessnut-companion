# Hinweise für Agents

- Lies zuerst dein Issue, dann nur die dort genannten Abschnitte aus `docs/SPEC.md`. Kein breites Durchsuchen des Repos nötig.
- Test zuerst. Kern-Tests: `swift test --package-path Packages/CompanionCore --filter <Modul>Tests`. Der Kern muss unter Linux bauen: keine Apple-Frameworks, `FoundationNetworking` bedingt importieren.
- Bis Version 1.0: schnell zeigen, knapp prüfen, regelmäßig absichern.
  - Zeigen: Der Pull-Request macht gleich nach dem Bauen Bilder aller Bildschirme. Mit `scripts/show-pictures.py <PR> <Ordner>` abholen und zeigen, nicht auf die Tests warten. Neuer Bildschirm oder Zustand: eine Zeile in `scripts/pictures.sh`.
  - Prüfen: Im Pull-Request laufen Kern-Tests, ein Rauchtest und die UI-Tests, die du änderst (`scripts/select-tests.py`). Logik im Kern testen, einen UI-Test nur für Abläufe schreiben, die der Kern nicht abdeckt. Solange noch ausprobiert wird, keine neuen UI-Tests. Trifft deine Änderung einen weiteren Ablauf, dessen Test mit „Run workflow“ und dem Feld `tests` laufen lassen.
  - Absichern: Alles läuft nachts und mit „Run workflow“ ohne Angabe. Vor jedem Build fürs iPhone muss ein solcher Lauf zu genau diesem Stand grün sein. Fehler von dort gehen vor.
  - Hochladen ohne Mac: Workflow „TestFlight“, nur von Hand aus main. Er nimmt nur einen Stand, auf dem ein solcher Lauf grün war.
- `*Types.swift` sind Verträge zwischen Modulen. Nicht ändern, ohne es im Issue zu begründen.
- Swift 6 mit strikter Nebenläufigkeit. Kein `@unchecked Sendable` ohne Kommentar, warum es sicher ist. Kein `try!` und kein `!` auf Laufzeitdaten.
- Oberflächentexte und Kommentare auf Deutsch, Bezeichner auf Englisch. Kommentare nur, wo das Warum nicht im Code steht.
- Gestaltung: `docs/DESIGN.md` ganz lesen, sie ist kurz. Aus `docs/UI.md` nur den Abschnitt zu deinem Bildschirm oder Baustein, und ihn mitändern, wenn du etwas änderst. Vor Arbeit an der Oberfläche den Skill `impeccable` laden (Ziel ist `ios`, Produktfakten in `PRODUCT.md`). Geänderte Bildschirme vor dem Pull-Request mit `/impeccable critique` anhand der CI-Screenshots prüfen, Bewegungen mit dem Agent `impeccable-motion-reviewer`.
- Rückmeldung zu einer einzelnen Stelle: erst fragen, welcher Grundsatz aus `docs/DESIGN.md` dahintersteckt, dann alle Bildschirme danach prüfen. Lieber einen Grundsatz schärfen als eine Regel ergänzen. `docs/DESIGN.md` bleibt unter 1.000 Wörtern: Was nur einen Bildschirm betrifft, gehört nach `docs/UI.md` oder in den Code.
- Coach-Texte: Züge mit `MovePhrase` beugen, nie `MoveWording.text` in einen Satz setzen. Wer einen besseren Zug nennt, nennt den Grund (`LocalCoach.betterAdvice`).
- Zwischenstände und offene Fragen als kurzer Kommentar ins eigene Issue, nicht in neue Dateien.
- In Threads des Claude-Projekts: nach jeder Übernahme in main und vor jedem neuen Auftrag im selben Thread die eigene Länge messen (`get_session` ohne ID, Feld `external_metadata.context_usage`). Ab 250.000 `used_tokens` oder sobald dort `after_boundary` steht (Verlauf wurde schon gekürzt): Stand im Projektgedächtnis sichern und dem Koordinator mit `message_coordinator` einen frischen Thread vorschlagen. Nie mitten in Tests oder einer Installation.
- Eigene Bau- und Testordner auf dem Mac (`DerivedData/`): Wer sie anlegt, löscht sie nach der Übernahme in main, nur die eigenen. Vorher prüfen, dass kein bleibender Ordner darauf verweist (Symlinks und `objects/info/alternates` in `SourcePackages`), sonst verliert er seine Git-Daten. Was immer bleibt, steht im Projektgedächtnis unter `mac-aufraeumen.md`. Im Zweifel stehen lassen und nennen.
- Fremdcode nur mit GPL-3.0-verträglicher Lizenz, Eintrag in `THIRD_PARTY.md`.
