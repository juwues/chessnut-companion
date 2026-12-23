# Gestaltung

Vorbild ist WhitePawn: dunkle, ruhige Fläche, das Brett ist der Held, eine einzige helle Hauptaktion am unteren Rand. Wir übernehmen das Prinzip, nicht die Figuren oder Illustrationen.

## Grundsätze

1. **Das Brett zuerst.** Volle Breite, nichts liegt darüber. Alles andere ordnet sich darunter ein.
2. **Eine Hauptaktion je Bildschirm**, als heller Balken mit Gegner und Startsymbol.
3. **LED ist die Signalfarbe.** Bernstein markiert ausschließlich, was am echten Brett leuchtet oder den Nutzer zum Handeln auffordert.
4. **Text wie von einem Menschen.** Kurz, konkret, du-Form. „Dein Zug“, nicht „Du bist jetzt an der Reihe!“.

## Nicht erlaubt

Verläufe in Lila/Blau, Funkel-Symbole, Emojis, Glassmorphism-Karten in Karten, Rahmen mit farbiger Kante links, Großbuchstaben-Labels über jeder Überschrift, erfundene Kennzahlen, Marketingtexte in der App, „KI-gestützt“.

## Werte

| Rolle | Dunkel | Hell |
| --- | --- | --- |
| Grund | `#17171A` | `#F6F4EF` |
| Fläche | `#222226` | `#FFFFFF` |
| Text | `#F4F2EC` | `#1C1B19` |
| Text leise | `#9B989F` | `#6C6962` |
| Hauptaktion | `#F4F2EC` auf dunkel | `#1C1B19` auf hell |
| LED | `#FFB23E` | `#D98200` |
| Feld hell / dunkel | `#E9E4D4` / `#7A9270` | gleich |
| Gut / Fehler / Patzer | `#8DB580` / `#E0A24C` / `#D9634F` | gleich |

Schrift: SF Pro, Zahlen in Tabellenziffern. Abstände 4/8/12/16/24. Ecken 14 bei Flächen, 8 bei kleinen Elementen, das Brett 6. Dynamic Type bis AX2, VoiceOver-Beschriftung für jedes Feld, Mindestziel 44 pt.

## Bildschirme

- **Start:** Brettstatus oben (Name, Akku oder „Brett verbinden“), Brettbild mit letzter Stellung, Hauptaktion „Weiterspielen“ bzw. „Gegen Maia 1500 spielen“, darunter letzte Partien.
- **Neue Partie:** Umschalter Maia/Stockfish, Stärke als großer Wert mit Regler, Modellwahl bei Maia, Farbe (Weiß, Zufall, Schwarz), Hauptaktion.
- **Partie:** Gegnerzeile, Brett, Spielerzeile, Statuszeile, Zugliste, Werkzeugleiste (Zurücknehmen, Tipp, Brett drehen, Mehr).
- **Auswertung:** Verlauf der Gewinnwahrscheinlichkeit, Brett mit Pfeilen, Zugliste mit Einstufung, Coach-Momente, Rückfrage.
- **Partien:** Liste, nach Monat.
- **Einstellungen:** Brett, Engines (Modelle laden), Lichess, Coach, Darstellung, Lizenzen.
