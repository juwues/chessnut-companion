# Product

<!-- impeccable:product-schema 1 -->

## Platform

ios

## Users

Ein Hobbyspieler (Stärke rund 900 bis 1500), der zu Hause am echten Brett gegen den Computer spielt, manchmal auch zu zweit am selben Brett oder online über Lichess, und aus seinen Partien lernen will. Das iPhone liegt neben dem Brett, oft ein kleines. Schachkürzel wie „Lxd5“ sind ihm nicht geläufig.

## Product Purpose

Die App macht aus einem elektronischen Schachbrett einen Trainingspartner: Gegner in passender Stärke, Züge über die LEDs des Bretts, ein Coach, der während und nach der Partie in Alltagssprache erklärt, was passiert ist. Gelungen ist sie, wenn der Nutzer nach einer Partie sagen kann, was er beim nächsten Mal anders macht.

## Positioning

Alles Wesentliche läuft auf dem Gerät: Stockfish, Maia 3 und die Coach-Texte. Eine KI, erreichbar über einen Einladungscode oder den eigenen Claude-Schlüssel, ergänzt ausführlichere Erklärungen und Antworten auf feste Fragen, ist aber nie Voraussetzung.

## Operating Context

- Während der Partie wandert der Blick zwischen Brett und Telefon. Text muss auf Armlänge und in wenigen Sekunden verständlich sein.
- Die Auswertung danach ist ruhiges Lesen auf dem Telefon, oft im Sitzen und mit einer Hand.

## Capabilities and Constraints

- iOS 26, SwiftUI, Swift 6. Der Kern (`Packages/CompanionCore`) baut auch unter Linux.
- Heute spricht die App nur mit dem Chessnut Go. Weitere Bretter sind geplant, deshalb nennt die Oberfläche einen Hersteller erst, wenn ein Brett verbunden ist. Ausnahme ist die erste Seite der Einführung: Dort steht, welche Bretter die App unterstützt.
- Ohne Brett ist jede Partie auf dem Bildschirm spielbar.
- Oberflächentexte auf Deutsch, du-Form.

## Brand Commitments

- Der Coach ist ein Springer mit Gesicht, gezeichnet in vier Stimmungen.
- Nah an Apples eigenen Apps, warm statt kühl. Verbindliche Werte und Regeln: `docs/DESIGN.md`.

## Evidence on Hand

Beispielpartien in `App/Demo/Demo.swift`. Screenshots jedes Bildschirms entstehen bei jedem CI-Lauf als Artefakt `screenshots`.

## Product Principles

1. Usability geht vor Coach-Figur und Zierde.
2. Erst die Figur und was sie tut, Technik und Kürzel höchstens als Zweitinfo.
3. Jede Behauptung des Coachs ist durch eine Engine-Variante belegt. Wer einen besseren Zug nennt, nennt auch den Grund.
4. Bewegung erklärt einen Wechsel, sie schmückt nicht.

## Accessibility & Inclusion

Dynamic Type bis AX2, VoiceOver für jedes Feld, Kontrast mindestens 4,5:1 bei Text, Mindestziel 44 pt, „Bewegung reduzieren“ wird beachtet.
