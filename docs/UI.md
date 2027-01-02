# Oberfläche im Einzelnen

Ein Nachschlagewerk: Lies nur den Abschnitt zu dem, woran du arbeitest. Die Regeln dahinter stehen in [DESIGN.md](DESIGN.md). Was sich aus ihnen oder aus dem Code ergibt, gehört nicht hierher, nur Entscheidungen, die man beidem nicht ansieht. Ändert sich ein Bildschirm, ändert sich sein Abschnitt mit.

## Bausteine

Zu sehen in der Galerie: App im Simulator mit `-demo -galerie` starten, für hell zusätzlich `-hell`.

| Zweck | Baustein |
| --- | --- |
| Start einer Partie, Einstieg in etwas Großes | `MainBar`. Sein Zeichen sagt, was passiert: Das Dreieck startet, die Person meldet an, die Lupe wertet aus |
| Wichtigste Aktion / weitere Aktion, volle Breite | `.buttonStyle(.primary)` / `.secondary`, unter dem Brett der Analyse `.primary` mit `.controlSize(.small)` |
| Zusatzpaket freischalten | `.buttonStyle(.unlock)`, die Hauptaktion in Lila, nur im Fenster zum Zusatzpaket |
| Kleine Aktion als Pill / Nebensache als reiner Text | `.buttonStyle(.compact)` / `.quiet` |
| Knopf, der nur wartet, bis etwas von selbst fertig ist | `.waiting(_:progress:)` statt `.disabled`, die Beschriftung sagt, worauf („Video entsteht“) |
| Ein und aus | `Toggle`, Stil gilt überall |
| Regler | `Slider` mit `.tint(Color.active)` |
| Eine von wenigen Möglichkeiten | `SegmentedChoice`, bei Weiß oder Schwarz mit dem König davor, mit Bild `ChoiceTile` |
| Inhalt gruppieren | `.panel()`, eigene tippbare Flächen `.outlined()` |
| Selten geänderte Werte untereinander | `OptionList` mit `ChoiceRow` (Menü) und `ToggleRow`. Der Wert vor dem Pfeil steht immer neutral, auch in den Einstellungen |
| Person zur Wahl | `PersonTile` |
| Technische Angaben am Ende | `DetailSection`, mit eigener Überschrift, eine Zeile mit Erklärung dahinter in Grün mit Info-Zeichen |
| Art und Herkunft einer Partie | `GameMark` |
| Zug | `MoveLabel`, nur Worte, denn sie nennen die Figuren schon, im Fließtext `MoveWording.text`, ohne Brett `MoveWording.short` |
| Figur, die für jemanden oder einen Beginn steht: Gegner, Seite, neue Partie | `PieceTile`, dieselbe geschnitzte Figur wie auf dem Brett der Startseite, aus `scripts/table-board.py` |
| Figur, an der man die Stellung abliest: in der Zugliste, auf „Züge zur Wahl“ und die geschlagenen | `FieldPiece`, flach wie auf dem Brett und immer auf einem seiner Felder, Schwarz auf hellem, Weiß auf dunklem. Die geschlagenen stehen zusammen auf einem (`CapturedPieces`). Reicht der Platz neben Name und Uhr nicht, lassen sie sich wischen |
| Brett verbinden | `ConnectBoardButton`, überall die kleine Pill „Verbinden“ mit dem Bluetooth-Zeichen in Grau und einem Plus, auf der Startseite bald nur das Zeichen in einem Kreis, in Listen `BoardRow`, beides mit `.boardSearchWindow()` an der Wurzel des Fensters |
| Bluetooth-Schachbrett oder das andere Gerät ist gerade verbunden | `ConnectedLabel`: voller Punkt für verbunden, halber für schwach, leerer Ring für nicht da, immer mit Wort, nie tippbar. Beim anderen Gerät steht es ständig unter dem Namen des Gegners. Beim Brett im `ConnectedBoardMenu` mit „Brett trennen“. Während der Partie nicht: Dort meldet sich nur ein getrenntes Brett, trennen lässt es sich unter „Mehr“ |
| Flaches Schachbrett, immer im Rahmen, die Koordinaten stehen darin wie auf einem echten Brett | `BoardView` mit `.boardFrame()`, nur die Felder `BoardSurface`. Das Aussehen (`boardStyle`) kommt von der Wurzel, nie vom einzelnen Bildschirm |
| Brett als Gegenstand auf dem Tisch, zum Ansehen | `TableBoard`, je Brettdesign ein Bild aus `scripts/table-board.py`. Die Koordinaten liegen wie aufgedruckt auf dem Rahmen, die Zahlen rechts, weil links die Figuren sie verdecken |
| Brett der Partie, in 3D oder flach, in beidem zum Ziehen | `TurningBoard` um ein `BoardView` |
| Brett als Symbol, einfarbig neben SF Symbols | `Image(.physicalBoard)` für das auf dem Tisch, `Image(.screenBoard)` für das auf dem Bildschirm, beide aus `scripts/board-symbols.py`. In Apples Bibliothek gibt es kein schräges Schachbrett, das erste ist deshalb in VectorCraft nach `graph.3d` und `checkerboard.rectangle` gezeichnet |
| Lichess oder Chess.com selbst ist gemeint, etwa das Konto oder der Import | `Image(ChessPlatform.icon)`, das Logo einfarbig in Grau (`inkMuted`), auch im Menü, samt den Symbolen daneben, aus `scripts/platform-symbols.py`. Geht es ums Online-Spielen überhaupt, die Weltkugel |
| Etwas Großes laden, das sich abbrechen lässt | `DownloadButton`, wie im App Store: Die Pill „Laden“ wird zum Ring mit einem X darin. Er dreht sich, bis die ersten Daten da sind, dann zeigt er den Fortschritt. Klappt es nicht, steht das in der Zeile, und die Pill heißt „Erneut laden“ |
| Coach | `CoachBubble`, Figur allein `CoachFigure`, Filme aus `scripts/coach-figure.py`, Text immer als `CoachParagraphs`. Wartet man auf ihn, steht dort `TypingIndicator`, nie ein Ladekreis |
| Zeichen ohne Wort, wo die Kopfleiste von iOS fehlt | `.round`, nur in der Partie im Querformat |
| Nutzer im Gespräch | `UserBubble`, vorgeschlagene Fragen `SuggestedQuestions` mit `SuggestionPill`, noch gesperrt in Lila mit Schloss (`isLocked`), andere Aktionen `.compact` mit `.onUserSide()` |
| Werkzeug während der Partie | `ToolButton` |
| Was am echten Brett zu tun ist, auf Armlänge lesbar, und nach jeder Partie das Ergebnis | `BoardHeadline` |
| Einer Aktion sieht man sonst nicht an, dass sie angekommen ist, etwa einer Wahl in einem Menü, das sich dabei schließt | `Notice` mit `.notice()`: Zeichen und wenige Wörter über der unteren Leiste, geht nach drei Sekunden von selbst, beim Antippen sofort und sobald der Coach etwas sagt. Nicht, wo ein Schalter, eine Zeile oder der Bildschirm die Änderung schon zeigt. Auch, warum ein Zug auf dem Bildschirm nicht geht (`.refusal`), denn sonst bliebe das Antippen ohne Spur. Dort steht der Grund als zweite Zeile, und der Hinweis bleibt doppelt so lange. Knöpfe ganz unten bleiben immer frei, auch ohne eigene Leiste (`lift`). Mit „Rückgängig“ `.deletionNotice()` auf derselben Fläche |
| Jemand anderes will etwas, während man woanders ist: eine Einladung von Lichess oder „Anna möchte weiterspielen“ mit dem Stand eurer Partie | Banner am oberen Rand, `InvitationLabel`, bedient wie eine Mitteilung von iOS: Antippen führt hin, Hochwischen schließt, nach fünf Sekunden geht es von selbst, deshalb kein X. In der Partie so niedrig, dass Brett und Uhr frei bleiben |
| Etwas wegräumen, das im Bildschirm steht: eine Blase von Jess während der Partie, die Karte mit den Neuerungen | `DismissButton`: graues X auf grauem Kreis, in der Blase (`CoachBubble(dismiss:)`) immer oben rechts, nur ohne Überschrift bei sehr großer Schrift unter dem Text. Dort schließt es das ganze Gespräch, ein Knopf „Schließen“ oder „Weiter“ steht nie daneben |
| Etwas geht gleich von selbst weiter | `CountdownRing` um den Knopf, der es sofort auslöst |
| Hier steht noch nichts | `EmptyNotice`: der Coach, ein Satz von ihm und die Aktion, die das ändert |
| Text und Hauptaktion eines Fensters | `WindowMessage`, `.windowAction()` |
| Mehrere Dinge, die in einem Fenster zu prüfen oder zu tun sind | `WindowTips`, je Zeile ein Zeichen und ein Satz, mit Titel, wenn es mehr als drei sind |
| Fenster schließen, auch wenn dabei etwas abgebrochen wird | `CloseButton`, das runde X oben links |
| Seite, unter der nicht der Bildschirm davor liegt, etwa die der Partie gleich nach ihrem Ende | `CloseButton` zur Startseite an der Stelle von „Zurück“ |
| Bild oben in einem Fenster, das sonst nur Text zeigte | `CoachedBoardPicture` für Partien von Plattformen, `DevicePairPicture` für alles zwischen zwei Geräten, dazwischen in Blau, was sie verbindet (WLAN oder Internet). Solange sie sich suchen, laufen die Bögen des Zeichens durch |
| Fenster, das etwas zeigt und erklärt, statt etwas abzufragen | `.pictureWindow(isPresented:)`, darin `PicturePage`: oben ein Bild auf frischem Grün, darunter Titel und Inhalt. Einzelne Karten schließt `PictureCloseButton` |
| Führt außerhalb der Partie zum Zusatzpaket | `PackagePill` |
| Was etwas kann, mehrere untereinander | `FeatureRow`, vorn `FieldMark` (weißes Zeichen auf Nussbaum oder leuchtende LED) oder eine Figur als `PieceTile` in 44 |
| Leiste am unteren Rand | `safeAreaBar` mit `.bottomBar()` |
| Brett mit Text zum Hochziehen | `BoardDrawer`, nur mit dem Coach |
| Ein Highlight zurück und die Hauptaktion in der Besprechung | `TourControls` |
| Von einem anderen Zug zurück zu dem, was gespielt wurde | `ReturnLabel` mit dem Zeichen von „Zurücknehmen“. Wechselt der Knopf zwischen beiden Zügen, `MoveSwitch` |
| Ausprobierter Zug unter dem Brett | `TrialPanel`, nur in der vollständigen Analyse. `AnyTransition.unfold` lässt eine Kachel zu ihm aufgehen |
| Name des Nutzers eingeben | `NameField` |
| Führt zu Jess: Knopf, der ein Gespräch öffnet, oder Zeile | `JessLabel`, das Gesicht allein `JessMark` |

## Brett und Platz

- **Ohne echtes Brett** hat das Brett in der Partie volle Breite, im Querformat volle Höhe, nichts liegt darüber.
- **Mit echtem Brett** liegt das iPhone daneben: Groß steht, was zu tun ist oder wer dran ist, das Brett auf dem Bildschirm wird kleiner. In 3D ist es etwas breiter, aber nicht höher.
- **Im Gespräch mit dem Coach** zählt die Erklärung: Der Text liegt auf einer Karte, die sich über das Brett ziehen lässt.
- **In der vollständigen Analyse** steht das Brett fest und ist immer gleich groß. Alles zu einem Zug passt darunter, ohne zu rollen; was mehr Platz braucht, legt sich als Fläche genau unter das Brett.
- Das Brett wird verdeckt statt beschnitten, rückt so weit, dass der Zug zu sehen bleibt, und wird erst kleiner, wenn das nicht reicht.

## Maße

Nebenaktionen stehen auf Elfenbein (`quiet`), im Dunkeln ist es nur ein Hauch davon, damit es auf jedem Grund etwas heller ist. Inhaltsflächen haben keinen Rand, wie die Abschnitte in den Einstellungen. Das Glas der Kopfleiste kommt vom System, auch bei Profil und Einstellungen auf der Startseite. Zwischen Titel und Satz stehen 4, bis zum Brett darunter 24.


Ecken: Haupt- und Nebenaktion 20, Flächen 22, Startbalken 26, das Brett 6, sein Rahmen 18. Um ein kleines flaches Brett ist der Rahmen schmaler, mit Ecken 14 und ohne Koordinaten. Tippbare Kacheln und Eingabefelder bekommen eine feine Linie. Was es an einer Stelle gar nicht gibt, ist nicht zu sehen, und das Übrige bleibt dabei an seinem Platz. Gesperrt ist nur, was gleich wieder geht oder noch auf eine Eingabe wartet.

Ein gesperrter Knopf bleibt als er selbst erkennbar: gleiche Form, gleiche Farbe, nur leise und ohne Tiefe. Von der Hauptaktion bleiben 14 % ihres Verlaufs, vom Elfenbein der Nebenaktion die Hälfte, die Schrift ist zu 70 % mit `ink-locked` gedämpft (`Color.locked`). Wartet er nur, bis etwas fertig ist, sieht man das an ihm: Ist bekannt, wie weit es ist, füllt sich die Hauptaktion von links mit ihrer vollen Farbe und wölbt sich, sobald sie bereit ist. Sonst dreht sich vor der Beschriftung ein kleiner Ladekreis, beim Startbalken anstelle seines Zeichens.

Kacheln (`tile`) gehen unter weißen Figuren und Zeichen von `#5B4A3D` nach `#392C23` (Nussbaum), unter schwarzen von `#F3EDDE` nach `#DDD5C0` (Elfenbein), unter weißen in der Hauptaktion von `#55947A` nach `#356F53`. Die Figuren sind matt, schräg von oben gesehen und werfen einen weichen Schatten, Glanz passt nicht zu ihnen. Ein Grün leuchtet auf weißen Flächen stärker als auf dunklen, deshalb dort prüfen.

Farben, die nur an einer Stelle vorkommen: der grüne Grund hinter den Bildern der Einführung und im Film einer Partie (`scripts/intro-pictures/grund.py`), Brettfelder `#E9E4D4` und `#7A9270`, Bluetooth-Zeichen `#0082FC` (ohne Verbindung `#7A766E`) auf `#E1DED7`. Die Brettdesigns des Zusatzpakets sind Bilder aus `scripts/board-styles.py`, dort stehen ihre Farben. Im Mittel hat jedes Feld genau die angegebene, damit sich beide Figurenfarben überall gleich gut abheben. Eingeschaltetes ist gewölbt von `#358059` nach `#256C48`.

## Wörter und Zeichen

- Jess ist der Coach. Vorgestellt wird Jess auf der Seite der Einführung oder, wer sie überspringt, einmal beim ersten Gespräch („Hi, ich bin Jess, dein Coach“, `AppSettings.knowsJess`). Danach heißt es nur „Jess“, ohne „er“ oder „sie“: Satz umstellen oder den Namen wiederholen. „Live-Coach“ heißt allein die Funktion, „Coach Jess“ die Seite in den Einstellungen. Nur dort begrüßt Jess dich jedes Mal. Wo Jess noch nicht vorgestellt ist, heißt es „dein Coach“.
- Feste Wörter: importieren, ansagen, besprechen, übergeben, Schachuhr, Mitspielende, Gerät (nicht „iPhone“).
- Das Schachbrett auf dem Tisch heißt beim ersten Mal „Bluetooth-Schachbrett“ (Bluetooth sagt auch Einsteigern, dass die App damit sprechen kann). Steht es schon im Titel oder in der Überschrift darüber, genügt „Brett“, auch auf Knöpfen („Brett trennen“). Auf dem Knopf zum Verbinden sagt es das Bluetooth-Zeichen, VoiceOver nennt immer den vollen Namen, auch wenn nur das Zeichen zu sehen ist.
- In 3D steht das Brett, wo man es ansieht: auf der Startseite und während man am echten spielt. Flach liegt es, wo man auf dem Bildschirm zieht oder Züge nachliest. Als Symbol liegt das Bluetooth-Schachbrett schräg und zeigt seine Dicke, das auf dem Bildschirm sieht man von oben.
- Eine Erklärung steht als Untertitel bei dem, was sie erklärt: ein Satz, was es ist, mit dem wichtigsten Nutzen. Begriffe, die es nur hier gibt (Live-Coach), haben sie immer dabei. Nur Zustimmung und Kosten dürfen länger sein.
- Was sich in jeder Zeile einer Liste wiederholt, wie Art oder Herkunft, zeigt ein Zeichen vorn. Worte bleiben für das, was eine Zeile von der nächsten unterscheidet.
- Ein Häkchen sagt, dass etwas einmal geklappt hat. Was sich jederzeit ändern kann, zeigt ein Punkt neben dem Text.

## Coach

### Figur

Jess ist eine Schachfigur in 3D: ein cremefarbener Springer, aus einem Block geschnitten, mit wenigen geraden Kanten, Mähne und Pony in kräftigem, mattem Grün wie die Einführung. Man sieht Jess fast von der Seite, der Blick geht zur Sprechblase. Fünf Stimmungen: ruhig, denkt, freut sich, besorgt, erstaunt. Besorgt heißt, dass etwas verloren ging. Erstaunt heißt, dass mehr drin war, etwa bei einer verpassten Chance. Der Kreis dahinter tönt seinen Untergrund, statt eine eigene Farbe zu haben: auf Hell etwas dunkler, auf Dunkel und auf Grün (`isOnGreen`) etwas heller. So hebt er sich überall ab und leuchtet nirgends. Unten schneidet der Kreis die Figur ab, oben ragen nur die Ohren heraus und zeigen die Stimmung mit: gespitzt oder angelegt. Jess steht immer links neben der Sprechblase, ihre Überschrift fett als erste Zeile darin. Neben der Blase ist Jess überall gleich klein (44), groß (104) nur auf der eigenen Seite in den Einstellungen. Jess erscheint nur, wo es etwas zu sagen gibt, und nimmt nie dem Brett oder der Bedienung den Platz.

Form und Mienen stehen als Zahlen in `scripts/coach-figure.py`. Das Skript rendert sie zu kurzen Filmen in `App/Jess`, die `CoachFigure` abspielt, denn 3D in Echtzeit wäre für 44 Punkt zu teuer. Eine neue Miene ist eine neue Haltung im Skript und passt durch das gemeinsame Blinzeln von selbst zu allen anderen.

Nur oben auf der Seite „Coach Jess“ ist Jess von sich aus lebendig (`isLively`), denn dort geht es um Jess, und niemand wartet auf etwas. Alle paar Sekunden schaut Jess umher, zwinkert, hebt die Brauen oder schnauft. Antippen bringt eine Überraschung: Jess prustet, trinkt ein Glas Wasser leer, knabbert an einem Bauern oder bekommt eine Sonnenbrille. Alle vier kommen einmal, bevor sich eine wiederholt (`ShuffleBag`). Jede läuft zu Ende, Tipps dazwischen zählen nicht (`TapGate`). Was hereinfliegt, bleibt im Kreis und verdeckt keinen Text. Nichts auf der Seite weist darauf hin, es soll entdeckt werden. Die Szenen stehen als `SCENES` im Skript, Pausen und Wiederholungen in `CoachScene`.

### Gesicht auf Knöpfen

Ein Knopf, der ein Gespräch mit Jess öffnet, trägt vorn das Gesicht von Jess („Jess fragen“, „Mit Jess besprechen“), ebenso die Zeile „Coach Jess“. So erkennt man überall, was zu Jess führt. Steht Jess schon daneben, trägt kein Knopf mehr das Gesicht, also nicht bei den Fragen im Gespräch. Was Jess nur betrifft, aber kein Gespräch öffnet, etwa „Tipp“ oder der Live-Coach, behält sein eigenes Zeichen. Das Gesicht ist ruhig und regt sich nicht, der Text steht immer dabei.

### Gespräch

Wie in Chat-Apps. Der Coach spricht links, der Nutzer antwortet rechts, auch mit Knöpfen. Er schreibt nicht, sondern tippt kurze, feste Fragen an, höchstens drei auf einmal und nur solche, die zum Zug passen. Die Fragen stehen in einer einzigen Reihe, die sich seitlich rollen lässt. Sie beginnt rechts mit der wichtigsten; die nächste ist links angeschnitten zu sehen. Nur bei sehr großer Schrift stehen sie untereinander. Was keine Frage ist („Ab hier weiterspielen“), steht darunter. Eine angetippte Frage wird über der Reihe zur eigenen Nachricht, die Antwort erscheint direkt darunter, die übrigen Fragen bleiben in der Reihe. Sagt der Coach, dass etwas besser gewesen wäre, sagt er auch, was es gebracht hätte; Wörter aus der Analyse wie „genauer“ gehören nicht in seine Sätze. Wo der Nutzer zieht, in der Partie und beim Suchen des besseren Zugs, bleibt es bei einer einzigen Blase, damit das Brett Platz behält.

### Sätze

Erst warum, dann was zu tun ist. Ein Gedanke je Satz, höchstens zwei Sätze je Absatz. Züge gebeugt im Satz („mit dem Läufer den Bauern auf b7 zu schlagen“), nie als Etikett. Wer einen besseren Zug nennt, nennt den Grund. Was ein Knopf erst beantwortet, steht nicht schon im Text darüber.

## Leisten

Leisten oben und unten sind durchsichtig, der Inhalt läuft darunter unscharf aus (`scrollEdgeEffectStyle(.soft)`), auch das Brett. Keine deckende Fläche und kein Farbverlauf. Unten sind die Knöpfe deckend, damit nichts durch ihre Beschriftung scheint, oben haben sie das Glas von iOS und sind mit `ink` beschriftet, nicht grün. Titel von Listen und Übersichten rollen mit dem Inhalt weg. Hat eine Seite eine eigene Überschrift, steht ihr Name nur klein in der Kopfleiste.

## Bewegungen

Mit „Bewegung reduzieren“ wird überblendet, sofern unten nichts anderes steht.

Spürbar ist am Brett nur, was in der Partie passiert: dein Zug, der des Gegners und ihr Ende. In der Auswertung kommt die gelöste Aufgabe dazu. Beim Blättern in Zügen und am Regler für die Spielstärke bleibt das iPhone still. Welcher Klang dazu kommt, steht in der [Spezifikation](SPEC.md) unter P21.

Eine Einheit ist die Seite, die Karte oder ein Zug auf dem Brett, alles mit derselben Kurve (`Animation.page`). Nur wenn sich das ganze Brett dreht, dauert es etwas länger. Das Brett ist dabei ein Gegenstand: Felder, Figuren und Pfeile wachsen, schrumpfen und wandern zusammen, auch was erst unterwegs dazukommt. Texte, Symbole und Zahlen darin bewegen sich nicht für sich. Auch Jess steht still, außer auf der eigenen Seite; Miene und Haltung des Kopfes ändern sich nur mit der Stimmung, nach einem Seitenwechsel erst, wenn die neue Seite steht. Die Kopfleiste von iOS formt Knöpfe beim Seitenwechsel von selbst ineinander um, wie in Apples eigenen Apps. Das bleibt so, auch auf der Startseite.

| Moment | Bewegung |
| --- | --- |
| Der Coach öffnet oder schließt sich, die Partie endet | Der ganze Bildschirm rückt in einem Zug an seinen neuen Platz (`Animation.rearrange`). Was geht, ist fast fort, bevor es losgeht, was neu ist, kommt danach (`AnyTransition.rearranged`) |
| Die App startet | Ein schräges Licht zieht einmal über den leeren Grund und bringt Hintergrund, Brett und Name hervor; auf beiden sieht man es vorbeiziehen (`PassingLight`). Danach erscheint der Rest als eine Einheit, nach gut einer Sekunde kann man losspielen. „Verbinden“ fährt zweieinhalb Sekunden später auf sein Zeichen zusammen und ist dann rund (`AppArrival`). Kein Ton. Nur nach einem echten Start: Aus einer Partie, einer anderen Seite oder dem Hintergrund zurück ist alles gleich da. Hinter der Einführung steht schon das Brett, danach zieht das Licht darüber, und Name und Rest kommen dazu. Das leere Startbild von iOS hat dieselbe Farbe wie der Grund. Mit „Bewegung reduzieren“ blenden erst Brett und Name ein, dann der Rest, und der Knopf wechselt die Form sofort |
| Partie starten | Die alte Seite blendet aus, dann kommt nur das Brett und steht kurz allein da. Erst während es sich zum Ziehen aufrichtet, kommt der Rest, am Bluetooth-Schachbrett ohne Drehung. Bis alles steht, wartet der Computer, und die Uhr steht (`GameEntrance`). Mit „Bewegung reduzieren“ blendet erst das Brett ein, dann der Rest |
| Weiterspielen auf der Startseite | Dasselbe Brett: Die Seite geht, es bleibt liegen, gleitet an seinen Platz in der Partie und richtet sich dort auf |
| Umwandlung in der Partie | Der Bauer zieht und steht kurz auf seinem letzten Feld. Dann geht er über den Rand vom Brett, und die neue Figur kommt von dort an seine Stelle und setzt hörbar auf (`PieceExchange`). Mit „Bewegung reduzieren“ wechselt das Bild sofort |
| Revanche, Brett drehen | Es bleibt dasselbe Brett: Es dreht sich, und für die Revanche gehen die Figuren auf ihre Plätze zurück. Liegt es nach einem Sieg noch auf dem Tisch, richtet es sich danach auf. Mit getauschten Farben bleibt es dabei leer, und die Figuren kommen erst auf dem flachen Brett |
| Zu zweit nebeneinander | Nach jedem Zug steht das Brett kurz still, dann dreht es sich zum anderen. Die Namen wechseln dabei ihren Platz und stehen immer bei ihren Figuren. Antwortet er sofort, dreht es sich nicht. Gegenüber dreht sich nichts. Mit „Bewegung reduzieren“ bleibt das Holz liegen, nur die Figuren gehen und kommen andersherum wieder |
| Züge, Ende | Zwei Bildschirme, sie blenden ineinander über |
| Zug zum nächsten | Die Seite blendet als Ganzes über. Bis sie steht, zählt beim Coach kein weiterer Schritt. Auf dem Brett steht erst die Lage davor, dann wird der Zug gespielt, dann erscheinen Pfeile |
| Aufgabe gelöst oder Lösung gezeigt | Die Auflösung blendet als Ganzes über die Aufgabe, Überschrift und Brett bleiben stehen. Selbst gelöst, klingen dazu zwei Töne auf Holz |
| Einführung öffnen, schließen | Das Fenster blendet als Ganzes ein und aus und wächst dabei kaum merklich, die App dahinter wird dunkler und wieder hell |
| „Jetzt spielen“ am Ende der Einführung | Erst geht das Fenster, dann kommt die Partie wie jede andere |
| Titelkarte der Einführung | Das Licht hinter Brett und Telefon geht einmal auf und steht dann. Mit „Bewegung reduzieren“ ist es gleich da |
| Bild in der Einführung | Zeigt einmal, was der Text sagt, und bleibt dann stehen: Das Brett leuchtet auf, Jess hat eine Idee |
| Letzte Seite der Einführung | „Fertig“ kommt unter „Jetzt spielen“ dazu, die Leiste wächst dafür nach oben über die Seite. Eine halbe Sekunde nimmt es noch keinen Tipp an, denn dort war eben „Weiter“ |
| Frage angetippt | Der Knopf wird sofort zur Nachricht und rückt nach rechts an seinen Platz. Die übrigen Fragen weichen und kommen mit der Antwort darunter wieder, die Karte fährt hoch, bis die ganze Antwort zu lesen ist und die nächsten Fragen zu sehen sind |
| Jess wechselt die Stimmung | Jess kommt mit der Miene der Seite davor und wechselt mit einem Blinzeln in die neue, der Kopf federt dabei leicht in seine Haltung. Bleibt die Stimmung gleich, regt sich nichts. Mit „Bewegung reduzieren“ steht sofort die neue Miene da |
| Das Brett wechselt zwischen 3D und flach | In der Partie: beim Öffnen ohne echtes Brett, beim Sieg, beim Verbinden und Trennen und über „Mehr“. Erst gehen die Figuren, dann dreht sich das leere Brett, dann stehen die anderen da. Zwei Bilder sind nie durchscheinend übereinander zu sehen, und ringsum bleibt alles an seinem Platz. Mit „Bewegung reduzieren“ wechselt das Bild sofort, und eine Partie ohne Brett beginnt gleich flach |
| Brett drehen in 3D | Das Brett bleibt stehen, Figuren und Koordinaten gehen und kommen andersherum wieder |
| Das Brett wird gesucht | Dünne, fast durchsichtige Kreise liegen auf dem Tisch, kommen langsam unter dem Brett hervor und verblassen. Mit „Bewegung reduzieren“ stehen sie |
| Jess überlegt | Der Blick wandert ab und zu, solange gerechnet oder auf eine Antwort gewartet wird |
| Seite „Coach Jess“ | Jess regt sich alle paar Sekunden kurz und überrascht beim Antippen, dazu eine leichte Vibration. Mit „Bewegung reduzieren“ regt sich nichts von selbst, und Antippen zeigt für zwei Sekunden ein einzelnes Bild der Überraschung |
| Der Coach schreibt | Drei Punkte heben sich nacheinander, wie in Chat-Apps. Steht noch nichts in der Blase, ist sie klein und wächst, sobald der Text da ist. Mit „Bewegung reduzieren“ werden die Punkte nur heller und dunkler |
| Ein Zug beendet die Partie | Er wirkt erst eine halbe Sekunde, am Bluetooth-Schachbrett etwas länger, weil der Blick erst zum iPhone geht. Solange steht „Schachmatt“ da, noch nicht, wer gewinnt (`GameEnding`). Bei Aufgabe, Zeit und Einigung kommt das Ergebnis gleich |
| Du gewinnst, zu zweit an einem Gerät jeder von euch | Ringsum wird es leer, und das Brett legt sich auf den Tisch. Beim Matt kippt dort der König, die übrigen Figuren stehen so lange blass da. Dann kommen in einem Moment das Ergebnis mit Jess, die Fanfare, die Vibration und Konfetti aus den unteren Ecken des Bretts, ein zweiter, größerer Wurf auf ihrem höchsten Ton. Ein Tipp irgendwohin führt gleich zum Ergebnis. Niederlage und Remis bleiben ruhig. Mit „Bewegung reduzieren“ bleibt nur die Pause vor dem Ergebnis |
| Ende des Films | Der König kippt, die Kamera hebt sich leicht, und die Fläche für das Ergebnis gleitet unter dem Brett hervor, danach kommen die Zeilen darauf. Dann steht alles still |
| Eine Überschrift sagt etwas Neues | Erst geht der alte Text, dann kommt der neue (`.swaps(with:)`), auch wenn sich ringsum gerade alles verschiebt |
| Anderer Zug in der Analyse | Die angetippte Kachel geht zur Karte auf, wie eine App vom Home-Bildschirm, und kehrt beim Schließen an ihren Platz zurück. Erst geht ihr Inhalt, dann kommt der der Karte. Ein auf dem Brett gezogener Zug hat keine Kachel, dann kommt die Karte von unten, ebenso bei sehr großer Schrift. Mit „Bewegung reduzieren“ blendet sie nur |
| Hinweis am unteren Rand | Kommt von unten und geht dorthin zurück, der Inhalt darunter bewegt sich nicht. Folgt gleich der nächste, wechselt nur der Text |
| Einladung am oberen Rand | Kommt von oben, folgt dem Finger und geht dorthin zurück, der Inhalt darunter bewegt sich nicht. Solange der Finger darauf liegt, bleibt sie. Beim Antippen ist sie weg, bevor die Seite wechselt. Folgt gleich die nächste, geht erst die alte |
| Neue Nachricht | blendet ein, die Karte oder Blase macht ihr Platz. Rutschte sonst in der Partie das Brett aus dem Bild, gehen im selben Zug die älteren |

## Bildschirme

### Einführung

Großes schwebendes Fenster mit Rand ringsum, dahinter bleibt die App abgedunkelt zu sehen. Es ist kein Sheet und lässt sich nicht wegziehen, „Intro überspringen“ schließt es. Zuerst die Titelkarte: Jess neben dem Namen und ein Satz, was man von der App hat. Dann fünf Seiten mit je einem Thema, oben ein Bild, darunter Titel und drei Fähigkeiten mit je einem Satz (`FeatureRow`). Brett und App sind gleich viel wert: Niemand soll glauben, ohne Brett, ohne Internet oder ohne Anmeldung ginge es nicht. Was freiwillig ist, heißt „Optional“.

Die Bilder sagen die Hauptsache ohne Text: das echte Brett, Telefone mit echten Bildschirmen der App, Figuren auf Stufen aus Milchglas, alles gerendert (`scripts/intro-pictures/`). Der Grund ist ein Verlauf, im Dunklen das Grün der Hauptaktion, zum Licht hin frischer, mit einem einzigen großen, weichen Lichtkegel von links oben; mehrere Strahlen wirken wie unter Wasser. Holz steht nur, wo es etwas Echtes zeigt, am Rahmen des Bretts.

Eine einzige Seite stellt den Coach vor: „Jess, dein Smart Coach“. „Smart“ steht nur hier. Bei Lichess meldet man sich gleich auf der Seite an, die es erklärt. Zuletzt „Für dein erstes Spiel“, der Titel neben dem Knopf statt darunter, damit mehr zu sehen ist: Spielstärke als Regler mit vier Stufen, Live-Coach, Engine, alles freiwillig und schon so vorgewählt, dass es für Gelegenheitsspieler passt (Maia 3, „Ab und zu“, Live-Coach an). „Ich lerne noch“ schaltet auch die Zielfelder am Brett ein. „Jetzt spielen“ beginnt sofort eine Partie gegen den Computer mit diesen Einstellungen. „Fertig“ schließt nur und steht oben und unten, damit niemand den Ausgang sucht. Bei sehr großer Schrift steht das untere am Ende der Seite, und auf den anderen Seiten rollt das Bild mit, damit der Text Platz hat. Das Brett verbindet man nicht hier, sondern auf der Startseite oder in der Partie. Kommt eine wichtige Fähigkeit dazu, ersetzt sie eine Zeile oder Seite, statt den Weg zu verlängern.

### Karten beim ersten Mal

Dasselbe schwebende Fenster wie die Einführung, nur so hoch wie sein Inhalt: oben ein Bild auf demselben Grün, darunter Titel und zwei bis drei Zeilen mit Zeichen, je ein Handgriff und was er bewirkt. Geschlossen wird mit dem X oben rechts oder „Verstanden“, beides tut dasselbe. Wann welche kommt, steht in der Spezifikation (P22). Was beim ersten Löschen gilt, steht weiter in der Meldung mit „Rückgängig“, denn dort braucht man es.

### Zusatzpaket

Es sperrt nie, was man zum Spielen oder Verstehen braucht, und drängt sich nicht auf (Spezifikation C20). Im Gespräch steht auf der lila Pill die echte nächste Frage, nicht „Mehr freischalten“: So weiß man, was man bekäme, und kann sie übergehen wie jede andere. Das X zum Schließen bleibt an seinem Platz.

Antippen öffnet eine Karte wie beim ersten Mal. Ihr Bild zeigt den Zustand danach, also alle Fragen offen und kein Schloss. Nur der Knopf darunter trägt noch das Lila der Pill, die hierher führt. Lädt der Preis noch oder läuft der Kauf, wartet er mit Ladekreis; antwortet der App Store nicht, heißt er „Noch einmal“. Nach dem Freischalten steht an seiner Stelle kurz der Dank, dann schließt sich die Karte, und es geht dort weiter, wo das Schloss stand: Jess beantwortet die Frage, oder das angesehene Brett gilt. Wer abbricht, sieht keine Meldung.

### Gegner und Ergebnis in Worten

Der Computer ist immer als Computer zu erkennen, am Wort oder in der Partienliste am Symbol, denn „Gelegenheitsspieler“ allein klingt nach einem Menschen. Seine Stärke steht nur, wo sie etwas nützt: wo man sie wählt und bei gespielten Partien, die Elo-Zahl leise dabei. Die Engine steht nur in den Details. Wie die Partie endete, steht in Worten da („Du hast nach einem Zug aufgegeben“), nie als Stichwort „Aufgabe“. In den Partiedetails, wo der Coach gleich weitererzählt, genügt „Matt nach 17 Zügen“.

### Start

Oben links das Profil als Personen-Symbol, gegenüber die Einstellungen, beide im selben Stil. Dazwischen in der Kopfleiste steht der Name der App in seiner eigenen Schrift, so bleibt das Brett darunter frei. Dann das Brettbild passend zur Hauptaktion (bei „Weiterspielen“ die letzte Stellung dieser Partie, sonst die Grundstellung; mit verbundenem Brett die Figuren, die gerade darauf stehen), immer in 3D. Dahinter liegt ein grüner Schimmer, der vor der Hauptaktion ausläuft (`HomeBackdrop`), ohne Muster. Der Brettstatus liegt links in der freien Ecke vor dem Brett: Er gehört zum Brett und hält Abstand zu den Wegen in die Partie. Ohne Brett ist es nur das graue Bluetooth-Zeichen mit Plus in einem Kreis, damit es wenig Raum nimmt, wenn man ohne Brett spielt. Nach jedem Start der App steht kurz „Verbinden“ daneben, so versteht man es immer wieder neu. Verbunden stehen dort Name und Akku, antippen zeigt „Brett trennen“. Bei großer Schrift steht er unter dem Brett, und das Wort bleibt, denn in einer eigenen Zeile würde ohne es nichts frei. Dann die Hauptaktion „Neue Partie“ gegen den Computer, darunter als einzige Nebenaktion „Zu zweit“. Online ist eine Art davon und hat hier keinen eigenen Knopf; damit man es trotzdem findet, steht unter dem Wort „Vor Ort oder online“. Ist eine Partie unterbrochen, heißt die Hauptaktion „Weiterspielen“, und darunter stehen „Computer“ und „Zu zweit“ nebeneinander, bei großer Schrift untereinander. Dann letzte Partien.

Ist eine Einladung von Lichess noch offen und ihr Banner schon fort, steht unter den Wegen zur Partie leise „Einladung von anna_b ansehen“.

Nach einem Update steht zwischen den Wegen zur Partie und den letzten Partien eine Zeile, etwa „Neu: deine Partie als Film“ und darunter „und zwei weitere Neuerungen“ (Spezifikation P24). Sie ist eine flache Fläche wie die Partien, damit sie der Hauptaktion nichts nimmt, steht schon da, wenn die Startseite erscheint, und geht erst, wenn man sie antippt, ausblendet oder an drei Tagen gesehen hat.

### Neue Partie

Auf großen iPhones rücken die Teile auseinander und das Bild wird größer, statt dass unten alles leer bleibt (`NewGameScreen`). Je Art ein Bildschirm mit einer großen Frage, darunter eine Liste mit allem, was meist so bleiben kann. Der Wert steht in der Zeile, Auswahl und Erklärung erst im Menü. Die erste Zeile ist immer das Brett: „Verbunden“ mit „Brett trennen“ im Menü, sonst „Verbinden“.

- **Gegen Computer:** groß die Stärke in Worten mit einem Satz zur Wirkung, der Elo-Zahl (antippen und genau eingeben) und dem Regler. Passt eine Engine den Wunsch an, steht das an der Stelle des Satzes. Liste: Farbe („Im Wechsel“ vorgewählt), Bedenkzeit, Engine (nur für diese Partie), Live-Coach. Alles passt ohne Rollen auf das kleinste iPhone.
- **Zu zweit:** zuerst eine Seite nur mit der Wahl „Wo spielt ihr?“: „An diesem Gerät“, „Jeder am eigenen Gerät“ oder „Online“, je mit einem Satz und dem Zeichen aus der Einführung. Ein Tipp führt gleich weiter, vorgewählt ist nichts.
- **An diesem Gerät:** „Wer spielt?“ mit zwei freiwilligen Namen, Weiß oben, dazwischen der Knopf zum Tauschen. Liste: „Ihr sitzt“ (nebeneinander oder gegenüber, nur ohne verbundenes Brett), Bedenkzeit, Live-Coach (aus, für beide oder nur für einen), „Hilfe pro Person“ (unbegrenzt oder eine Höchstzahl).
- **Jeder am eigenen Gerät:** „Wie heißt du?“, Liste: eigene Farbe, „Hilfe von Jess“ (aus, für beide oder nur für einen) und, solange sie nicht aus ist, „Hilfe pro Person“, darunter der Satz, dass das gilt, wenn man einlädt. Hauptaktion „Einladen“, darunter „Code scannen“.
- **Einladen und Beitreten:** Fenster mit einem Bild oben, dem Code oder der Kamera, und darunter einem Satz, was am anderen Gerät zu tun ist, und dass es über WLAN läuft. Haben sich beide gefunden, schließt es sich von selbst, und die Partie steht da. Dauert es länger als sonst, kommt am unteren Rand „Hilfe beim Verbinden“ dazu: nach 8 Sekunden, wenn der Code gescannt ist, sonst nach 20. Die Seite dahinter nennt nur, was wirklich helfen kann, das Wahrscheinlichste zuerst, und die Suche läuft dabei weiter. Wer eine laufende Partie auf zwei Geräte verteilt, bekommt dasselbe Fenster unter „Jeder am eigenen Gerät“, mit dem Satz „Hol Anna wieder dazu“ und der Suche danach; begann sie an einem Gerät, steht darüber „Wer bleibt an diesem Gerät?“.
- **Online:** „Gegen wen?“ mit Zufall (vorgewählt), „Per Link“, den letzten Gegnern und „Name“ nebeneinander. Liste: Farbe (außer beim Zufallsgegner), Bedenkzeit, Gewertet. Herausforderungen an dich stehen darüber. Während des Wartens steht an der Stelle der Hauptaktion, worauf, daneben „Abbrechen“, bei einem Link darunter „Link verschicken“ als Hauptaktion.
- **Stellung vom Bluetooth-Schachbrett:** Steht auf dem verbundenen Brett eine eigene Stellung, heißt die Hauptaktion bei „Gegen Computer“ und „An diesem Gerät“ „Mit Grundstellung starten“, darunter steht „Mit Brettstellung weiter“. Gegen den Computer weicht dafür die Figur über der Stärke, damit weiter alles ohne Rollen zu sehen ist. Das öffnet ein Fenster für das, was noch fehlt: das Brett, wie es gerade dasteht, mit deiner Farbe unten wie in der Partie danach, „Wer ist am Zug?“ mit der Wahl zwischen Weiß und Schwarz oder dem Satz, warum es feststeht, gegen den Computer dazu die schon gewählte Farbe. Hauptaktion „Ab hier starten“. Passt die Stellung nicht, steht statt der Frage, was am Brett zu ändern ist. „Stellung umdrehen“ steht nur unter dem Brett, wenn zu wenige Bauern zeigen, von welcher Seite Weiß spielt. Alle anderen sehen davon nichts, auch keinen Knopf.

### Partie

Jede Aktion hat ihren Ort nach dem, wofür man sie braucht. **Unten**, was beim nächsten Zug hilft: „Zurücknehmen“ und „Tipp“. Hilft dort nichts, wie online, fehlt die Leiste. **„Mehr“**, was man für diese Partie einmal einstellt, in drei Gruppen: Live-Coach und Ansagen, dann Schachuhr und Ansicht des Bretts, dann, wo und mit wem es weitergeht. **Oben links „Beenden“** mit einem Pfeil nach unten: alle Wege aus der Partie. Der Pfeil sagt, dass die Wahl erst folgt, und unter jedem Weg steht, was aus der Partie wird. Zuerst „Später weiterspielen“, wobei nichts verloren geht, abgesetzt darunter Remis und „Aufgeben“, beide mit Rückfrage, wenn die Partie damit gleich zu Ende wäre. Was gerade nicht geht, bleibt stehen und sagt, warum. Einen Pfeil zurück gibt es nur vor dem ersten Zug und nach dem Ende, denn dort gibt es nichts zu sichern; so führt auch kein Wisch vom Rand versehentlich hinaus. Dass die Partie noch da ist, zeigt danach die Startseite mit der letzten Stellung und „Weiterspielen“.

Gegnerzeile, Brett, Spielerzeile (mit Bedenkzeit steht rechts die Restzeit), darunter der letzte Zug in Worten, Werkzeugleiste. Die Zugfolge in Kürzeln gibt es erst in der Analyse. Der Coach spricht unter dem Brett in einer einzigen Sprechblase: Neue Nachrichten kommen darunter dazu, ältere werden leiser. Passt das nicht mehr mit dem Brett zusammen ins Bild, gehen die älteren, und nur die neueste bleibt stehen (`TalkPage`). Zurück kommen sie nicht, auch wenn wieder Platz ist. Darunter steht rechts erst, was du fragen kannst, dann, was du tun kannst („Zug zurücknehmen“). Geschlossen wird mit dem X oben rechts, es bleibt dort, wie lang das Gespräch auch wird. Nur wenn auch die neueste allein nicht passt, etwa bei sehr großer Schrift, rollt das Bild an ihren Anfang. Nach dem nächsten Zug sagt Jess dazu manchmal noch ein, zwei Sätze in derselben Blase, ohne dass jemand wartet; sie gehen mit deinem nächsten Zug oder mit dem Kreuz, dann wird das Brett gleich wieder groß. Das Lachen gibt es nur, wenn du den besten Zug ohne Hilfe gefunden hast. Das Brett kennt dabei nur zwei Größen: groß beim Spielen und klein, sobald der Coach etwas erklärt. Nur auf großen iPhones, wo beides Platz hat, bleibt es groß. Die Länge des Textes ändert daran nichts, er lässt sich rollen. Solange der Coach etwas erklärt, weichen ihm der letzte Zug und die Spielerzeilen, einer Meldung zum Gegner am anderen Gerät nur der letzte Zug. Mit Bedenkzeit und gegen ein anderes Gerät bleiben die Spielerzeilen stehen. Der Live-Coach beginnt als einzelne Zeile, die man übergehen kann. Mit einer Höchstzahl sagen „Tipp“ („2 Tipps“) und die Meldung („letzte Meldung“), was übrig ist. Zu zweit heißen die Seiten nach den eingetragenen Namen, sonst „Weiß“ und „Schwarz“ statt „Du“ und „Gegner“, weil beide auf denselben Bildschirm schauen. Die Übergabe zwischen Mensch und Computer steht unter „Mehr“, ebenso „Zum Bluetooth-Schachbrett wechseln“ und „Zum Bildschirm wechseln“. Live-Coach, Ansagen und Übergabe bestätigt ein Hinweis über der Leiste. Wer den Live-Coach ausschaltet, schließt damit auch dessen Meldung. Reißt die Verbindung ab, steht das direkt unter dem Brett. Meldet sich der Live-Coach, steht oben „Gegner wartet kurz“, und ein Ring um das Kreuz läuft ab, bis er zieht. Danach steht in derselben Blase „Verpassten Hinweis ansehen“, und der Ring zeigt, wie lange noch. Geöffnet geht das Brett einen Zug zurück, darüber steht „Vor dem Gegnerzug“, und das X führt zur Partie zurück. „Zurücknehmen“ steht immer nur einmal da: in der Leiste oder, solange der Coach es anbietet, bei ihm. Sein Platz in der Leiste bleibt dann frei. Am anderen Gerät muss der Gegner zustimmen, dort steht es mit diesem Satz unter „Mehr“. Online erscheint an der Stelle des Coachs, was der Gegner vorschlägt oder ob die Verbindung fehlt. Reicht der Platz dafür nicht, wird auch hier das Brett kleiner. An zwei iPhones ist es derselbe Bildschirm. Darf dort jemand Coach und Tipps verwenden, steht bis zum eigenen ersten Zug unter dem Brett, wer, und wer darf, hat zusätzlich „Tipp“ in der Leiste und den Live-Coach unter „Mehr“. Unter dem Namen des Gegners steht immer, wie es um die Verbindung steht. Fehlt er länger als zwei Sekunden, erscheint eine Karte: der Grund (Partie nicht offen, Verbindung verloren oder noch gesucht), was die App tut, was mit deinem Zug ist, und „Zusammen an diesem Gerät“. Ist er zurück, sagt es ein Hinweis („Anna ist wieder da“).

**Umzug zwischen einem und zwei Geräten:** „Zusammen an diesem Gerät“ und „Jeder am eigenen Gerät“ heißen fast wie vor der Partie, nur das „Zusammen“ kommt dazu, weil jeder schon an seinem Gerät sitzt. Sie stehen unter „Mehr“ in der dritten Gruppe, immer nur der Weg, den es gerade gibt, ohne Rückfrage. Danach steht an beiden Geräten eine Karte mit dem Rückweg: wo gezogen wird, bis zum ersten Zug („Ihr spielt jetzt beide hier“), wo man zusieht, die ganze Zeit („Ihr spielt auf Bens Gerät weiter“). Unter dem Namen des anderen steht so lange „Zieht hier mit“. Wer zusieht und trotzdem eine Figur antippt, liest, wo gezogen wird. Haben beide getrennt weitergespielt, wird immer gefragt: Dann liegen in einem Fenster ohne Schließen beide Stände untereinander, jeder als ganze Fläche zum Antippen mit Brett, Zug und Gerät. Gewählt wird einmal, an einem der Geräte.

### Partie zu zweit an einem Bildschirm

Wie ihr sitzt, steht vor der Partie als eine Zeile und in der Partie unter „Mehr“ bei der Ansicht des Bretts. **Nebeneinander** sieht die Partie aus wie sonst, das Brett dreht sich mit; wem das zu unruhig ist, der stellt es im selben Menü ab. **Gegenüber** ist der Bildschirm gespiegelt wie ein Tisch: Über dem Brett liegen Name und Werkzeuge der anderen Seite, zu ihr gedreht, unten die eigenen. Wer am Zug ist, steht dort grün beim Namen (`TurnMark`) statt in der Kopfleiste, die nur einer lesen könnte. Jess bleibt unter dem Brett, damit es nicht verrutscht, und der Text dreht sich zu dem, für den er ist. Quer gibt es die Werkzeuge nur einmal, sie liegen dort für beide gleich nah. Das Ergebnis und alles unter „Mehr“ und „Beenden“ liest man von der Seite des Geräts.

### Partie am echten Brett

Oben groß (`BoardHeadline`) der Zug zum Nachziehen oder die Korrektur, sonst der Status mit dem letzten Zug darunter. Beim Aufstellen steht dort gleich, was fehlt („Auf e4 gehört der weiße Bauer“), denn „Brett aufstellen“ sagt schon die Kopfleiste. Was für die ganze Zeit gilt, steht leise unter dem Brett, damit oben nur der nächste Handgriff steht. Hat jemand einen Zug versucht, der nicht geht, nennt die Überschrift den Grund („Auf f2 wäre dein König im Schach“) und der Satz darunter die Figur, die schuld ist, und was zurück muss. Die Überschrift hält Platz für zwei Zeilen, damit das Brett nicht springt. Der Titel in der Kopfleiste sagt nie dasselbe wie sie. Spielerzeilen nur mit Bedenkzeit und online, denn die geschlagenen Figuren liegen neben dem Brett. Das Brett steht in 3D da wie das echte; wer die Felder lieber von oben sieht, stellt es unter „Mehr“ um. Pfeile von Jess liegen auf den Feldern und schimmern durch Figuren, die davor stehen.

### Partie, Anfang und Ende

Vor deinem ersten Zug erinnert der Coach unter dem Brett an deinen Vorsatz, danach schweigt er dazu. Wer ihn schon kennt, räumt ihn mit dem X weg. Das Ende sieht mit und ohne echtes Brett gleich aus und beantwortet drei Fragen der Reihe nach. Wie ging es aus: groß das Ergebnis, direkt darunter der Satz, warum, dann die Schlussstellung in der Breite von Überschrift und Knöpfen. Wie geht es weiter: „Partie auswerten“ als Hauptaktion und gleich darunter die Revanche, beides ohne Rollen zu sehen; das Brett wird dafür notfalls kleiner. Was nehme ich mit: der Coach, nur wenn er etwas zu sagen hat, mit der Frage nach einem stärkeren oder schwächeren Gegner und deinem Vorsatz, die Bilanz in Worten statt als Zahlenreihe. Spielerzeilen und Züge fehlen, die gehören in die Auswertung. Räumt man am Brett schon ab, bleibt das Ergebnis stehen.

### Partie teilen

Das übliche Teilen-Zeichen steht in der Kopfleiste links neben „Mehr“, sobald die Partie zu Ende ist. Das Fenster dahinter passt ohne Rollen auf das iPhone 13 mini: der Film, darunter, was man weglassen kann, unten nebeneinander „Video teilen“ als Hauptaktion und „Bild teilen“. Film und Schalter gehören zusammen und stehen als Gruppe in der Mitte. Solange das Video entsteht, steht das Schlussbild da und lässt sich schon teilen, danach kommt nur der Knopf zum Abspielen dazu. Der Film läuft auf Antippen, einmal bis zum Schlussbild, noch einmal Antippen hält ihn an. Wer umschaltet, sieht wieder sofort das Schlussbild, denn nur dort ändert sich etwas, und das Video entsteht passend neu; Schalter ohne Wirkung fehlen. PGN brauchen wenige, es steht im Fenster unter „Mehr“ mit einem Satz, wofür es gut ist. Das Brett in 3D nimmt zwei Drittel ein und steht auf demselben Grün wie die Bilder der Einführung, mit Koordinaten auf dem Rahmen wie überall in 3D. Das Licht kommt wie dort von links oben, einen zweiten Schein gibt es nicht, alle Schatten fallen nach rechts unten. Der Grund steht still, die Kamera dreht insgesamt höchstens 20 Grad und steht in der Zeitlupe still. Alle Schrift ist weiß. Oben „Meine Partie in“ und daneben Icon (`FilmIcon`, bei einem neuen App-Icon mitändern) und Name der App, unten das Hauptsächliche: erst, was kommt („17 Züge bis zum Matt“), dann die Zugnummer, am Ende Ergebnis, Satz und Eckdaten mittig auf einer leicht abgedunkelten, durchsichtigen Fläche mit runden Ecken. Sie liegt auf dem Tisch, die vordere Ecke des Bretts ragt höchstens ein kleines Stück darüber und hält Abstand zum Text. Das Brett steht über der Mitte, damit oben und unten gleich viel Luft ist. Text bleibt flach und in der Schrift der App. Das Schlussbild ist zugleich das Bild zum Teilen und muss ohne Film verständlich sein.

### Partie im Querformat

Das Brett in voller Höhe, daneben dieselben Teile wie hochkant in derselben Reihenfolge (`BesideBoard`). Links steht, worauf es ankommt, denn dort beginnt das Auge: am Bildschirm das Brett, am echten Brett der Text. Die Teile: „Beenden“, Status und „Mehr“ in einer Zeile, Gegner, was Jess sagt oder der letzte Zug, du, die Werkzeuge ganz unten. Die Kopfleiste von iOS fehlt, sie nähme dem Brett zu viel Höhe. Das Brett ist hier immer gleich groß: Jess erklärt daneben, und die Spalte rollt für sich. Wird es eng, gehen wie hochkant die älteren Nachrichten, damit das Kreuz in Reichweite bleibt. Solange Jess erklärt, machen Werkzeuge und Spielerzeilen Platz, und am echten Brett rückt der Status aus der Überschrift in die Zeile oben. Am echten Brett steht dort die Überschrift mit dem Zug zum Nachziehen, ein Viertel größer als hochkant, nach dem Ende das Ergebnis mit denselben Wegen und oben rechts Schließen. Bei sehr großer Schrift wird das Brett etwas kleiner, und nur die Zeile oben und die Werkzeuge stehen fest.

### Schachuhr

Im Querformat am Bluetooth-Schachbrett, wenn mit Bedenkzeit oder zu zweit gespielt wird. Zwei gleich große Flächen, die laufende grün gefüllt, in den letzten 30 Sekunden rot. Ziffern so groß wie möglich, auf beiden Seiten gleich. Darunter eine Zeile mit dem, was gerade zu tun ist, und die Werkzeuge Zum Brett, Anhalten, Tauschen. Kein Brett. Liest man, was Jess meint, macht die Uhr dem Brett und dem Text Platz und kommt danach wieder.

### Live-Aktivität auf dem Sperrbildschirm

Oben Figur, Überschrift und Satz wie bei `BoardHeadline`, darunter die Schachuhr mit denselben Farben wie im Querformat, du links. Kein Brett, das steht vor dir, und keine Knöpfe: Antippen öffnet die Partie. In der Dynamic Island stehen klein die Figur und die laufende Uhr.

### An Computer übergeben

Fenster aus denselben Bausteinen wie „Neue Partie“: für wen, Stärke, Engine in der Liste, Hauptaktion.

### Seite einer Partie, Einstieg in die Auswertung

Links klein die Schlussstellung, daneben groß das Ergebnis, darunter der Gegner und leise, wie es endete („Verloren“, „gegen den Computer“, „Matt nach 17 Zügen“), schon während der Coach noch rechnet. Das ist die Ausnahme: Partien werden gleich nach ihrem Ende ausgewertet, damit ihre Seite fertig aufgeht. Das Brett dient hier nur zum Wiedererkennen, es rollt mit der Seite weg und lässt Fazit und Hauptaktion Platz auf dem ersten Bildschirm; bei sehr großer Schrift steht es in voller Breite über dem Ergebnis. Klein in der Kopfleiste steht, was dort noch fehlt und die Partie von anderen unterscheidet: der Tag („Partie von gestern“, „Partie vom 28. Dez.“, bei sehr großer Schrift nur „28. Dez.“). Zu zweit gilt das Ergebnis für beide („Anna gewinnt“, „gegen Ben“). Bei Partien vom Brett lässt sich das Ergebnis gleich dort eintragen. Dann Jess mit dem Fazit, direkt darunter die Hauptaktion „Mit Jess besprechen“ und unter dem Knopf leise, was besprochen wird. Ist Jess kein Zug aufgefallen, etwa nach sehr wenigen Zügen, steht dort stattdessen „Vollständige Analyse“ als Hauptaktion. „Züge im Vergleich“ stellt „Du“ und „Gegner“ gegenüber, mit deinem Schnitt der Partien davor leise unter deinen Werten („sonst 68 %“), und endet mit „Vollständige Analyse“. Zuletzt „Partiedetails“ mit Eröffnung, Engine und Spielstärke. Jeder Weg steht bei dem, was er vertieft, eine feste Leiste gibt es nicht. Zu zweit gilt das Fazit beiden und nennt statt „du“ Namen oder Farben. Im Gespräch sagt Jess „du“, deshalb öffnet „Mit Jess besprechen“ dort ein Menü, mit wem. Oben rechts das Teilen-Zeichen und „Mehr“ mit „In Lichess öffnen“ oder „In Chess.com öffnen“ und „Partie löschen“.

### Eröffnung erklärt

Antippen der Zeile „Eröffnung“ in den Details öffnet ein Fenster mit Name, Brett und zwei bis drei Sätzen: was die Eröffnung will und worauf beide Seiten spielen. Das Brett spielt die Züge einmal vor, deine Farbe unten, und bleibt dann stehen; die Züge in Kurzschreibweise stehen leise darunter. Gibt es zu einer seltenen Eröffnung keinen Text, ist die Zeile nicht tippbar.

### Seite einer unterbrochenen Partie

Dieselbe Seite, solange die Partie nicht zu Ende ist, ohne Coach und Auswertung. Zuerst, welche es ist („Unterbrochene Partie“, „gegen den Computer“), darunter leise, wo sie steht („Zug 7, du bist dran“), dann groß die letzte Stellung, weil es von dort weitergeht, und Details, mit Bedenkzeit auch die Restzeiten. Einzige Aktion ist „Weiterspielen“, derselbe Startbalken wie auf der Startseite. Online steht dabei, dass es bei Lichess weitergegangen sein kann. Wer von hier zu Ende spielt, findet beim Zurückgehen die Auswertung.

### Auswertung, mit dem Coach

Beginnt sofort beim ersten Highlight. Brett, Zug in Worten, Sprechblase, darunter die Fragen des Nutzers, „Was wäre besser gewesen?“ zuerst. Bei Fehlern zieht er erst selbst: Das Brett zeigt die Lage davor, der Fehler ist als roter Pfeil eingezeichnet, die Karte liegt unten. Zur Wahl stehen „Gib mir einen Tipp“, „Zeig die Lösung“ und mit verbundenem Brett „Ich probiere es am Brett“. Dort steht dann „Doch lieber am Bildschirm“, und das gezeigte Brett wird kleiner, denn das echte steht auf dem Tisch. Der rote Pfeil kommt erst, wenn alle Figuren stehen. Der Coach sagt erst in einem kurzen Satz, warum der Zug nicht ideal war, ohne die Lösung zu verraten, dann die Aufgabe. Jede weitere Nachricht ersetzt die vorige: Überschrift, Nachricht und Antworten müssen unter dem Brett zu sehen sein, ohne zu rollen, bei sehr großer Schrift wenigstens die erste Antwort, am Brett ist das dann der Rückweg. Danach richtet sich die Größe des Bretts (`BoardDrawer`). Nach einem Fehlversuch genügt ein Tipp aufs Brett für den nächsten. Erklärt wird danach. Das Ende gehört dem Vorsatz: der Coach mit großer Figur und ohne Fragen, darunter klein die Stellung, an der die Partie hing, mit einem Satz dazu, und „Neue Partie“ als Nebenaktion. Keine Zugtabelle.

### Auswertung, vollständig

Zum Nachschlagen und Ausprobieren. Nichts verrutscht: Das Brett ändert seine Größe nie, jede Zeile darunter hat ihren festen Platz, und nur bei sehr großer Schrift rollt die Seite.

- **Unter dem Brett:** deine Gewinnchance und die Stelle („Zug 6 von 17“, „Highlight 2 von 4“), dann der Verlauf zwischen zwei runden Pfeilen. Die Pfeile führen durch deine Züge, von der Grundstellung bis zur Schlussstellung. Der Zug des Gegners dazwischen läuft auf dem Brett kurz mit, ansteuern lässt er sich über Verlauf und Liste. Gedrückt gehalten laufen sie weiter, im Verlauf wählt Streichen einen Zug und Antippen den nächsten Punkt.
- **Der Zug** in Worten mit seiner Einstufung als Wort, darunter höchstens zwei Zeilen, was er bewirkt. Die Schachzeichen (?!, ?, ??) stehen nur in der Zugliste hinter dem Kürzel und als Legende vor den Einstufungen, nie hinter dem Wort: „Fehler ?“ läse sich wie eine Frage.
- **„Züge zur Wahl“:** drei Kacheln mit Figur und Ziel („nach c6“, „schlägt f6“), Bewertung und Häufigkeit. Was die Zahlen bedeuten, steht unter „Mehr“, ohne die Engines zu nennen. „Beste Wahl“ ist immer der Zug, den auch Jess als besseren nennt. Antippen probiert den Zug aus, eigene Züge auf dem Brett tun dasselbe.
- **Ausprobieren** („Was wäre, wenn?“) ist eine eigene Ebene mit genau einem Ausgang. Eine Karte verdeckt alles zur Partie, auch Verlauf und Pfeile. Kopfleiste und Zurück-Pfeil gehen, ringsum wird es dunkler, nur das Brett bleibt stehen und spielt mit. Oben steht der Zug und was stattdessen gespielt wurde, dann das Urteil in Worten („Besser für dich“, ab 5 Prozentpunkten) mit der Gewinnchance, darunter in Worten, wie es weitergehen könnte, mit eigenen Pfeilen. Rückwärts endet es beim ersten Zug. Schließen oder Herunterziehen führt zurück an dieselbe Stelle der Partie, dort hat sich nichts geändert.
- **Unten** steht genau eine Hauptaktion: „Jess fragen“, auf der Karte „Ab hier weiterspielen“. Eine Leiste gibt es nicht.
- **Kopfleiste:** „Züge“ öffnet die Liste, daneben auf eigener Fläche der Filter, gefüllt, solange er etwas weglässt. Zu zweit steht darin auch, aus wessen Sicht die Analyse spricht. Er gilt für Liste und Verlauf, die Pfeile halten davon bei deinen Zügen („Dein Fehler 2 von 3“, wenn die Liste auch welche des Gegners zeigt). Er nennt zu jeder Wahl die Anzahl und beginnt immer mit allen Zügen.
- **Liste und Jess** öffnen sich genau unter dem Brett. Es bleibt frei und bedienbar: Was man in der Liste antippt oder wovon Jess spricht, ist dort sofort zu sehen.

Alle Zahlen gelten aus Sicht des Nutzers, damit Verlauf und Bewertung dasselbe sagen.

### Ab hier weiterspielen

Aktion in beiden Analysen, beim Coach klein am Ende des Gesprächs, sie meint die gezeigte Stellung. Das Fenster hat dieselben Bausteine wie „An Computer übergeben“, nur ohne Farbwahl. Von der Partie führt „Zurück“ an dieselbe Stelle der Auswertung.

### Leiste der Besprechung

Unten ein Highlight zurück („Vorheriges“, beim ersten noch nicht) und die Hauptaktion. „Zurück“ allein heißt nur der Pfeil oben, er verlässt die Seite. Jeder andere Weg zurück nennt sein Ziel („Zurück zum gespielten Zug“). Der Coach bespricht immer nur erwähnenswerte Züge, gute wie schlechte, sein Fortschritt steht unter dem Titel.

### Bluetooth-Schachbrett verbinden

Ein Fenster für alle Stellen, an denen man das Brett verbindet. Oben das Brett schräg in 3D, grau und mit leisen Kreisen auf dem Tisch, solange gesucht wird, vorn am Rand das Bluetooth-Zeichen in seinem eigenen Blau auf einem hellgrauen Kreis, darunter der Satz, dass es über Bluetooth läuft, und zwei Tipps. Ist Bluetooth aus oder nichts gefunden, wird das Zeichen grau. Verbunden bekommt das Brett Farbe, an der Stelle des Zeichens ein grünes Häkchen und die echte Stellung, dann schließt sich das Fenster von selbst. Wird nichts gefunden, endet die Suche mit den zwei wahrscheinlichsten Ursachen und „Noch einmal suchen“. Hat man Bluetooth für die App abgelehnt, steht dort, wozu das Brett es braucht, die zwei Schritte, es doch zu erlauben („Einstellungen öffnen“), und dass man auch ohne Brett spielen kann („Ohne Brett weiter“). Erlaubt man es, geht die Suche von selbst weiter. Sucht die App beim Start von selbst, bleibt sie still. Ein getrenntes Brett sucht sie erst wieder, wenn man es verbindet.

### Partien vom Brett

Fenster mit einem Satz zur Lage und einer Hauptaktion. Importiert wird die neueste Partie, auf dem Brett bleibt sie liegen. Liegen dort mehrere, gibt es den Schalter „Ältere Partien importieren“ (immer erst aus) mit dem Hinweis, dass die jüngeren dafür vom Brett gelöscht werden. Während der Übertragung bleibt es offen. Importierte Partien führen direkt zur Auswertung. Der Weg dorthin steht unter „Partien“, im Menü „Importieren“ immer und als Zeile über der Liste, wenn etwas Neues auf dem Brett liegt. Auf der Startseite steht er nur, solange es dort noch keine Partien und damit keinen Weg zur Liste gibt, ebenso der Import von Lichess und Chess.com.

### Partien von Lichess und Chess.com

Dasselbe Fenster für beide, mit der Frage „Welche Partie möchtest du auswerten?“ und den eigenen Partien, darunter „Ältere Partien anzeigen“. Antippen führt direkt zur Auswertung, erst dann liegt die Partie in der App. Ohne Konto steht dort nur, wozu es gut ist, mit dem Coach am Brett als Bild darüber, das beim Tippen dem Feld Platz macht: bei Lichess mit der Anmeldung, bei Chess.com mit einem Feld für den Namen.

### Partien

Liste nach Monat, zuletzt gespielte zuerst. Unter dem Gegner steht, woran man die Partie wiedererkennt: der entscheidende Moment („Dame verloren in Zug 12“), sonst die Eröffnung. Vorn zeigt ein Zeichen die Art, mit denselben Symbolen wie die Wege zu einer neuen Partie; der Computer ist ein Prozessor, kein Bildschirm, denn gemeint ist die Intelligenz, nicht das Gerät. Vom Brett importierte tragen das Schachbrett aus dem Menü „Importieren“. Alle Zeichen haben denselben Stil und dieselbe leise Farbe, keins sticht heraus. In Fenstern, deren Titel die Herkunft schon nennt, fällt es weg. Rechts oben steht das Ergebnis oder „Unterbrochen“; ist es bei einer Partie vom Brett offen, steht dort nichts. Passt es nicht neben den Titel, rückt es darunter. Jede Zeile öffnet die Partiedetails, keine führt direkt ans Brett: Gleich aussehende Zeilen tun dasselbe. VoiceOver sagt alles in Worten. Löschen durch Wischen nach links, auf der Startseite durch langes Drücken, sonst in den Partiedetails unter „Mehr“. Gefragt wird nirgends, stattdessen steht danach kurz unten „Partie gelöscht“ mit „Rückgängig“ (`deletionNotice()`). Beim allerersten Mal steht dabei, was Löschen bedeutet und dass die Partie bei Lichess oder Chess.com bleibt.

### Neuerungen

Alle Versionen untereinander, die neueste oben, erreichbar über die Einstellungen und nach einem Update über die Zeile auf der Startseite (Spezifikation P24). Der Nutzen steht vorn, nicht die Technik. Nur die wichtigste Neuerung der neuesten Version hat ein Bild, auf demselben Grün wie die Einführung, die übrigen sind Zeilen mit Zeichen. Wo es einen Ort dafür gibt, führt ein Knopf direkt dorthin. Ein Datum steht nicht dabei, denn wichtig ist nur, was neu ist.

### Profil

Wer hier spielt, erreichbar von der Startseite und als oberste Zeile der Einstellungen. Die App selbst hat kein Konto, „anmelden“ kann man sich nur bei Lichess. Vier Abschnitte der Reihe nach: der Name mit dem Satz, wofür er gut ist, die Spielstärke in denselben Worten wie beim Computer-Gegner, der Vorsatz und die Online-Konten. Ob die Spielstärke geschätzt oder angegeben ist, steht immer dabei, denn eine Wertung ist sie nicht. „Ändern“ öffnet ein niedriges Fenster mit dem Regler aus „Neue Partie“ und sagt, was die Änderung bewirkt. Den Vorsatz sagt Jess in derselben Blase wie vor der Partie, nur steht „Dein Vorsatz“ hier als Überschrift darüber wie bei den anderen Abschnitten. Gibt es keinen, steht Jess größer in der Mitte und erklärt, wie einer entsteht; dass noch Partien fehlen, ist etwas anderes, als dass sich gerade kein Fehler wiederholt, und nur dann führt ein Knopf zur neuen Partie. Unter „Online-Konten“ stehen Lichess und Chess.com mit ihren Logos, und darunter, dass die App zu keiner von beiden gehört.

### Einstellungen

Oben für sich das Profil, größer als die anderen Zeilen, wie in iOS; darunter nennt es Lichess und Chess.com, denn die sucht man hier. Dann drei Zeilen, die auf eigene Seiten führen, darunter Ansagen und Klänge, Darstellung, Brettdesign, Neuerungen mit der Version, Einführung, Lizenzen. Links steht, worum es geht, davor ein leises Zeichen wie in der Partienliste, rechts die Aktion mit einem Wort („Einführung“, „Ansehen“). Auf den Seiten „Bluetooth-Schachbrett“ und „Coach Jess“ steht oben, um wen es geht: das Brett auf dem Tisch, grau, solange es nicht verbunden ist, und Jess: „Hi, ich bin Jess und kann dich coachen“, in der Blase darunter, wie sich Jess in der Partie meldet oder dass Jess wartet, je nach Schalter. Auf eine Seite gehört nur, was ohne ihr Thema nichts bewirkt. Die Seiten: „Bluetooth-Schachbrett“ (Verbindung, LEDs, Töne; vorn steht nur, ob es verbunden ist), „Computer-Gegner“ (Engine, Tempo, Maia-Modelle) und „Coach Jess“ (Live-Coach, „Erweiterte Intelligenz“ für die KI: vorn der Einladungscode, der eigene Claude-Schlüssel als leiser Wechsel darunter). Je Thema eine Fläche, die Erklärung als Untertitel in der Zeile. Darunter steht sie nur, wenn sie für einen Untertitel zu lang ist, und dann nur zu diesem Thema. Dienste und Geräte werden verbunden und getrennt; vom Schlüssel ist nur die Rede, wo man ihn eingibt. Bevor Daten das Gerät verlassen, fragt ein Dialog und nennt den Empfänger. Auf „Coach Jess“ folgt nach dem Live-Coach der Abschnitt „Zusatzpaket“, danach nur noch „Freigeschaltet“.

„Brettdesign“ zeigt oben ein großes Brett, darunter eine Kachel je Design. Auch gesperrte lassen sich so ansehen: Das geltende Brett bleibt grün umrandet, das angesehene lila, und darunter steht, dass es eine Vorschau ist, dazu die lila Pill. Wer die Seite so verlässt, behält sein Brett.
