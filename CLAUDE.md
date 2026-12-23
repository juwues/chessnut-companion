# Hinweise für Agents

- Lies zuerst dein Issue, dann nur die dort genannten Abschnitte aus `docs/SPEC.md`. Kein breites Durchsuchen des Repos nötig.
- Test zuerst. Kern-Tests: `swift test --package-path Packages/CompanionCore --filter <Modul>Tests`. Der Kern muss unter Linux bauen: keine Apple-Frameworks, `FoundationNetworking` bedingt importieren.
- `*Types.swift` sind Verträge zwischen Modulen. Nicht ändern, ohne es im Issue zu begründen.
- Swift 6 mit strikter Nebenläufigkeit. Kein `@unchecked Sendable` ohne Kommentar, warum es sicher ist. Kein `try!` und kein `!` auf Laufzeitdaten.
- Oberflächentexte und Kommentare auf Deutsch, Bezeichner auf Englisch. Kommentare nur, wo das Warum nicht im Code steht.
- Gestaltung: `docs/DESIGN.md`, besonders „Nicht erlaubt“.
- Zwischenstände und offene Fragen als kurzer Kommentar ins eigene Issue, nicht in neue Dateien.
- Fremdcode nur mit GPL-3.0-verträglicher Lizenz, Eintrag in `THIRD_PARTY.md`.
