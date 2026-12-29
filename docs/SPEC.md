# Spezifikation

iOS-App auf Deutsch: auf dem Chessnut Go gegen Stockfish oder Maia-3, zu zweit (an einem oder zwei iPhones) oder online über Lichess spielen, Partien auswerten, optional mit einem Sprachmodell besprechen und bei Lichess ablegen. Mindestversion iOS 26 (Vorgabe der eingebetteten Engines).

Jede Anforderung hat eine Kennung. Tests nennen sie im Namen oder Kommentar nur dort, wo der Bezug sonst unklar wäre.

## 1. Architektur

| Ort | Inhalt | Läuft auf |
| --- | --- | --- |
| `Packages/CompanionCore` | Regeln, Brettlogik, UCI, Maia-Kodierung, Analyse, Coach, Lichess, Chess.com, Spielablauf | Linux, macOS, iOS |
| `Packages/EngineAdapters` | Bindung an SFEngine (Stockfish) und ONNX Runtime (Maia) | macOS, iOS |
| `App` | SwiftUI, Core Bluetooth, Keychain, Anmeldung | iOS |
| `LiveActivity`, `Shared` | Live-Aktivität als eigene Erweiterung, und was sie mit der App teilt. Vom Kern kennt sie nur `ChessDomain` | iOS |

Regel: Alles, was ohne Apple-Framework geht, gehört in den Kern und wird dort zuerst als Test geschrieben. Die öffentlichen Typen und Protokolle in `*Types.swift` sind der Vertrag zwischen den Modulen; Änderungen daran nur nach Absprache im zugehörigen Issue.

## 2. Brett (BoardLink)

**B1 Protokoll.** Classic-Profil, GATT:

| Zweck | UUID |
| --- | --- |
| FEN-Service / Notify | `1b7e8261-…` / `1b7e8262-2877-41c3-b46e-cf057c562023` |
| Operation-Service / Write / Notify | `1b7e8271-…` / `1b7e8272-…` / `1b7e8273-2877-41c3-b46e-cf057c562023` |

Befehle: Echtzeit `21 01 00`, LEDs `0A 08` + 8 Byte, Akku `29 01 00` mit Antwort `2A 02 <Bit 7 = lädt, Bit 0–6 = Prozent> <reserviert>`. Mindestabstand zwischen Schreibvorgängen 200 ms; ausstehende LED-Muster werden durch das neueste ersetzt. Scan ohne Service-Filter, Gerätename beginnt mit `Chessnut`.

**B2 Stellung.** Paket ab 34 Byte, Nutzdaten in Byte 2–33. Für Reihe `r` (0 = Reihe 8) und Protokollspalte `c` = 7…0 (7 = a-Linie): Byte `(r*8+c)/2 + 2`, gerades `c` unteres, ungerades oberes Nibble. Codes: 0 leer, 1 q, 2 k, 3 b, 4 p, 5 n, 6 R, 7 P, 8 r, 9 B, 10 N, 11 Q, 12 K. Unbekannter Code oder zu kurzes Paket: Fehler, kein Absturz. LED-Byte `r` = Reihe 8−r, Bit 7 = a-Linie.

**B3 Synchronisation** (`BoardSynchronizer`, reine Logik, Zeit wird hineingereicht):

- Stellungen gelten erst nach 300 ms Ruhe.
- Am Zug ist der Nutzer: Entspricht das Brett genau einem legalen Zug, wird er gemeldet. Rochade erst, wenn König und Turm stehen, egal in welcher Reihenfolge. En passant erst, wenn der geschlagene Bauer weg ist. Umwandlung nach der tatsächlich gesetzten Figur.
- Ein Turm, der neben den König zieht, kann der Anfang einer Rochade sein. Ist sie erlaubt, zählt er erst nach 2 s Ruhe als Turmzug, und mit dem König in der Hand wartet das Brett ohne Frist. Steht der Turmzug schon in der Partie, ersetzt ihn die Rochade, sobald der König steht, gegen den Computer samt dessen Antwort, solange sie auf dem Brett fehlt. Online geht das nicht, dort ist der Turmzug gesendet.
- Bleibt nach einer Umwandlung ein Bauer auf dem Feld (Ersatzdame fehlt), gilt nach 1,5 s Dame, und der Bauer zählt dort weiter als Dame.
- Fehlende Figuren während eines Zugs sind kein Fehler. Eine Abweichung wird erst nach 1,5 s Ruhe gemeldet.
- Nach dem Gegnerzug leuchten Start- und Zielfeld (Rochade: König- und Turmfelder), bis er nachgezogen ist. Danach gehen die LEDs aus.
- Bei Abweichung leuchten genau die falschen Felder.
- Wer beim Berichtigen oder Aufbauen eine Figur anhebt, sieht nur noch ihr Feld, und es blinkt, unabhängig von B5. Passen mehrere, ist es das nächste, freie zuerst. Wird die Figur nicht gebraucht, bleibt das Brett 3 s dunkel, und mit Tönen erklingt der tiefe. Es zählt die zuletzt angehobene Figur. Nach dem Absetzen oder 10 s ohne Änderung leuchten wieder alle falschen Felder. Figuren neben dem Brett erkennt es erst beim Absetzen.
- Fehlt beim Berichtigen nur noch die Figur in der Hand, darf der Nutzer mit ihr auch ziehen. Leuchten legale Zielfelder, gehen die vor.
- Optional (Einstellung, Standard aus): Beim Anheben einer eigenen Figur leuchten ihre legalen Zielfelder.
- Zeigt der Coach die Lösung eines Tipps, leuchten Start- und Zielfeld (`BoardHub.advise`), bis der Tipp geschlossen oder gezogen ist. Abweichungen und Gegnerzug gehen vor. Mit einer anderen Figur in der Hand leuchten deren Zielfelder, falls eingeschaltet.
- Steht das Brett um 180° gedreht, wird das an der Stellung erkannt; Stellung und LEDs werden umgerechnet. Auch die Startseite zeigt es dann richtig herum und weist auf die unpassenden Randkoordinaten hin.
- Zu zweit gelten die Züge beider Seiten. Antwortet der andere, bevor das Brett zur Ruhe kommt, werden beide Züge nacheinander gemeldet; drei Halbzüge auf einmal werden nicht geraten. Fehlen nur Figuren und erklärt das ein Zug, den jemand gerade ausführt, gilt noch nichts als gezogen.
- Wer seinen Zug auf dem Brett zurückstellt, bevor der Gegner gezogen hat, nimmt ihn zurück, auch beim Hinweis des Live-Coachs. Dafür muss das Brett den Zug schon gezeigt haben und genau wie davor stehen, samt geschlagener Figur. Online gilt es als Abweichung, dort muss der Gegner zustimmen (L8), nach dem Ende der Partie ebenso.
- Nach Verbindungsabbruch wird die Stellung neu abgeglichen, nie blind ein Zug übernommen, der zwei Halbzüge überspringt.

**B4 Verbindung.** Automatisch neu verbinden mit dem zuletzt genutzten Brett. Zustände: aus, nicht erlaubt, suche, verbinde, verbunden, neu verbinden. Akkustand alle 60 s.

**B7 Suche** (`BoardSearch`): CoreBluetooth sucht und wartet ohne Ende, die App nicht. Nach 30 Sekunden ist Schluss, ein Brett, das sich gemeldet hat, bekommt mindestens noch 10 Sekunden zum Verbinden. Ist Bluetooth aus, steht die Zeit und die Suche geht danach von selbst weiter. Wer abbricht, verliert das gemerkte Brett nicht. Beim Start sucht die App ein früher verbundenes Brett still und ohne Ende, bis man es trennt. Das Go schaltet Bluetooth laut Kurzanleitung nach 60 Sekunden ohne Verbindung ab, ein kurzer Druck auf die Einschalttaste schaltet es wieder ein.

**B5 Brettoptionen.** Das Go kennt je LED nur an und aus; einen Befehl für die Helligkeit gibt es nicht. Einstellbar sind: Zielfelder leuchten (B3), Gegnerzug blinkt (700 ms an, 400 ms aus, bis er ausgeführt ist; im Hintergrund durchgehend an, P19) und Töne, jeweils Standard aus. Tonbefehl: `0B 04`, Frequenz in Hz und Dauer in ms, je 2 Byte, höchstes zuerst. Ein Ton erklingt einmal je Gegnerzug einmal, wenn eine Abweichung beginnt, und beim Aufbauen für jede Figur, die nicht gebraucht wird. Der Brett-Test lässt ohne laufende Partie alle Reihen nacheinander leuchten und spielt einen Ton.

**B6 Partiespeicher.** Das Go zeichnet Partien ohne App auf. Befehle: Anzahl `31 01 00` (Antwort `32 01 <n>`), Speichermodus `21 01 01`, Lesen `33 01 00` und `34 01 01`, Löschen `39 01 00`. Die Antworten kommen auf dem Operation-Notify: Anfang `37 01 BE`, Ende `37 01 ED`, davor je nach Firmware die Größe `36 02 <Byte, niedrigstes zuerst>` zu 38 Byte je Stellung. Die Stellungspakete dazwischen kommen auf `1b7e8283-…` (Dienst `1b7e8281-…`) oder auf dem Operation-Notify. Danach immer zurück in Echtzeit.

- Lesbar ist nur die neueste Partie, die davor erst nach dem Löschen. Gelöscht wird nur auf Wunsch (P10) und erst, wenn die Endmarke da war, keine Stellung fehlt und die Partie auf dem iPhone gespeichert ist. Ob es geklappt hat, zeigt die Anzahl.
- `BoardRecording.games()` sucht die legale Zugfolge hinter den Stellungen (eine je Anheben und Absetzen). Zwischenhalte, Korrekturen, Zurücknehmen, sich überschneidende Hände, gedrehtes Brett, stehen gebliebene Umwandlungsbauern und Aufräumen stören nicht. Neu aufgestellt ohne zu speichern ergibt mehrere Partien. Passt kein legaler Zug mehr, endet die Partie dort und ist als unvollständig markiert.

## 3. Engines (EngineKit, EngineAdapters)

**E1 Stockfish** läuft im Prozess (`StockfishEmbedded`); es gibt genau eine Instanz, die Gegner und Analyse nacheinander bedient. Gegnerstärke über `UCI_LimitStrength` und `UCI_Elo` 1320–3190, darüber volle Stärke. Vor jeder Analyse werden die Begrenzungen zurückgesetzt.

**E2 Maia-3** über ONNX Runtime, Modelle 5M (mitgeliefert), 23M und 79M (Download in der App, Größe und SHA-256 geprüft). Eingaben `tokens` float32 [1,64,12], `elo_self`, `elo_oppo` float32 [1]; Ausgaben `logits_move` [1,4352], `logits_value` [1,3] als Verlust/Remis/Gewinn. Brett wird bei Schwarz am Zug gespiegelt (Reihen, nicht Linien). Kanäle: eigene P N B R Q K, dann gegnerische. Zugindex: `von*64+nach`, Umwandlungen `4096 + vonLinie*32 + nachLinie*4 + {q,r,b,n}`. Optimierungsstufe `basic`. Elo 600–2600.

**E3** Der Gegner zieht menschlich verteilt: Sampling mit Temperatur 1 in den ersten 10 Halbzügen, danach 0,6; Top-P 0,95. Nur legale Züge.

**E4** Abbruch einer Suche (Zurücknehmen, neue Partie) darf nie einen veralteten Zug liefern.

## 4. Analyse

**A1** Gewinnwahrscheinlichkeit nach Lichess: `50 + 50 * (2 / (1 + exp(-0.00368208 * cp)) - 1)`, cp auf ±1000 begrenzt, Matt = 100 bzw. 0.
**A2** Einstufung nach Verlust in Prozentpunkten: ab 5 Ungenauigkeit, ab 10 Fehler, ab 15 Patzer. Zug = bester Zug: `best`. Forciertes Matt verloren oder zugelassen: mindestens Fehler, außer die Stellung bleibt klar gewonnen bzw. war schon verloren (Regeln von lila `MateAdvice`).
**A3** Genauigkeit je Zug `103.1668 * exp(-0.04354 * verlust) - 3.1669 + 1`, begrenzt auf 0–100 (der Zuschlag von 1 stammt aus lila), je Seite wie Lichess gemittelt (gewichtetes und harmonisches Mittel).
**A4** Gesucht wird mit fester Knotenzahl (150 000 je Stellung, höchstens 1 s), damit die Einstufung nicht vom Tempo des Geräts abhängt. Fortschritt wird gemeldet, Abbruch jederzeit möglich.
**A5** Highlights (`GameReview.highlights`): Fehler des Spielers nach Größe des Verlusts, verpasste Chancen (Fehler direkt nach einem Fehler des Gegners) und bis zu zwei starke Züge. Stark heißt: bester Zug, jede Alternative kostet mindestens 12 Prozentpunkte, kein bloßes Zurückschlagen. Zusammen höchstens 6. Ungenauigkeiten füllen bis 4 auf, gute Züge mit mindestens 2 Prozentpunkten Verlust bis 3; eine fehlerfreie Partie bleibt ohne.
**A6** Fazit (`GameReview.verdict`) und Kennzahlen (`GameReview.stats`) entstehen ohne LLM. Das Fazit ist ohne Brett verständlich: keine Felder, Kürzel oder Zugnummern. Seine Überschrift sagt, wie es zum Ergebnis kam, nicht das Ergebnis selbst.
**A8 Zugwahl** (`MoveExplorer`): Zu jeder Stellung der vollständigen Analyse zeigt die App, was dort möglich war: die drei besten Züge von Stockfish, den Zug, den Maia bei der Vergleichsstärke für den wahrscheinlichsten hält, den gespielten und den gerade ausprobierten, der beste zuerst. Zum gespielten Zug gilt überall die Zahl aus der Auswertung. Gerechnet wird mit der Suchgrenze aus A4, erst wenn eine Stellung kurz stehen bleibt, und nur einmal. Bewertungen gelten aus Sicht des Nutzers. Eigene Züge und Varianten liegen neben der Partie, ändern sie nicht und werden nicht gespeichert. Wer dabei den Zug aus der Partie spielt, ist wieder in ihr. Ein Sprachmodell wird hier nie gefragt.
**A7 Eröffnung** (`OpeningBook`): Name der letzten bekannten Stellung, unabhängig von der Zugfolge, und ab wann die Partie eigene Wege ging. Grundlage ist die Namensliste von Lichess mit deutschen Namen aus `scripts/openings-de.tsv`; seltene Varianten heißen wie ihre Eröffnung. Unter drei Halbzügen gibt es keinen Namen. Zu den meisten gibt es eine kurze Erklärung mit den typischen Zügen (`OpeningBook.note`, von Hand geschrieben in `Resources/opening-notes.tsv`); eine Variante ohne eigene führt zu der ihrer Eröffnung. Ein Test spielt alle Züge nach.

## 5. Coach

**C1** Tipps, Live-Coach und Auswertung funktionieren ohne Zugang zu einer KI, mit Texten aus `LocalCoach`. Ein Sprachmodell („das Modell“) kommt über einen von zwei Zugängen dazu (C12).
**C12 Zugang** (`CoachAccount`): entweder ein Einladungscode, dann fragt unsere Funktion das Modell an, oder der eigene Claude-Schlüssel. Verbunden ist höchstens einer, er liegt nur in der Keychain. Einen Code prüft die App beim Verbinden, ohne dass es zum Tageslimit zählt. Davor fragt sie, ob Stellungen an die KI gehen dürfen, und nennt den Empfänger; ohne Zustimmung gibt es keinen Zugang und damit keine Anfrage. An die Funktion gehen nur Kennzeichen der Aufgabe, Fakten und bei der Korrekturrunde Entwurf und Einwand. Anweisungen und Schemata liegen dort und stammen aus `Prompts.swift`: Wer sie ändert, muss die Funktion nachziehen. Ihre Adresse steht nicht im Repo (`Config/App.xcconfig`), ohne sie bietet die App nur den eigenen Schlüssel an.
**C13 Ausfall:** Ist das Tageslimit erreicht, fehlt das Netz oder ist die KI gestört, gelten die lokalen Texte, und ein Satz sagt, warum. Während der Partie steht er je Grund nur einmal. Feste Fragen (C11) bleiben dann unbeantwortet, außer „Was wäre besser gewesen?“. „Noch einmal“ gibt es nur, wo ein neuer Versuch etwas bringt, also nicht beim Tageslimit.
**C2** Stockfish entscheidet, Regeln benennen, das Modell formuliert. `LocalCoach` erkennt in den Engine-Varianten Motive (Matt bis 5 Züge, Figurenverlust, Gabel, verpasster Gewinn, Umwandlung) und sagt nur, was die Varianten belegen. Das Modell wird gefragt, wenn kein klares Motiv vorliegt, für die Auswertung einer Partie und für die Fragen dazu (C11). Je Aufgabe genau eine Anfrage ohne Werkzeuge.
**C10 Fakten:** Was das Modell bekommt, steht in Worten da, aus Sicht des Spielers und ohne FEN und Kürzel (`FactPack`): wer wo steht, was angegriffen, gedeckt und gefesselt ist, was jeder Zug auf dem Brett ändert, warum er gut ist, wie es weiterginge und was dabei geschlagen wird. Als Drohung zählt nur, was dem Gegner Matt oder Material bringt, wenn der Spieler aussetzt; das prüft die Engine. Modelle verlesen sich an Kürzeln, deshalb rechnet die App alles vor, was sich berechnen lässt.
**C3** Antworten kommen als strukturiertes JSON und werden nachgerechnet. Der lokale Text springt ein, wenn einer Kürzel oder fremde Felder nennt, eine Figur auf ein falsches Feld oder zur falschen Seite stellt, einen unmöglichen Zug beschreibt oder eine gedeckte Figur ungedeckt nennt (`Claims`); neu angefragt wird nicht. Nur bei Fragen (C11) bekommt das Modell die Fehler einmal zurück; was danach noch falsch ist, fällt weg. Zeichnungen stammen aus den Engine-Varianten, nur bei Fragen vom Modell (geprüft, ungültige Felder werden verworfen).
**C4** Tipps in drei Stufen: Frage, Idee, Lösung. Stufe 1 und 2 nennen den Zug nicht, auch nicht als Pfeil. Bei einem Schlagzug darf Stufe 2 das Ziel zeigen, aber nicht, womit man es schlägt. Stufe 3 muss den besten Zug nennen, sonst gilt der lokale Text; mit verbundenem Brett leuchtet er dort (B3). Alle Stufen entstehen beim ersten Tippen: die Frage sofort, Idee und Lösung lokal oder aus einer einzigen Anfrage an das Modell, während der Nutzer nachdenkt. Dauert sie nach dem Aufklappen länger als 5 s, gilt der lokale Text.
**C5** Auswertung nach der Partie: Fazit, ein Moment mit Zeichnung je Highlight (A5), eine Übungsempfehlung. Das Modell wird erst gefragt, wenn der Nutzer den Coach öffnet, und je Partie nur einmal. Bis dahin und ohne Zugang gelten die lokalen Texte.
**C11 Fragen zur Auswertung** (`CoachQuestion`): Der Nutzer tippt feste Fragen an, frei schreiben kann er nicht. „Was wäre besser gewesen?“ und nach einer Aufgabe (C15) „Was ging bei meinem Zug schief?“ beantwortet `LocalCoach`, die übrigen das Modell, ohne Zugang fehlen sie. „Woran hätte ich das erkannt?“ gibt es zu eigenen Fehlern ab Ungenauigkeit und verrät den besseren Zug nicht, „Was hat mein Gegner jetzt vor?“ zu allen anderen Zügen, „Worauf kommt es jetzt an?“ zu beiden. Nach dem letzten Zug bleibt nur die erste. Jede Frage steht für sich, bekommt genau die Fakten, die sie braucht, und wird je Zug nur einmal gestellt, nach einem Fehler auf Wunsch noch einmal.
**C15 Fehler selbst lösen** (`Exercise`): Zu Fehlern und verpassten Chancen sucht der Nutzer erst selbst den besseren Zug, auf dem Bildschirm oder auf Wunsch am echten Brett, wo die Stellung dafür aufgebaut wird. Davor sagt der Coach, warum der Zug schwach war (`LocalCoach.flaw`), ohne den besseren zu verraten; der Tipp bringt danach noch etwas Neues. Gelöst ist die Aufgabe mit jedem Zug, der höchstens 5 Prozentpunkte hinter dem besten liegt (A2); ist es nicht der beste, nennt der Coach ihn dazu. Ein Fehlversuch verrät ihn nicht, höchstens, was der Gegner darauf antwortet. Tipp (Stufe 2 aus C4) und Lösung gibt es jederzeit. Fragen zum Zug kommen erst nach der Auflösung, weil ihre Antworten den besseren Zug verraten können. Zu kleinen Verbesserungen gibt es keine Aufgabe. Der Stand gilt, solange die Auswertung offen ist, und wird nicht gespeichert.
**C6** Sprache: Deutsch, du-Form, kurz, keine Floskeln, keine Emojis. Ein Gedanke je Satz, höchstens zwei Sätze je Absatz. Züge in Worten statt Kürzeln und im Satz gebeugt (`MovePhrase`), mit mehreren Satzmustern, die am Zug hängen. Gespeicherte Berichte in älterer Sprache schreibt das Modell beim nächsten Öffnen einmal neu. Fazit, Überschriften und Übung ohne Felder und Zugnummern, weil dort kein Brett daneben steht.
**C8 Begründung:** Zu jedem besseren Zug nennt der Coach bis zu zwei Gründe aus Stellung und Variante (`Purpose.advantages`): Matt, Gewinn, verhinderter Verlust, Angriff, Abtausch, Entwicklung und weitere, dazu der Schlagzug, den die Variante als Nächstes vorsieht. Was der gespielte Zug auch leistet, fällt weg. Ohne belegbaren Grund steht dort, wie sich die Gewinnchance unterscheidet.
**C7 Live-Coach** (abschaltbar, Standard an): Während der Nutzer überlegt, prüft Stockfish die Stellung (3 Varianten, Suchgrenze wie bei der Auswertung). Nach dem Zug folgt nur dann eine zweite Suche, wenn er nicht unter diesen Varianten war. Bei Fehler oder Patzer (A2), außer in klar gewonnener (ab 85 % danach) oder verlorener Stellung (unter 5 % davor), erscheint ein kurzer Hinweis, bevor der Gegner zieht. Ohne Reaktion zieht er nach 7 s, die ablaufende Zeit ist zu sehen (`GameSession.opponentPause`); der Hinweis verschwindet mit dem nächsten eigenen Zug. Aufgeklappt wartet der Gegner ohne Frist. Zurücknehmen ist freiwillig, und zum selben Zug in derselben Stellung meldet sich der Coach nur einmal. Das Modell wird erst beim Aufklappen gefragt.
**C16 Gespräch zum Live-Coach** (`ConversationScript`, `CoachTalk`, `GameCoach`): Aufgeklappt nennt der Coach die Ursache, dann fragt der Spieler nach. Die Fragen sind fest, welche dasteht, hängt von der letzten Frage und der Lage ab, höchstens zwei zugleich:
- am Anfang „Wie macht er das?“ (nur, wenn die Ursache den Weg offen lässt) und „Was wäre besser?“
- nach dem besseren Zug „Und wenn er zurückschlägt?“, wenn der Zug nach Figurenverlust aussieht und eine eigene Suche zeigt, dass er trotzdem trägt, sonst „Wie ginge es dann weiter?“
- nach dem Einwand „Und wenn er nicht zurückschlägt?“, sofern das die stärkste Antwort ist.

Eine Frage steht nur da, wenn ihre Antwort etwas Neues sagt; Sätze, die schon dastehen, fallen aus der Antwort heraus. Jede Antwort bringt die Stellung mit, von der sie handelt.
**C17 Danach** (`CoachRemark`): Nur wer die Meldung geöffnet hat, hört noch einmal vom Coach, höchstens zweimal und ohne dass die Partie wartet. Beides verschwindet mit dem nächsten eigenen Zug.
- Reaktion: Nimmt der Spieler zurück und spielt gut, bestätigt der Coach den Zug mit Grund. Ein anderer guter Zug gilt als gut, nicht als zweite Wahl. Ein neuer Fehler ist eine neue Meldung (C7).
- Abrundung nach dem Gegenzug: warum der Gegner nicht zurückgeschlagen hat, ob die Gefahr noch besteht, wenn der Spieler dabei geblieben ist, oder was jetzt zählt, ohne den Zug zu verraten. Hat der Coach nichts Belegbares, schweigt er.
- Ein Tipp dazwischen beendet das Gespräch.

Zu zweit gibt es nur „Was wäre besser?“ und eine Bestätigung ohne Ausblick, weil der andere mitliest.
**C18 Wer die Texte schreibt:** Die Fragen und ihre Reihenfolge legt der Kern fest, die Texte kommen von `LocalCoach` oder einem `ConversationWriter` (Modell). Der schreibt alle Antworten in einer Anfrage, sobald sich der Coach meldet. Nach dem Tippen wartet der Spieler höchstens 2 s auf ihn, dann gelten die lokalen Texte. Reaktion und Abrundung kommen immer von `LocalCoach`.
**C9 Zu zweit:** Einen Tipp bekommt, wer am Zug ist. Der Live-Coach hat dort eine eigene Einstellung (`CoachAudience`: aus, für beide oder nur für einen; Standard aus, weil der andere mitliest). Sie hängt am Menschen, nicht an der Farbe, und gilt nach der Revanche weiter. Er hält die Partie nicht an und verschwindet mit dem nächsten Zug. Über jeder Meldung steht, wen der Coach meint („Für Weiß“).
**C14 Entscheidender Moment** (`DecisiveMoment`): Womit eine Partie in der Liste wiederzuerkennen ist („Dame verloren in Zug 12“). Gesucht wird ab dem Fehler, nach dem der Verlierer nicht mehr über 40 % Gewinnchance kam. „Verloren“ heißt eine Figur nur, wenn sie wirklich ohne Gegenwert geschlagen wurde, sonst steht dort „Wendepunkt“. Hing die Partie an keinem einzelnen Zug, bleibt er leer.

## 6. Lichess

**L1** Freiwillige Anmeldung mit OAuth2 PKCE, ohne Client-Secret, Rücksprung über `io.github.juwues.chessnutcompanion://lichess`. Einzige Berechtigung ist `board:play` zum Spielen. Wer sich vorher nur zum Speichern angemeldet hat, stimmt vor der ersten Online-Partie einmal neu zu. `state` wird geprüft.
**L2** Beendete Partien werden als PGN über `POST /api/import` abgelegt (automatisch, abschaltbar). Fehlgeschlagene Uploads werden vorgemerkt und später nachgeholt; keine Partie wird doppelt importiert. Eine Vormerkung gilt nur für das Konto, unter dem sie entstand, und verschwindet, wenn die Partie gelöscht wird. 401 beendet die Anmeldung, 403 betrifft nur die eine Anfrage. 429: 60 s Pause.
**L3** Abmelden widerruft das Token. Anmeldung und Ablage gehören `LichessAccount`: Weist Lichess eine Anfrage ab, endet nur die Anmeldung, mit der sie gestellt wurde.
**L4 Online spielen** über die Board API: Standardschach mit Uhr, gegen Freunde ab Blitz (Bedenkzeit plus 40 Aufschläge ab 3 Minuten), gegen Zufallsgegner ab Schnellschach (ab 8 Minuten). Kein Fernschach, kein Bullet, keine Varianten, kein Chat.
**L5 Gegner finden** (`OnlineLobby`): einen Namen herausfordern, eine Herausforderung annehmen, einen Link verschicken oder suchen. Die Suche beginnt von vorn, wenn sie bei Lichess abläuft. Verlässt der Nutzer den Bildschirm, wird alles zurückgezogen. Neue Partien kommen aus dem Ereignisstrom; geht dort etwas verloren, aus der Liste der laufenden Partien.
**L9 Einladung per Link:** eine offene Herausforderung, eine Stunde gültig. Wer den Link zuerst annimmt, spielt mit, ungewertet auch ohne Konto (dann „Gast“). Die App erstellt sie ohne Token und nimmt sie sofort selbst an: Mit Token verlangte Lichess `challenge:write`, und erst durch das Annehmen lässt sie sich zurückziehen. Beginnt die Partie, während die App im Hintergrund ist, meldet sie der Ereignisstrom nach der Rückkehr.
**L10 Eigene Partien** (`AccountGames` mit `LichessHistory`): Liste der bei Lichess beendeten Partien im Standardschach, seitenweise, ohne Filter in der Anfrage (der Suchindex von Lichess hinkt hinterher). Erst Antippen legt eine Partie in der App ab, als `GameRecord` mit `online`, nie doppelt. Ausgewertet wird sie wie jede andere.
**L6 Lichess hat recht** (`OnlinePlay`): Züge, Uhr und Ergebnis folgen dem Stand von dort. Der eigene Zug steht sofort auf dem Brett, gilt bis zur Bestätigung als ausstehend und wird nach einem Verbindungsabbruch nachgereicht. Lehnt Lichess ihn ab, verschwindet er. Remis durch Wiederholung oder 50 Züge entscheidet nicht die App (`ChessGame.isRefereed`).
**L7 Keine Computerhilfe:** Coach, Tipp, Live-Coach, Übergabe und jede Engine-Suche sind während einer Online-Partie aus. `GameSession` erzwingt das selbst, was je Spielart gilt, steht in `GameMode`. Danach wird ausgewertet wie immer.
**L8 In der Partie:** Remis anbieten und beantworten, aufgeben, abbrechen, solange nicht beide gezogen haben, um das Zurücknehmen bitten, den Sieg beanspruchen, wenn der Gegner wegbleibt. Die Uhr läuft bei Lichess weiter, auch wenn die App zu ist. Abgebrochene Partien werden nicht aufgehoben. Online-Partien liegen schon bei Lichess und werden nicht importiert.

### Chess.com

**X1 Nur beendete Partien** (`ChessComKit`): Die öffentliche Schnittstelle (`api.chess.com/pub`) liefert Partien zum Lesen und nimmt keine Züge an. Gespielt wird online deshalb nur über Lichess. Zugänge für elektronische Bretter vergibt Chess.com auf Antrag; bis dahin zeigt die App keinen Weg dorthin. Die Webseite in der App fernzusteuern ist kein Ersatz: Das bricht mit jeder Änderung dort und ist mit den Regeln zu Hilfsprogrammen nicht geklärt.
**X2 Name statt Anmeldung** (`ChessComAccount`): Es genügt der eigene Name, geprüft über das Profil und auf dem Gerät gemerkt. Gibt es das Konto nicht mehr, vergisst ihn die App und fragt neu.
**X3 Partien** (`ChessComHistory`): Chess.com liefert ganze Monate. Geladen wird nacheinander und erst, wenn eine Seite sie braucht. Abgebrochene Partien fehlen. Gezeigt, abgelegt und ausgewertet wird wie in L10, mit `OnlineGame.platform`. Zu Lichess werden sie nicht hochgeladen, und niemand daraus gilt als Freund zum Herausfordern.

## 7. Spielablauf (PlaySession)

**P1** Partie läuft auf dem Brett und auf dem Bildschirm gleichberechtigt; ohne Brett ist alles spielbar.
**P2** Zurücknehmen nimmt den eigenen und den Gegnerzug zurück, zu zweit einen Halbzug. Aufgeben mit Rückfrage, zu zweit für jede Seite, dazu Remis durch Vereinbarung. Nach dem Ende: Ergebnis, Auswertung, Revanche.
**P3** Eine unterbrochene Partie übersteht den App-Neustart und eine neue Partie. Wurde seither keine andere gespielt, ist „Weiterspielen“ die Hauptaktion. Ältere unterbrochene Partien stehen gekennzeichnet in der Partieliste und lassen sich über ihre Partiedetails fortsetzen. Ist ein Brett verbunden, geht es erst weiter, wenn die Stellung darauf steht, oder auf Wunsch auf dem Bildschirm.
**P12 Partien verwalten** (`GameLibrary`): Nur sie ändert, speichert und löscht Partien. Partie, Auswertung und Upload melden mit `GameChange`, was sich ändert, nie einen ganzen Stand. Was sich nicht speichern lässt, bleibt vorgemerkt, der Nutzer erfährt es einmal.
**P4** Gegen lokale Engines und zu zweit am selben Brett ist Hilfe erlaubt; in Online-Partien nicht (L7).
**P5** Der Gegner lässt sich eine leicht schwankende Mindestzeit, die neben der Suche herläuft: kürzer beim Zurückschlagen, bei nur einem möglichen Zug und in der Eröffnung, ab und zu länger. Wählbar: Sofort (0,7 s), Natürlich (Standard), Gemütlich (doppelt).
**P11 Engine und Stärke** (`OpponentChoice`): Engine und Maia-Modell sind Vorlieben aus den Einstellungen, vorausgewählt ist Maia. Für eine einzelne Partie lässt sich die Engine wechseln, ohne die Vorliebe zu ändern. Die Stärke merkt sich die App von Partie zu Partie; kann eine Engine sie nicht spielen, nimmt sie den nächsten möglichen Wert und sagt es beim Wechsel der Engine an (`OpponentChoice.adjustment`). Die Farbe wechselt als Vorgabe von Partie zu Partie: Gegen den Computer bekommt man die andere als in der zuletzt gespielten (`nextSideAgainstComputer`), zum Einstieg Weiß.
**P6** Beim ersten Start führen vier Schritte ein: Überblick, Brett verbinden, Gegnerstärke mit freiwilligen Modell-Downloads, Coach. Jederzeit zu überspringen und in den Einstellungen wieder aufrufbar.
**P15 Ab hier weiterspielen:** Aus jeder Stellung der Auswertung geht es gegen den Computer weiter, auch nach dem besseren Zug. Vorgewählt ist der Gegner von damals, der Nutzer behält seine Farbe. Es entsteht eine eigene Partie mit dieser Startstellung (`GameRecord.startFEN`), die alte bleibt, wie sie ist. „Noch einmal ab dieser Stellung“ tauscht die Farben nicht.
**P16 Ab der Stellung auf dem Brett** (`Placement.startableGames`): Stehen auf dem verbundenen Brett schon Figuren, beginnt eine neue Partie auf Wunsch mit ihnen, gegen den Computer oder zu zweit, online nicht (L4).

- Zur Wahl steht das schon vor dem Start neben der Grundstellung und nur, wenn die Figuren eine eigene Stellung sind und kurz ruhig stehen (`offersStart(from:)`): nicht bei der Grundstellung, nicht ohne beide Könige, nicht nach Matt oder Remis und nicht bei den Resten der letzten Partie, auch wenn deren letzte zwei Züge am Brett fehlen. Was noch fehlt, fragt danach ein Fenster, die Farbe ist von davor übernommen. Bis zur Antwort gibt es keine Partie, also läuft keine Uhr und der Computer zieht nicht. Wer inzwischen die Grundstellung aufbaut, ist wieder bei der Vorbereitung.
- Das Brett kennt nur die Figuren. Wer am Zug ist, sagt der Nutzer; steht eine Seite im Schach oder hätte die andere keinen Zug, steht es fest. Rochiert werden darf, solange König und Turm zu Hause stehen. En passant geht beim ersten Zug nicht.
- Ohne Könige, mit Bauern auf der ersten oder letzten Reihe, mit mehr als 16 Figuren einer Farbe, mit beiden Königen im Schach und nach Matt oder Remis beginnt nichts. Die App nennt den Grund, geändert wird am Brett.
- Wie herum das Brett steht, ist ohne Grundstellung nur an den Bauern geschätzt (`Placement.isUpsideDown`). Lassen sie es offen und begänne umgedreht eine andere mögliche Partie (`Placement.couldBeTurned`), kann der Nutzer die Stellung umdrehen. Das gilt bis zur nächsten Grundstellung, zu klar stehenden Bauern oder zur nächsten Verbindung.
- Wie bei P15 bleibt die Revanche bei dieser Stellung und ihren Farben, und die Partie zählt nicht für Verlauf und Farbwechsel.

**P7 Zu zweit:** Zwei Menschen spielen am selben Brett oder auf dem Bildschirm (`GameRecord.opponent` ist `nil`). Online über Lichess ist eine Variante davon (`GameRecord.online`, L4 bis L8). Aufzeichnung, Fortsetzen, Ablage und Auswertung wie gegen den Computer. Die Auswertung lässt sich aus beiden Sichten lesen (`ReviewSession.look(from:)`), gerechnet wird nur einmal. Beide Spieler können Namen haben (`GameRecord.names`), freiwillig und höchstens 20 Zeichen lang. Sie ersetzen „Weiß“ und „Schwarz“ überall und wechseln bei der Revanche mit der Farbe. Im PGN steht für die eigene Seite weiter der Lichess-Name.
**P18 An zwei iPhones** (`NearbyPlay`, Spielart `nearby`): Zwei Menschen im selben Raum, jeder an seinem iPhone, wahlweise mit eigenem physischen Brett. Kein Server, kein Konto, kein Internet.
- **Finden:** Das eine zeigt einen QR-Code, das andere scannt ihn in der App oder mit der Kamera-App (`NearbyInvitation`). Der Code gilt für genau eine Partie und enthält einen zufälligen Namen, unter dem sich die iPhones finden, und den Schlüssel der Verbindung (`NearbyNetworkLink`: lokales WLAN oder direkt, TLS mit vereinbartem Schlüssel). Die Farbe wählt, wer einlädt, vorgewählt ist Zufall. Die Partie beginnt in der Grundstellung, sobald beide da sind.
- **Wer recht hat:** Das einladende iPhone führt die Partie wie online Lichess, prüft jeden Zug und schickt immer den ganzen Stand. Der eigene Zug steht sofort auf dem Brett und geht auch ohne Verbindung, höchstens einer je Seite kann so ausstehen. Er wird nachgereicht, auch nach einem Neustart der App, aber nicht, wenn inzwischen etwas zurückgenommen wurde (`takebacks`).
- **Vorschläge:** Remis, Zurücknehmen und Revanche brauchen die Zustimmung des anderen. Wer zieht, lehnt damit ab; schlagen beide dasselbe vor, gilt es. Zurückgenommen wird, bis wieder dran ist, wer gefragt hat. Aufgeben geht sofort, aber nur mit Verbindung. Die Revanche tauscht die Farben und bekommt einen neuen Schlüssel.
- **Unterbrechung:** Alle 3 Sekunden kommt ein Lebenszeichen, nach drei ausgebliebenen gilt die Verbindung als abgerissen, beim Verlassen der App sofort. Beide suchen einander weiter, solange die Partie offen ist, auch nach „Weiterspielen“. Kommt der andere nicht wieder, geht sie an einem iPhone zu zweit weiter (`GameRecord.playOnOneDevice`).
- **Hilfe und Zeit:** Coach, Tipp, Übergabe und jede Engine-Suche sind aus, denn nur einer sähe sie. Es gibt keine Bedenkzeit; die gebrauchte Zeit misst jedes iPhone für sich, sie steht ohne Verbindung.
- **Versionen:** Verstehen sich die Fassungen der App nicht (`NearbyInvitation.version`), sagt sie das, statt zu spielen. Beide speichern die Partie aus ihrer Sicht.

**P19 Im Hintergrund** (`GameCompanion`, `LiveGame`): Am verbundenen Brett geht die Partie gegen den Computer und zu zweit weiter, wenn das Gerät gesperrt oder eine andere App offen ist, samt Uhr, LEDs, Live-Coach und Ansagen. Reißt die Verbindung ab, steht die Uhr, bis das Brett wieder da ist. Ohne Brett steht sie wie bisher.
- **Laufzeit:** iOS hält die App an und weckt sie bei jedem Signal vom Brett für rund 10 Sekunden. Solange der Computer am Zug ist, meldet sie deshalb Rechenzeit an, er überlegt höchstens 2 s zum Schein, und beim Live-Coach wartet er höchstens 3 s. Eine gescheiterte Suche wiederholt sie nach der Rückkehr.
- **Bedenkzeit:** Läuft sie ab, während die App angehalten ist, gilt das beim nächsten Signal, und ein späterer Zug zählt nicht.
- **Live-Aktivität:** was am Brett zu tun ist, sonst wer dran ist und der letzte Zug, dazu beide Uhren, der Hinweis des Live-Coachs und am Ende das Ergebnis. Die laufende Uhr zeichnet iOS selbst weiter. Sie beginnt mit der Partie am Brett, weil iOS das nur bei geöffneter App erlaubt, und endet mit ihr; ein Ergebnis im Hintergrund bleibt 15 Minuten stehen. Den Bildschirm wecken nur der Live-Coach, denn auf ihn muss man gleich reagieren, und ein Sieg (P21).
- **Grenzen:** Online und an zwei Geräten kommen die Züge des anderen über das Netz, und das weckt eine angehaltene App nicht. Dort gibt es keine Live-Aktivität. Beendet iOS die App ganz, geht es erst nach dem Öffnen mit „Weiterspielen“ weiter.

**P8 Übergabe:** Während der Partie kann ein Mensch für den Computer weiterspielen und der Computer für einen von zwei Menschen, auch während die Engine rechnet. `playerSide` ist immer mit einem Menschen besetzt; übernimmt der Computer diese Seite, wechselt die Sicht zum anderen. Übergaben mit Zügen dazwischen stehen in der Partie (`handovers`), in den Details der Auswertung und im PGN.
**P9 Schachuhr:** Jede Partie misst die Zeit beider Seiten (`GameClock`), ohne Limit hochzählend, mit Bedenkzeit herunter und wahlweise mit Aufschlag je Zug. Sie läuft ab dem ersten Zug und nur, während jemand ziehen kann; beim Aufbauen, beim Hinweis des Live-Coachs, bei einem Ausfall der Engine und ohne verbundenes Brett im Hintergrund steht sie (P19). Von Hand angehalten läuft sie mit dem nächsten Zug weiter. Zurücknehmen gibt keine Zeit zurück. Wer die Bedenkzeit überschreitet, verliert, gegen einen einzelnen König ist es remis. Im Querformat zeigt die Partie nur die Uhr, alle anderen Bildschirme bleiben hochkant.

**P14 Verlauf** (`PlayerProgress`): Es zählen beendete Partien ab der Grundstellung gegen Computer oder online mit mindestens zehn eigenen Zügen oder Matt, ohne Übergabe. Zu einer Partie zählt nur, was davor gespielt wurde. Nichts davon wird gespeichert, alles entsteht neu aus Partie und Auswertung. Damit es gleich eine Bilanz gibt, wertet die App nach jeder Partie im Hintergrund die neueste zählende Partie ohne Auswertung aus, dann die davor, höchstens die letzten fünf. Eine neue Partie bricht das ab, eine geöffnete Auswertung übernimmt es. Im Stromsparmodus, bei heißem Gerät und beim Laden alter Partien bleibt es aus, und ist die App nicht zu sehen, wartet es, bis sie es wieder ist. Das Modell wird dafür nie gefragt.
- Eigener Schnitt: Mittel der letzten zehn ausgewerteten Partien, ab dreien.
- Vorsatz (`Resolution`): die Gewohnheit gegen das häufigste Fehlermuster der letzten fünf ausgewerteten Partien, ab drei passenden Fehlern. Nach der Partie folgt die Bilanz zu dem Vorsatz, der vorher galt.
- Passende Stärke: nach drei Siegen oder Niederlagen in Folge gegen dieselbe Engine und Stärke ein Schritt von 100 Elo, wieder nach sechs und neun. Remis beendet die Folge. Die App fragt nur.

**P10 Partien vom Brett:** Liegen neue Partien im Speicher, bietet die Startseite den Import an. Sie werden zu Partien zu zweit (`GameRecord.origin`) und gelten als beendet. Tag, Spieler und oft das Ergebnis sind unbekannt, das Ergebnis lässt sich in der Auswertung nachtragen. Zu Lichess kommen sie erst mit Ergebnis. Die Rohdaten bleiben in `RecordingArchive`, bis die Partie gelöscht wird. Dieselbe Aufzeichnung wird nie doppelt angelegt. Importiert wird nur die neueste Partie, gelöscht wird dabei nichts. Für ältere löscht die App auf Wunsch die jüngeren, die älteste bleibt liegen. Die Startseite bietet erst wieder etwas an, wenn die Anzahl auf dem Brett steigt.

**P12 Brett wechseln:** Während jeder Partie lässt sich ein Brett verbinden oder trennen, gegen den Computer, zu zweit und online. Zeigt das neu verbundene Brett eine begonnene Partie nicht, wird erst aufgebaut (`BoardHub.isSettingUp`), und bis die Stellung einmal gepasst hat, zählt kein Zug vom Brett. Letzteres gilt auch für die Grundstellung, wenn mehr als vier Felder abweichen; die Partie wartet dafür aber nicht. Während das Fenster zum Verbinden offen ist, steht die Uhr, online läuft sie weiter.

- Gegen den Computer und zu zweit wartet die Partie so lange wie nach P3, auch die Uhr und die Engine. Online wartet nichts: Der Hinweis nennt die laufende Uhr, und auf dem Bildschirm lässt sich weiter ziehen.
- Trennen lässt die Partie sofort auf dem Bildschirm weitergehen, auch mitten im Aufbauen. Vorher gehen die LEDs aus.
- Nach einem ungewollten Abbruch läuft die Partie weiter (B3). Weicht das Brett danach auf mehr als vier Feldern ab, wurde inzwischen auf dem Bildschirm gespielt, und es wird ebenfalls aufgebaut.

**P13 Am echten Brett:** Solange ein Brett verbunden ist, auch während eines Abbruchs, liegt das iPhone daneben.

- Was am Brett zu tun ist, steht groß da (`BoardGuide.task`): eine kurze Überschrift mit den Feldern, darunter ein Satz. Ist nichts zu tun, steht dort, wer dran ist, und der letzte Zug. Nach dem Ende steht dort das Ergebnis, und abgeräumte Figuren gelten nicht als Abweichung.

**P17 Ansagen** (`ReadAloud`: nichts, nur Coach, nur Züge oder beides; Standard nichts, in den Einstellungen und in der Partie umschaltbar, mit und ohne Brett): der Zug des Gegners mit Startfeld und alles, was der Coach sagt, auch Tipps, in der Reihenfolge, in der es erscheint (`Narrator`). Eigene Züge und Züge zu zweit nicht. In der Partie steht nur zur Wahl, was es dort gibt (`GameSession.readable`). Schließt man den Coach, verstummt er; ein Zug wird zu Ende gesagt. Es spricht die Stimme von iOS auf dem Gerät, auch bei stummgeschaltetem iPhone, und Musik wird so lange leiser.

**P20 Partie als Film** (`MoveReel`, `GameFilm`): Jede beendete Partie mit mindestens einem Zug lässt sich als kurzer Film ansehen und als Video teilen (MP4, 1080 × 1350, 30 Bilder je Sekunde). Er entsteht ganz auf dem Gerät. Das Schlussbild gibt es auch als eigenes Bild (JPEG, gleiche Größe). Es ist vor dem Video fertig und bleibt, wenn das Video nicht gelingt.

- **Aufbau:** `MoveReel` liefert zu jedem Zeitpunkt Figuren, Kamera und Schlussbild und kennt keine Texte. Vorschau und Video fragen dieselben Zeitpunkte ab und zeichnen dieselbe Szene (`TableScene`), sehen also gleich aus.
- **Tempo:** Der erste Zug kommt nach 0,45 s. Der Zeitraffer beginnt etwas ruhiger, ist in der Mitte am schnellsten und dauert rund 7 s, bei sehr langen Partien höchstens 10. Zwei Züge bremsen ab, dann folgt der Höhepunkt in 1,9 s Zeitlupe.
- **Höhepunkt:** der letzte Zug, bei Aufgabe oder abgelaufener Zeit der entscheidende Moment, falls die Partie ausgewertet ist. Der König kippt bei Matt und bei Aufgabe, wenn neben ihm Platz ist.
- **Texte:** Der Absender spricht („Ich gewinne gegen den Computer“). Namen von Online-Gegnern stehen nur auf Wunsch darin. Genauigkeit und Fehler sind bei höchstens zwei Fehlern vorgewählt.
- **Angebot:** nach Matt, Patt oder eigenem Sieg ab zehn Zügen von selbst auf dem Schlussbildschirm, sonst unter „Mehr“.

**P21 Klänge** (`SoundEffects`, abschaltbar, Standard an): Sie begleiten nur, was auch zu sehen ist. Ist das Gerät stummgeschaltet, bleibt es still, Musik läuft weiter. Die Töne des Bretts (B5) sind davon unabhängig.

| Anlass | Klang |
| --- | --- |
| Zug auf dem Bildschirm, eigener und der des Gegners | Figur auf Holz, gedämpft, in drei leicht verschiedenen Fassungen; beim Schlagen fällt die andere hörbar um, bei der Rochade setzen zwei Figuren auf |
| Aufgabe in der Besprechung selbst gelöst (C15), auch am Brett | zwei Töne auf dem Marimba |
| Sieg an diesem Gerät (`GameSession.isWonHere`), auch am Brett | kurze Fanfare |

- Mit verbundenem Brett sind Züge der Partie still, dort klingt die echte Figur. An zwei Geräten klingt nur der eigene Zug, der andere ist schon von dort zu hören. Wer Züge ansagen lässt (P17), hört den des Gegners nur als Satz.
- In der Besprechung und der vollständigen Analyse klingt, was der Nutzer selbst zieht. Blättern, Zurücknehmen und Fortsetzen sind still, ebenso Fehlversuche, Schach, Niederlage und Remis.
- Die Melodie wartet, bis die Figur steht, eine geschlagene liegt und ein angesagter Satz zu Ende ist. Im Hintergrund klingt nichts, und nichts wird nachgeholt. Nur ein Sieg am Brett meldet sich dort mit der Fanfare über die Live-Aktivität (P19).
- Die Dateien erzeugt `scripts/sounds.py`.

## 8. Oberfläche

Regeln für alle Bildschirme: [DESIGN.md](DESIGN.md). Bausteine, Bewegungen und jeder Bildschirm im Einzelnen: [UI.md](UI.md).
