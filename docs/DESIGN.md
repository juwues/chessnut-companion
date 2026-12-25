# Gestaltung

Vorbild ist WhitePawn: dunkle, ruhige Fläche, das Brett ist der Held, eine einzige helle Hauptaktion am unteren Rand. Wir übernehmen das Prinzip, nicht die Figuren oder Illustrationen. Im Umgang orientieren wir uns an Apples eigenen Apps: Pills, weiche Tiefe, runde Ecken. Warm statt kühl.

## Grundsätze

1. **Das Brett zuerst.** In der Partie volle Breite, nichts liegt darüber. In der Auswertung zählt die Erklärung: Dort liegt der Text auf einer Karte, die sich über das Brett ziehen lässt. Der Zug, um den es geht, bleibt im Ausschnitt.
2. **Eine Hauptaktion je Bildschirm**, als gewölbter Balken mit Verlauf, Lichtkante und weichem Schatten.
3. **LED ist die Signalfarbe.** Bernstein markiert ausschließlich, was am echten Brett leuchtet oder den Nutzer zum Handeln auffordert.
4. **Text wie von einem Menschen.** Kurz, konkret, du-Form. „Dein Zug“, nicht „Du bist jetzt an der Reihe!“.
5. **Technik bleibt im Hintergrund.** Erst die Figur und was sie tut („Läufer schlägt den Turm auf d5“), das Kürzel („Lxd5“) nur leise daneben. In Texten ohne Brett daneben gar keine Felder und Kürzel.

## Nicht erlaubt

Verläufe in Lila/Blau, Funkel-Symbole, Emojis, Glassmorphism-Karten in Karten, Rahmen mit farbiger Kante links, Großbuchstaben-Labels über jeder Überschrift, erfundene Kennzahlen, Marketingtexte in der App, „KI-gestützt“.

## Werte

| Rolle | Dunkel | Hell |
| --- | --- | --- |
| Grund | `#17171A` | `#F6F4EF` |
| Bühne, hinter dem Brett in der Auswertung | `#0D0D0F` | `#E8E4DA` |
| Fläche | `#222226` | `#FFFFFF` |
| Text | `#F4F2EC` | `#1C1B19` |
| Text leise | `#A8A5AC` | `#65625B` |
| Hauptaktion, Verlauf | `#FFFEFA` nach `#E3DDCD` | `#45423B` nach `#1F1D1A` |
| Tippbar (Schrift, dazu dieselbe Farbe mit 14 % als Tönung) | `#A9D09B` | `#35682F` |
| Kräftige Linie für Markierungen | `#6E6B75` | `#8A857A` |
| Eingeschaltet, ausgewählt | `#4B7F44`, gewölbt `#4F8447` nach `#3F7037` | gleich |
| LED (als Text) | `#FFB23E` | `#8F5600` |
| Feld hell / dunkel | `#E9E4D4` / `#7A9270` | gleich |
| Gut | `#8DB580` | `#3B7035` |
| Fehler | `#E0A24C` | `#8A5A0B` |
| Patzer | `#EB7B67` | `#B23A2B` |

Kontrast: Text mindestens 4,5:1 auf Grund und Fläche, Zustände mindestens 3:1. Was man antippen kann, erkennt man an grüner Schrift auf zarter Tönung, nicht nur an der Form. Farbe trägt nie allein eine Bedeutung.

Schrift: SF Pro, Zahlen in Tabellenziffern. Abstände 4/8/12/16/24. Ecken 22 bei Flächen, 26 beim Startbalken, 20 bei Haupt- und Nebenaktion (ein Rechteck mit runden Ecken, keine Pill), kleine Knöpfe als Pill, das Brett 6, sein Rahmen 18. Tiefe nur an drei Stellen: Hauptaktion, Auswahl, Sprechblase des Coachs. Dazu kommt das Brett mit seinem Holzrahmen als Gegenstand. Inhaltsflächen sind flach und ohne Rand, wie die Abschnitte in den Einstellungen. Tippbare Kacheln und Eingabefelder bekommen eine feine Linie. Glas (`glassEffect`) nur für schwebende Leisten, nie auf Inhalten. Dynamic Type bis AX2, VoiceOver-Beschriftung für jedes Feld, Mindestziel 44 pt.

## Komponenten

Zu sehen in der Galerie: App im Simulator mit `-demo -galerie` starten, für hell zusätzlich `-hell`.

| Zweck | Baustein |
| --- | --- |
| Start einer Partie, Einstieg in etwas Großes | `MainBar` |
| Wichtigste Aktion / weitere Aktion, volle Breite | `.buttonStyle(.primary)` / `.secondary` |
| Kleine Aktion als Pill / Nebensache als reiner Text | `.buttonStyle(.compact)` / `.quiet` |
| Ein und aus | `Toggle`, Stil gilt überall |
| Regler | `Slider` mit `.tint(Color.active)` |
| Eine von wenigen Möglichkeiten | `SegmentedChoice`, mit Bild `ChoiceTile` |
| Inhalt gruppieren | `.panel()`, eigene tippbare Flächen `.outlined()` |
| Zug | `MoveLabel`, im Fließtext `MoveWording.text`, ohne Brett `MoveWording.short` |
| Schachbrett, immer im Holzrahmen | `BoardView` mit `.boardFrame()` |
| Coach | `CoachBubble`, Figur allein `CoachFigure`, Text immer als `CoachParagraphs` |
| Nutzer im Gespräch | `UserBubble`, vorgeschlagene Frage `SuggestedQuestion`, Antwortknöpfe `.compact` mit `.onUserSide()` |
| Leiste am unteren Rand | `safeAreaBar` mit `.bottomBar()` |
| Brett mit Text zum Hochziehen | `BoardDrawer` |

`.bordered` und `.tint(Color.ink)` an Schaltern und Reglern nicht verwenden, sie verlieren hell oder dunkel den Kontrast.

**Coach-Figur:** ein Springer mit Gesicht, als eigene Zeichnung in vier Stimmungen (ruhig, denkt, freut sich, besorgt). Klein neben Hinweisen, mittelgroß, wenn der Coach durch die Partie führt, groß nur, wenn der Coach im Mittelpunkt steht. Sie erscheint nur, wo der Coach etwas sagt, und nimmt nie dem Brett oder der Bedienung den Platz.

**Gespräch:** wie in Chat-Apps. Der Coach spricht links, der Nutzer antwortet rechts, auch mit Knöpfen. Tippt man auf eine Frage, wird sie an Ort und Stelle zur eigenen Nachricht. Ausnahme ist die laufende Partie: Dort bleibt es bei einer einzigen Blase, damit das Brett Platz behält.

**Sprache:** ein Gedanke je Satz, höchstens zwei Sätze je Absatz. Züge gebeugt im Satz („mit dem Läufer den Bauern auf b7 zu schlagen“), nie als Etikett. Wer einen besseren Zug nennt, nennt den Grund.

**Kopfleisten** sind durchsichtig, der Inhalt läuft darunter weich aus (`scrollEdgeEffectStyle(.soft)`). An Leisten am unteren Rand läuft er schon darüber aus (`.bottomBar()`), sonst schiene er durch die Knöpfe. Titel von Listen und Übersichten rollen mit dem Inhalt weg.

## Bewegung

Jede Bewegung erklärt einen Wechsel, sonst entfällt sie. Mit „Bewegung reduzieren“ wird überblendet.

**Grob schneiden.** Bei einem Wechsel bewegt sich eine Einheit: die Seite, die Karte oder ein Zug auf dem Brett. Texte, Symbole und Zahlen darin bekommen keine eigene Bewegung, alles läuft mit derselben Kurve (`Animation.page`). Die Coach-Figur steht still.

**Verwandeln nur, was dasselbe bleibt.** Ein Element geht nur dann in ein anderes über, wenn es auf beiden Seiten dieselbe Sache ist. Zwei verschiedene Knöpfe an derselben Stelle wechseln mit ihrer Seite. Die Kopfleiste von iOS formt ihre Knöpfe von selbst um, deshalb gehört der Knopf für die Einstellungen auf der Startseite zur Seite.

| Moment | Bewegung |
| --- | --- |
| Anfang zum ersten Zug | Die Karte gibt das Brett frei, ihr Text blendet über |
| Zug zum nächsten | Die Seite blendet als Ganzes über. Auf dem Brett steht erst die Lage davor, dann wird der Zug gespielt, dann erscheinen Pfeile |
| Frage angetippt | Der Knopf färbt sich zur Nachricht, die Karte fährt hoch, bis die ganze Antwort zu lesen ist |
| Neue Nachricht | blendet ein, die Karte oder Blase macht ihr Platz |

## Bildschirme

- **Einführung:** vier kurze Schritte, je eine Überschrift, ein Satz, eine Hauptaktion.
- **Start:** Brettstatus (ohne Brett nur „Brett verbinden“, verbunden Name und Akku), Brettbild mit letzter Stellung, Hauptaktion „Weiterspielen“ bzw. „Gegen Maia 1500 spielen“, darunter letzte Partien.
- **Neue Partie:** Umschalter Maia/Stockfish, Stärke als großer Wert mit Regler, Modellwahl bei Maia, Farbe (Weiß, Zufall, Schwarz), Hauptaktion.
- **Partie:** Gegnerzeile, Brett, Spielerzeile, Statuszeile, Zugliste, Werkzeugleiste (Zurücknehmen, Tipp, Brett drehen, Mehr). Der Coach spricht unter dem Brett in einer einzigen Sprechblase: Neue Nachrichten kommen darunter dazu, ältere werden leiser. Braucht sie Platz, wird das Brett kleiner, statt aus dem Bild zu rutschen. Der Live-Coach beginnt als einzelne Zeile, die man übergehen kann.
- **Auswertung, Übersicht:** Coach-Figur mit Fazit, Vergleich „Du“ und „Gegner“, darunter Details mit Engine und Spielstärke, zwei Wege: „Mit dem Coach durchgehen“ (Hauptaktion) und „Vollständige Analyse“.
- **Auswertung, mit dem Coach:** Brett, Zug in Worten, Sprechblase, „Was wäre besser gewesen?“ als Frage des Nutzers. Anfang und Ende ohne Brett mit großer Figur. Keine Zugtabelle.
- **Auswertung, vollständig:** Brett, gezeigter Zug mit Einstufung und Begründung, „Coach dazuholen“, Verlauf der Gewinnchance, Tabelle aller Züge mit Kürzeln.
- Beide Analysen haben unten dieselbe Leiste: „Zurück“ und „Nächstes Highlight“, am Anfang „Erstes Highlight“. Keine Pfeiltasten. Nur die vollständige Analyse hat dazu den Schalter „Nur Highlights“ (Standard an), ohne ihn heißt es „Nächster Zug“ bzw. „Erster Zug“. Der Coach bespricht immer nur erwähnenswerte Züge, gute wie schlechte, sein Fortschritt steht unter dem Titel.
- **Partien:** Liste, nach Monat.
- **Einstellungen:** Brett, Partie, Engines (Modelle laden), Lichess, Coach, Darstellung, Lizenzen.
