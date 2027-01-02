# Product

<!-- impeccable:product-schema 1 -->

## Platform

ios

## Users

Einsteiger und Gelegenheitsspieler. Im Mittelpunkt steht, wer abends zu Hause am echten Brett gegen den Computer spielt (Stärke rund 900 bis 1500) und aus seinen Partien lernen will. Das iPhone liegt neben dem Brett, oft ein kleines. Schachkürzel wie „Lxd5“ sind dort nicht geläufig.

Dazu kommen (Annahmen aus dem UX-Audit, keine Nutzertests):

- **Wiedereinsteiger**, die die Regeln gerade so kennen, unsicher spielen und nicht dauernd verlieren wollen.
- **Familie und Freunde**, oft unterschiedlich stark, am selben Gerät, jeder am eigenen oder über einen Link.
- **Ambitionierte**, die auf Lichess oder Chess.com spielen und genauer nachprüfen wollen. Für sie ist alles da, steht aber leiser.

## Product Purpose

Die App macht aus einem elektronischen Schachbrett einen Mitspieler und Trainingspartner: Gegner in passender Stärke, Züge über die LEDs des Bretts, ein Coach, der während und nach der Partie in Alltagssprache erklärt, was passiert ist. Sie soll Spaß machen, allein und mit anderen.

Gelungen ist sie, wenn man nach einer Partie sagen kann, was man beim nächsten Mal anders macht, und Lust auf dieses nächste Mal hat.

## Positioning

Alles Wesentliche läuft auf dem Gerät: Stockfish, Maia 3 und die Coach-Texte. Eine KI, erreichbar über einen Einladungscode oder den eigenen Claude-Schlüssel, ergänzt ausführlichere Erklärungen und Antworten auf feste Fragen, ist aber nie Voraussetzung.

## Operating Context

- Während der Partie wandert der Blick zwischen Brett und Telefon. Text muss auf Armlänge und in wenigen Sekunden verständlich sein.
- Die Auswertung danach ist ruhiges Lesen auf dem Telefon, oft im Sitzen und mit einer Hand.

## Capabilities and Constraints

- iOS 26, SwiftUI, Swift 6. Der Kern (`Packages/CompanionCore`) baut auch unter Linux.
- Die App spricht mit dem Chessnut Go und, als Beta, mit Chessnut Air, Air+, Pro und Move. Bretter anderer Hersteller sind geplant, deshalb nennt die Oberfläche einen Hersteller erst, wenn ein Brett verbunden ist. Ausnahme ist die Einführung: Dort steht, welche Bretter die App unterstützt.
- Ohne Brett ist jede Partie auf dem Bildschirm spielbar.
- Oberflächentexte auf Deutsch, du-Form.

## Brand Commitments

- **Ruhig im Alltag, mit Emotionen im richtigen Moment.** Beim Spielen, Lesen und Einstellen hält sich die App zurück. Diese Ruhe macht Platz für wenige Höhepunkte, und dort darf sie feiern und Spaß machen: Ein Sieg fühlt sich wie ein Sieg an.
- **Verlässlich, hochwertig, schnell zu verstehen.** Man findet sich ohne Anleitung zurecht. Nichts wirkt halbfertig, keine Partie geht verloren, und wenn etwas nicht klappt, sagt die App, warum und wie es weitergeht.
- **Sie ringt nicht um Aufmerksamkeit.** Keine Serien (Streaks), Punkte, Abzeichen oder Lootboxen, keine Mitteilungen, die zurücklocken. Wer wiederkommt, kommt wegen der nächsten Partie.
- Der Coach ist ein Springer mit Gesicht, eine 3D-Figur mit fünf Stimmungen, und hat keinen Namen. Er zeigt Emotionen, freut sich mit und bleibt nach einer Niederlage freundlich.
- Nah an Apples eigenen Apps, warm statt kühl. Verbindliche Werte und Regeln: `docs/DESIGN.md`.

## Evidence on Hand

Beispielpartien in `App/Demo/Demo.swift`. Bilder der Bildschirme entstehen bei jedem CI-Lauf als Artefakt `bilder` (`scripts/pictures.sh`), weitere Zustände nachts als `screenshots-…`.

## Product Principles

1. Usability und Verlässlichkeit gehen vor Coach-Figur und Effekten. Auch der schönste Moment verdeckt keine Aktion und hält niemanden auf.
2. Erst die Figur und was sie tut, Technik und Kürzel höchstens als Zweitinfo.
3. Jede Behauptung des Coachs ist durch eine Engine-Variante belegt. Wer einen besseren Zug nennt, nennt auch den Grund.
4. Die App entscheidet vor, statt viel zu fragen. Anpassen geht immer, Profi-Optionen stehen leiser.
5. Emotionen brauchen einen Anlass. Gefeiert wird, was in einer Partie oder beim Lernen gelungen ist, nie bloße Nutzung. Je seltener und größer der Anlass, desto größer die Geste.
6. Bewegung ist wohldosiert. Meist erklärt sie einen Wechsel, sie darf auch schmücken, aber nie, nur weil es geht.
7. Schach verbindet. Mitspielen und Teilen sind leicht und werden dort angeboten, wo man ohnehin daran denkt, aber nie aufgedrängt. Was man teilt, versteht auch, wer die App nicht hat und kein Schach spielt.

## Accessibility & Inclusion

Dynamic Type bis AX2, VoiceOver für jedes Feld, Kontrast mindestens 4,5:1 bei Text, Mindestziel 44 pt, „Bewegung reduzieren“ wird beachtet.
