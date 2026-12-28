# Gestaltung

Vorbild ist WhitePawn: dunkle, ruhige Fläche, das Brett ist der Held, eine einzige helle Hauptaktion am unteren Rand. Wir übernehmen das Prinzip, nicht die Figuren oder Illustrationen. Im Umgang orientieren wir uns an Apples eigenen Apps: Pills, weiche Tiefe, runde Ecken. Warm statt kühl.

## Grundsätze

1. **Das Brett zuerst.** Gemeint ist das, auf das man schaut. In der Partie ohne echtes Brett hat es volle Breite, nichts liegt darüber. Mit echtem Brett liegt das iPhone daneben: Dann steht groß, was zu tun ist oder wer dran ist, und das Brett auf dem Bildschirm wird kleiner. Beim Durchgehen mit dem Coach zählt die Erklärung: Dort liegt der Text auf einer Karte, die sich über das Brett ziehen lässt. In der vollständigen Analyse ist das Brett das Werkzeug: Es steht mit dem Verlauf fest, der Rest rollt darunter. Das Brett ist ein Gegenstand: Es bleibt quadratisch und gerahmt, wird verdeckt statt beschnitten, rückt so weit, dass der Zug zu sehen bleibt, und wird erst kleiner, wenn das nicht reicht.
2. **Gleiches sieht überall gleich aus.** Für jedes Element gibt es einen Baustein, ob Brett, Knopf oder Abschnitt. Wer abweicht, braucht einen Grund, der im Bildschirm liegt. Eine Hauptaktion je Bildschirm.
3. **Alltagssprache zuerst, Technik in die Details.** Kurz, konkret, du-Form. Ein Bildschirm sagt zuerst, worum es geht, dann, was es bedeutet, dann die Zahlen dazu. Vorn steht, was jemand ohne Vorwissen braucht: „Gegner“, „Läufer schlägt den Turm auf d5“. Engine, Elo und Kürzel („Lxd5“) stehen leise daneben oder in einem Abschnitt am Ende, außer man wählt sie dort gerade aus. Was sich in jeder Zeile einer Liste wiederholt, wie Art oder Herkunft, zeigt ein Zeichen vorn; Worte bleiben für das, was eine Zeile von der nächsten unterscheidet. Das Schachbrett auf dem Tisch heißt „Physisches Brett“, damit es niemand mit dem auf dem Bildschirm verwechselt, aber nur beim ersten Mal. Steht es schon im Titel oder in der Überschrift darüber, genügt „Brett“, auch auf Knöpfen („Brett verbinden“). Auch im Bild unterscheiden sie sich: Das auf dem Tisch steht schräg in 3D, das auf dem Bildschirm liegt flach.
4. **Gute Vorauswahl statt vieler Fragen.** Die App entscheidet für Einsteiger und Gelegenheitsspieler, zum Beispiel Maia als Gegner. Anpassen geht immer, Profi-Optionen bleiben erhalten, stehen aber leiser: Vorlieben in den Einstellungen, im Ablauf höchstens eine Zeile, die man für dieses eine Mal ändern kann. In einer Leiste steht nur, was man dort immer wieder braucht, Seltenes unter „Mehr“.
5. **Bewegung erklärt einen Zusammenhang.** Dasselbe Element darf sich verwandeln. Neuer Inhalt kommt als eine ruhige Einheit. Verschiedenes wechselt mit klarem Schnitt oder nacheinander, nie durchscheinend übereinander.

## Nicht erlaubt

Verläufe in Lila/Blau, Funkel-Symbole, Emojis, Glassmorphism-Karten in Karten, Rahmen mit farbiger Kante links, Großbuchstaben-Labels über jeder Überschrift, Mittelpunkte als Trenner („Zug 14, Lxd5“ mit Komma, sonst Halbgeviertstrich), erfundene Kennzahlen, Marketingtexte in der App, „KI-gestützt“.

## Werte

| Rolle | Dunkel | Hell |
| --- | --- | --- |
| Grund | `#17171A` | `#F6F4EF` |
| Bühne, hinter dem Brett in der Auswertung | `#0D0D0F` | `#E8E4DA` |
| Fläche | `#222226` | `#FFFFFF` |
| Filz, hinter den Bildern der Einführung | `#2E4634` nach `#3A5841` | gleich |
| Text | `#F4F2EC` | `#1C1B19` |
| Text leise | `#A8A5AC` | `#65625B` |
| Hauptaktion, Verlauf | `#FFFEFA` nach `#E3DDCD` | `#45423B` nach `#1F1D1A` |
| Tippbar (Schrift, dazu dieselbe Farbe mit 14 % als Tönung) | `#A9D09B` | `#35682F` |
| Kräftige Linie für Markierungen | `#6E6B75` | `#8A857A` |
| Eingeschaltet, ausgewählt | `#4B7F44`, gewölbt `#4F8447` nach `#3F7037` | gleich |
| Grund des Coachs, helles Holz | `#E2C79A` | gleich |
| LED (als Text) | `#FFB23E` | `#8F5600` |
| Feld hell / dunkel | `#E9E4D4` / `#7A9270` | gleich |
| Gut | `#8DB580` | `#3B7035` |
| Fehler | `#E0A24C` | `#8A5A0B` |
| Patzer | `#EB7B67` | `#B23A2B` |

Kontrast: Text mindestens 4,5:1 auf Grund und Fläche, Zustände mindestens 3:1. Was man antippen kann, erkennt man an grüner Schrift auf zarter Tönung, nicht nur an der Form. Gesperrt sind Startbalken, Nebenaktionen und kleine Knöpfe flach mit leiser Schrift statt durchscheinend. Farbe trägt nie allein eine Bedeutung. Ein Häkchen sagt, dass etwas einmal geklappt hat. Was sich jederzeit ändern kann, zeigt ein Punkt neben dem Text. Bernstein markiert ausschließlich, was am echten Brett leuchtet oder dort zu tun ist.

Schrift: SF Pro, Zahlen in Tabellenziffern. Abstände 4/8/12/16/24. Ecken 22 bei Flächen, 26 beim Startbalken, 20 bei Haupt- und Nebenaktion (ein Rechteck mit runden Ecken, keine Pill), kleine Knöpfe als Pill, das Brett 6, sein Rahmen 18. Tiefe nur an drei Stellen: Hauptaktion, Auswahl, Sprechblase des Coachs. Dazu kommen das Brett mit seinem Holzrahmen als Gegenstand und das schwebende Fenster der Einführung. Inhaltsflächen sind flach und ohne Rand, wie die Abschnitte in den Einstellungen. Tippbare Kacheln und Eingabefelder bekommen eine feine Linie. Glas (`glassEffect`) nur für schwebende Leisten, nie auf Inhalten. Dynamic Type bis AX2: Bei sehr großer Schrift steht untereinander, was sonst nebeneinander steht, und kein Wort bricht mittendrin um. Dazu VoiceOver-Beschriftung für jedes Feld, Mindestziel 44 pt.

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
| Selten geänderte Werte untereinander | `OptionList` mit `ChoiceRow` (Menü) und `ToggleRow` |
| Person zur Wahl | `PersonTile` |
| Technische Angaben am Ende | `DetailSection` |
| Art und Herkunft einer Partie | `GameMark` |
| Zug | `MoveLabel` (beim Schlagen liegt die schlagende Figur vorn, die geschlagene versetzt dahinter), im Fließtext `MoveWording.text`, ohne Brett `MoveWording.short` |
| Brett verbinden | `ConnectBoardButton`, in Listen `BoardRow`, beides mit `.boardSearchWindow()` an der Wurzel des Fensters |
| Physisches Brett ist gerade verbunden | `ConnectedLabel`, im `ConnectedBoardMenu` mit „Brett trennen“. Während der Partie nicht: Dort meldet sich nur ein getrenntes Brett, trennen lässt es sich unter „Mehr“ |
| Schachbrett, immer im Holzrahmen | `BoardView` mit `.boardFrame()` |
| Physisches Brett als Gegenstand auf dem Tisch | `TableBoard`, Bilder aus `scripts/table-board.py` |
| Coach | `CoachBubble`, Figur allein `CoachFigure`, Text immer als `CoachParagraphs`. Wartet man auf ihn, steht dort `TypingIndicator`, nie ein Ladekreis |
| Nutzer im Gespräch | `UserBubble`, vorgeschlagene Frage `SuggestedQuestion`, Antwortknöpfe `.compact` mit `.onUserSide()` |
| Werkzeug während der Partie | `ToolButton`, mit Auswahl `ToolMenu` |
| Was am echten Brett zu tun ist, auf Armlänge lesbar, und nach jeder Partie das Ergebnis | `BoardHeadline` |
| Etwas geht gleich von selbst weiter | `CountdownRing` um den Knopf, der es sofort auslöst |
| Text und Hauptaktion eines Fensters | `WindowMessage`, `.windowAction()` |
| Leiste am unteren Rand | `safeAreaBar` mit `.bottomBar()` |
| Brett mit Text zum Hochziehen | `BoardDrawer`, nur mit dem Coach |
| „Zurück“ und Hauptaktion in der Auswertung | `StepBar` |

`.bordered` und `.tint(Color.ink)` an Schaltern und Reglern nicht verwenden, sie verlieren hell oder dunkel den Kontrast.

**Coach-Figur:** ein Springer mit Gesicht in vier Stimmungen (ruhig, denkt, freut sich, besorgt), als Avatar auf rundem Grund aus hellem Holz. Der Kreis schneidet ihn unten ab, oben ragt nur das Ohr heraus und zeigt die Stimmung mit: gespitzt oder angelegt. Neben jeder Sprechblase ist er gleich groß (44), nur wo er im Mittelpunkt steht, größer (72). Sie erscheint nur, wo der Coach etwas sagt, und nimmt nie dem Brett oder der Bedienung den Platz.

**Gespräch:** wie in Chat-Apps. Der Coach spricht links, der Nutzer antwortet rechts, auch mit Knöpfen. Er schreibt nicht, sondern tippt kurze, feste Fragen an, höchstens drei auf einmal und nur solche, die zum Zug passen. Eine angetippte Frage wird an Ort und Stelle zur eigenen Nachricht, die Antwort erscheint direkt darunter, die übrigen Fragen bleiben stehen. Wo der Nutzer zieht, in der Partie und beim Suchen des besseren Zugs, bleibt es bei einer einzigen Blase, damit das Brett Platz behält.

**Sprache:** ein Gedanke je Satz, höchstens zwei Sätze je Absatz. Züge gebeugt im Satz („mit dem Läufer den Bauern auf b7 zu schlagen“), nie als Etikett. Wer einen besseren Zug nennt, nennt den Grund. Was ein Knopf erst beantwortet, steht nicht schon im Text darüber.

**Leisten** oben und unten sind durchsichtig, der Inhalt läuft darunter unscharf aus (`scrollEdgeEffectStyle(.soft)`), auch das Brett. Keine deckende Fläche und kein Farbverlauf. Deckend sind nur die Knöpfe darin, damit nichts durch ihre Beschriftung scheint. Titel von Listen und Übersichten rollen mit dem Inhalt weg.

## Bewegung

Mit „Bewegung reduzieren“ wird überblendet.

Eine Einheit ist die Seite, die Karte oder ein Zug auf dem Brett, alles mit derselben Kurve (`Animation.page`). Nur wenn sich das ganze Brett dreht, dauert es etwas länger. Texte, Symbole und Zahlen darin bewegen sich nicht für sich. Auch der Coach hält still; nur seine Miene regt sich, wenn sie etwas zu sagen hat, nach einem Seitenwechsel erst, wenn die neue Seite steht. Die Kopfleiste von iOS formt Knöpfe beim Seitenwechsel von selbst ineinander um. Der Knopf für die Einstellungen gehört deshalb auf der Startseite zur Seite.

| Moment | Bewegung |
| --- | --- |
| Züge, Ende | Zwei Bildschirme, sie blenden ineinander über |
| Zug zum nächsten | Die Seite blendet als Ganzes über. Auf dem Brett steht erst die Lage davor, dann wird der Zug gespielt, dann erscheinen Pfeile |
| Aufgabe gelöst oder Lösung gezeigt | Die Auflösung blendet als Ganzes über die Aufgabe, Überschrift und Brett bleiben stehen |
| Einführung öffnen, schließen | Das Fenster blendet als Ganzes ein und aus und wächst dabei kaum merklich, die App dahinter wird dunkler und wieder hell |
| Bild in der Einführung | Spielt einmal vor, was der Text sagt, und bleibt dann stehen |
| Frage angetippt | Der Knopf färbt sich zur Nachricht, die Karte fährt hoch, bis die ganze Antwort zu lesen ist |
| Der Coach ändert seine Stimmung | Er kommt mit der Miene der Seite davor und wechselt mit einem Blinzeln in die neue. Bleibt die Stimmung gleich, regt sich nichts |
| Das physische Brett kommt oder geht | Auf der Startseite legt sich das flache Brett auf den Tisch oder richtet sich wieder auf. Erst gehen die Figuren, dann dreht sich das leere Brett, dann stehen die anderen da. Zwei Bilder sind nie durchscheinend übereinander zu sehen, und darunter bleibt alles an seinem Platz. Mit „Bewegung reduzieren“ blendet erst das eine aus, dann das andere ein |
| Das Brett wird gesucht | Dünne, fast durchsichtige Kreise liegen auf dem Tisch, kommen langsam unter dem Brett hervor und verblassen. Mit „Bewegung reduzieren“ stehen sie |
| Der Coach überlegt | Sein Blick wandert ab und zu, solange er rechnet oder auf eine Antwort wartet |
| Der Coach schreibt | Drei Punkte heben sich nacheinander, wie in Chat-Apps. Steht noch nichts in der Blase, ist sie klein und wächst, sobald der Text da ist. Mit „Bewegung reduzieren“ werden die Punkte nur heller und dunkler |
| Neue Nachricht | blendet ein, die Karte oder Blase macht ihr Platz |

## Bildschirme

- **Einführung:** großes schwebendes Fenster mit Rand ringsum, dahinter bleibt die App abgedunkelt zu sehen. Es ist kein Sheet und lässt sich nicht wegziehen, „Intro überspringen“ schließt es. Fünf Seiten zeigen je eine Fähigkeit: oben gut zur Hälfte ein Bild auf Filz, darunter Titel und zwei kurze Sätze. Die Bilder bestehen aus echten Bausteinen der App, keine Symbole und keine Sammelbilder. Die letzte Seite richtet ein: Brett, Spielstärke, Engine mit ihrer Wirkung auf das Spiel, Live-Coach, Lichess, zwischen festen Leisten oben und unten, alles freiwillig und schon so vorgewählt, dass es für Gelegenheitsspieler passt (Maia 3, „Ab und zu“, Live-Coach an). „Ich lerne noch“ schaltet auch die Zielfelder am Brett ein. „Fertig“ schließt nur, die erste Partie beginnt wie jede andere auf der Startseite. Es steht dort bewusst zweimal: Der Knopf oben rechts bleibt, weil man ihn von den Seiten davor an dieser Stelle kennt. Kommt eine wichtige Fähigkeit dazu, ersetzt sie eine Seite, statt den Weg zu verlängern.
- **Gegner und Ergebnis in Worten:** Der Computer ist immer als Computer zu erkennen, am Wort oder in der Partienliste am Symbol, denn „Gelegenheitsspieler“ allein klingt nach einem Menschen. Seine Stärke steht nur, wo sie etwas nützt: wo man sie wählt und bei gespielten Partien, die Elo-Zahl leise dabei. Die Engine steht nur in den Details. Das Ergebnis ist ein Satz („Du hast nach einem Zug aufgegeben“), kein Stichwort.
- **Start:** Brettstatus (ohne Brett nur „Physisches Brett verbinden“, verbunden Name und Akku, antippen zeigt „Brett trennen“), Brettbild passend zur Hauptaktion (bei „Weiterspielen“ die letzte Stellung dieser Partie, sonst die Grundstellung; mit verbundenem Brett die Figuren, die gerade darauf stehen, schräg in 3D, bei gleicher Höhe, damit darunter nichts verrutscht), Hauptaktion „Neue Partie“ gegen den Computer, darunter als Nebenaktionen „Zu zweit“ und „Online“. Ist eine Partie unterbrochen, heißt die Hauptaktion „Weiterspielen“, und alle drei Wege stehen klein darunter. Dann letzte Partien.
- **Neue Partie:** je Art ein Bildschirm mit einer großen Frage, darunter eine Liste mit allem, was meist so bleiben kann. Der Wert steht in der Zeile, Auswahl und Erklärung erst im Menü. Die erste Zeile ist immer das Brett: „Verbunden“ mit „Brett trennen“ im Menü, sonst „Verbinden“.
  - **Gegen Computer:** groß die Stärke in Worten mit einem Satz zur Wirkung, der Elo-Zahl (antippen und genau eingeben) und dem Regler. Passt eine Engine den Wunsch an, steht das an der Stelle des Satzes. Liste: Farbe („Im Wechsel“ vorgewählt), Bedenkzeit, Engine (nur für diese Partie), Live-Coach. Alles passt ohne Rollen auf das kleinste iPhone.
  - **Zu zweit:** oben die Wahl „Ein iPhone“ oder „Zwei iPhones“, sie bleibt fürs nächste Mal. An einem: „Wer spielt?“ mit zwei freiwilligen Namen, Weiß oben, dazwischen der Knopf zum Tauschen. Liste: Bedenkzeit, Live-Coach (aus, für beide oder nur für einen). An zweien: „Wie heißt du?“ und die eigene Farbe, Hauptaktion „Mitspieler einladen“, darunter „Code scannen“.
  - **Einladen und Beitreten:** Fenster mit einem Bild oben, dem Code oder der Kamera, und darunter einem Satz, was der andere tun muss. Haben sich beide gefunden, schließt es sich von selbst, und die Partie steht da. Dauert es länger, sagt es, woran es liegen kann.
  - **Online:** „Gegen wen?“ mit Zufall (vorgewählt), „Per Link“, den letzten Gegnern und „Name“ nebeneinander. Liste: Farbe (außer beim Zufallsgegner), Bedenkzeit, Gewertet. Herausforderungen an dich stehen darüber. Während des Wartens steht an der Stelle der Hauptaktion, worauf, daneben „Abbrechen“, bei einem Link darunter „Link verschicken“ als Hauptaktion.
  - **Stellung vom physischen Brett:** Steht auf dem verbundenen Brett eine eigene Stellung, heißt die Hauptaktion bei „Gegen Computer“ und „Zu zweit“ „Mit Grundstellung starten“, darunter steht „Mit Brettstellung weiter“. Gegen den Computer weicht dafür die Figur über der Stärke, damit weiter alles ohne Rollen zu sehen ist. Das öffnet ein Fenster für das, was noch fehlt: das Brett, wie es gerade dasteht, mit deiner Farbe unten wie in der Partie danach, „Wer ist am Zug?“ mit der Wahl zwischen Weiß und Schwarz oder dem Satz, warum es feststeht, gegen den Computer dazu die schon gewählte Farbe. Hauptaktion „Ab hier starten“. Passt die Stellung nicht, steht statt der Frage in Bernstein, was am Brett zu ändern ist. „Stellung umdrehen“ steht nur unter dem Brett, wenn zu wenige Bauern zeigen, von welcher Seite Weiß spielt. Alle anderen sehen davon nichts, auch keinen Knopf.
- **Partie:** Gegnerzeile, Brett, Spielerzeile (mit Bedenkzeit steht rechts die Restzeit), Statuszeile, Zugliste, Werkzeugleiste (Zurücknehmen, Tipp, Vorlesen; dessen Symbol zeigt, ob etwas vorgelesen wird). Der Coach spricht unter dem Brett in einer einzigen Sprechblase: Neue Nachrichten kommen darunter dazu, ältere werden leiser. Braucht sie Platz, wird das Brett kleiner, statt aus dem Bild zu rutschen. Der Live-Coach beginnt als einzelne Zeile, die man übergehen kann. Zu zweit heißen die Seiten nach den eingetragenen Namen, sonst „Weiß“ und „Schwarz“ statt „Du“ und „Gegner“, weil beide auf denselben Bildschirm schauen. Die Übergabe zwischen Mensch und Computer steht unter „Mehr“, ebenso „Physisches Brett verbinden“ und „… trennen“. Reißt die Verbindung ab, steht das direkt unter dem Brett. Meldet sich der Live-Coach, steht oben „Gegner wartet kurz“, und ein Ring um das Kreuz läuft ab, bis er zieht. „Zurücknehmen“ steht immer nur einmal da: in der Leiste oder, solange der Coach es anbietet, bei ihm. Sein Platz in der Leiste bleibt dann frei. Online stehen unten „Aufgeben“ (anfangs „Abbrechen“), „Remis anbieten“ und „Vorlesen“; an der Stelle des Coachs erscheint, was der Gegner vorschlägt oder ob die Verbindung fehlt. Reicht der Platz dafür nicht, wird auch hier das Brett kleiner. An zwei iPhones ist es derselbe Bildschirm; fehlt der andere länger als zwei Sekunden, steht dort auch der Weg, an diesem iPhone zu zweit weiterzuspielen. In der ersten Partie mit Bedenkzeit weist eine Zeile einmalig auf die große Uhr hin.
- **Partie am echten Brett:** oben groß (`BoardHeadline`) der Zug zum Nachziehen oder die Korrektur in Bernstein, sonst der Status mit dem letzten Zug darunter. Die Überschrift hält Platz für zwei Zeilen, damit das Brett nicht springt. Der Titel in der Kopfleiste sagt nie dasselbe wie sie. Spielerzeilen nur mit Bedenkzeit und online, denn die geschlagenen Figuren liegen neben dem Brett.
- **Partie, Anfang und Ende:** Vor deinem ersten Zug erinnert der Coach unter dem Brett an deinen Vorsatz, danach schweigt er dazu. Das Ende sieht mit und ohne echtes Brett gleich aus und beantwortet drei Fragen der Reihe nach. Wie ging es aus: groß das Ergebnis, direkt darunter der Satz, warum, dann die Schlussstellung in der Breite von Überschrift und Knöpfen. Wie geht es weiter: „Partie auswerten“ als Hauptaktion und gleich darunter die Revanche, beides ohne Rollen zu sehen; das Brett wird dafür notfalls kleiner. Was nehme ich mit: der Coach, nur wenn er etwas zu sagen hat, mit der Frage nach einem stärkeren oder schwächeren Gegner und deinem Vorsatz, die Bilanz in Worten statt als Zahlenreihe. Spielerzeilen und Züge fehlen, die gehören in die Auswertung. Räumt man am Brett schon ab, bleibt das Ergebnis stehen.
- **Schachuhr, Partie im Querformat:** zwei gleich große Flächen, die laufende grün gefüllt, in den letzten 30 Sekunden rot. Ziffern so groß wie möglich, auf beiden Seiten gleich. Ist die Zeit einer Seite um, bleibt ihre Fläche rot. Darunter eine Zeile mit dem, was gerade zu tun ist, und die Werkzeuge Zum Brett, Anhalten, Tauschen. Kein Brett.
- **Computer spielt weiter:** Fenster aus denselben Bausteinen wie „Neue Partie“: für wen, Stärke, Engine in der Liste, Hauptaktion.
- **Partiedetails, Einstieg in die Auswertung:** zuerst Ergebnis und Gegner („Verloren gegen den Computer“), darunter leise, wie es endete, schon während der Coach noch rechnet. Zu zweit gilt diese Zeile für beide („Anna gewinnt gegen Ben“). Bei Partien vom Brett lässt sich das Ergebnis gleich dort eintragen. Dann Coach-Figur mit Fazit und einem Satz, was sie beim Durchgehen zeigt, Vergleich „Du“ und „Gegner“ mit deinem Schnitt der Partien davor leise unter deinen Werten („sonst 68 %“), darunter Details mit Eröffnung, Engine und Spielstärke, zwei Wege: „Mit dem Coach durchgehen“ (Hauptaktion) und „Vollständige Analyse“. Zu zweit steht über dem Coach „Der Coach spricht mit“ und die Wahl zwischen Weiß und Schwarz.
- **Partiedetails, unterbrochene Partie:** dieselbe Seite, solange die Partie nicht zu Ende ist, ohne Coach und Auswertung. Zuerst, welche es ist („Unterbrochene Partie gegen den Computer“), darunter leise, wo sie steht („Zug 7, du bist dran“), dann die letzte Stellung und Details, mit Bedenkzeit auch die Restzeiten. Einzige Aktion ist „Weiterspielen“. Online steht dabei, dass es bei Lichess weitergegangen sein kann. Wer von hier zu Ende spielt, findet beim Zurückgehen die Auswertung.
- **Auswertung, mit dem Coach:** beginnt sofort beim ersten Highlight. Brett, Zug in Worten, Sprechblase, darunter die Fragen des Nutzers, „Was wäre besser gewesen?“ zuerst. Bei Fehlern zieht er erst selbst: Das Brett zeigt die Lage davor, der Fehler ist als roter Pfeil eingezeichnet, die Karte liegt unten. Zur Wahl stehen „Gib mir einen Tipp“, „Zeig die Lösung“ und mit verbundenem Brett „Ich probiere es am Brett“. Hier sagt der Coach immer nur einen Satz, der nächste ersetzt ihn: Die Antworten müssen unter dem Brett zu sehen sein, ohne zu rollen, bei sehr großer Schrift wenigstens die erste. Nach einem Fehlversuch genügt ein Tipp aufs Brett für den nächsten. Erklärt wird danach. Das Ende ohne Brett mit großer Figur und ohne Fragen. Keine Zugtabelle.
- **Auswertung, vollständig:** zum Nachschlagen und Ausprobieren, ohne Coach und ohne Karte. Fest stehen das Brett und direkt darunter der Verlauf der Gewinnchance mit Punkten an den Highlights, dem aktuellen Wert und der Bewertung von Stockfish. Darunter rollen: der gezeigte Zug mit Einstufung und höchstens einem Satz Zahlen, „Züge zur Wahl“ (was Stockfish spielen würde und wie oft Menschen dieser Stärke so ziehen, der gespielte Zug mittendrin), „So könnte es weitergehen“ als Zugfolge zum Antippen, die Tabelle aller Züge, die Einstufungen beider Seiten. Alle Zahlen gelten aus Sicht des Nutzers, damit Verlauf und Bewertung dasselbe sagen. Auf dem Brett darf man jederzeit eigene Züge machen. Neben der Partie heißt die Hauptaktion „Zur Partie“.
- **Ab hier weiterspielen:** kleine Aktion in beiden Analysen, beim Coach am Ende des Gesprächs, sie meint die gezeigte Stellung. Das Fenster hat dieselben Bausteine wie „Computer spielt weiter“, nur ohne Farbwahl. Von der Partie führt „Zurück“ an dieselbe Stelle der Auswertung.
- Beide Analysen haben unten dieselbe Leiste: „Zurück“ und die Hauptaktion. Keine Pfeiltasten. Die vollständige beginnt mit der Ausgangsstellung und geht Zug für Zug („Erster Zug“, „Nächster Zug“). Der Schalter „Nur Highlights“ (Standard aus) steht bei der Zugtabelle und gilt für beide: Er kürzt die Tabelle, und die Hauptaktion springt von Highlight zu Highlight. Der Coach bespricht immer nur erwähnenswerte Züge, gute wie schlechte, sein Fortschritt steht unter dem Titel.
- **Physisches Brett verbinden:** ein Fenster für alle Stellen, an denen man das Brett verbindet. Oben das Brett schräg in 3D, grau und mit leisen Kreisen auf dem Tisch, solange gesucht wird, darunter ein Satz und zwei Tipps. Verbunden bekommt es Farbe, ein grünes Häkchen und die echte Stellung, dann schließt sich das Fenster von selbst. Wird nichts gefunden, endet die Suche mit den zwei wahrscheinlichsten Ursachen und „Noch einmal suchen“. Sucht die App beim Start von selbst, bleibt sie still. Ein getrenntes Brett sucht sie erst wieder, wenn man es verbindet.
- **Partien vom Brett:** Fenster mit einem Satz zur Lage und einer Hauptaktion. Geladen wird die neueste Partie, auf dem Brett bleibt sie liegen. Liegen dort mehrere, gibt es den Schalter „Ältere Partien laden“ (immer erst aus) mit dem Hinweis, dass die jüngeren dafür vom Brett gelöscht werden. Während der Übertragung bleibt es offen. Geladene Partien führen direkt zur Auswertung. Auf der Startseite steht der Weg dorthin nur, wenn etwas Neues auf dem Brett liegt, unter „Partien“ immer.
- **Partien von Lichess:** Fenster mit der Frage „Welche Partie möchtest du auswerten?“ und den eigenen Partien, darunter „Ältere Partien laden“. Antippen führt direkt zur Auswertung, erst dann liegt die Partie in der App. Ohne Anmeldung steht dort nur, wozu sie gut ist.
- **Partien:** Liste nach Monat, zuletzt gespielte zuerst. Unter dem Gegner steht, woran man die Partie wiedererkennt: der entscheidende Moment („Dame verloren in Zug 12“), sonst die Eröffnung. Vorn zeigt ein Zeichen die Art, mit denselben Symbolen wie die Wege zu einer neuen Partie; der Computer ist ein Prozessor, kein Bildschirm, denn gemeint ist die Intelligenz, nicht das Gerät. Vom Brett geladene tragen das Schachbrett aus „Partien laden“. Alle Zeichen haben denselben Stil und dieselbe leise Farbe, keins sticht heraus. In Fenstern, deren Titel die Herkunft schon nennt, fällt es weg. Rechts oben steht das Ergebnis oder „Unterbrochen“; ist es bei einer Partie vom Brett offen, steht dort nichts. Passt es nicht neben den Titel, rückt es darunter. Jede Zeile öffnet die Partiedetails, keine führt direkt ans Brett: Gleich aussehende Zeilen tun dasselbe. VoiceOver sagt alles in Worten. Löschen durch Wischen nach links, auf der Startseite durch langes Drücken.
- **Einstellungen:** oben drei Zeilen, die auf eigene Seiten führen, darunter Vorlesen, Lichess, Darstellung, Lizenzen. Auf eine Seite gehört nur, was ohne ihr Thema nichts bewirkt. Die Seiten: „Physisches Brett“ (Verbindung, LEDs, Töne; vorn steht nur, ob es verbunden ist), „Computer-Gegner“ (Engine, Tempo, Maia-Modelle) und „Coach“ (Live-Coach, „Erweiterte Intelligenz“ für die KI: vorn der Einladungscode, der eigene Claude-Schlüssel als leiser Wechsel darunter). Je Thema eine Fläche, die Erklärung direkt darunter und nur zu diesem Thema. Dienste und Geräte werden verbunden und getrennt; vom Schlüssel ist nur die Rede, wo man ihn eingibt. Bevor Daten das Gerät verlassen, fragt ein Dialog und nennt den Empfänger.
