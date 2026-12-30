---
name: Chessnut Companion
description: Ruhige, hochwertige Schach-App für das echte Brett, mit Emotionen im richtigen Moment
# Namen wie im Code. Quelle der Farben ist App/Assets.xcassets, dort immer dunkel und hell zusammen ändern.
colors:
  ground: "#17171A"
  ground-light: "#F6F4EF"
  stage: "#0D0D0F"
  stage-light: "#E8E4DA"
  surface: "#222226"
  surface-light: "#FFFFFF"
  hairline: "#34343A"
  hairline-light: "#E2DED4"
  outline: "#6E6B75"
  outline-light: "#8A857A"
  ink: "#F4F2EC"
  ink-light: "#1C1B19"
  ink-muted: "#A8A5AC"
  ink-muted-light: "#65625B"
  ink-locked: "#928F96"
  ink-locked-light: "#65625B"
  main-top: "#FFFEFA"
  main-top-light: "#45423B"
  main-bottom: "#E3DDCD"
  main-bottom-light: "#1F1D1A"
  action: "#A9D09B"
  action-light: "#35682F"
  active: "#4B7F44"
  connection: "#82B4F5"
  connection-light: "#1E62C4"
  good: "#8DB580"
  good-light: "#3B7035"
  mistake: "#E0A24C"
  mistake-light: "#8A5A0B"
  blunder: "#EB7B67"
  blunder-light: "#B23A2B"
  extra: "#CFA6E8"
  extra-light: "#74409A"
rounded:
  board: 6px
  frame: 18px
  button: 20px
  surface: 22px
  main-bar: 26px
spacing:
  xs: 4px
  sm: 8px
  md: 12px
  lg: 16px
  xl: 24px
---

# Gestaltung

Die Regeln für jeden Bildschirm, kurz genug, um sie ganz zu lesen. Zielgruppe und Charakter stehen in [PRODUCT.md](../PRODUCT.md), Bausteine, Bewegungen und Bildschirme im Einzelnen in [UI.md](UI.md).

## Overview

**Leitbild: ein gutes Holzbrett auf einem aufgeräumten Tisch.** Solide, warm, nichts wackelt, und man sieht sofort, wer am Zug ist. Im Umgang verhält sich die App wie Apples eigene Apps.

1. **Das Brett zuerst.** Das Brett, auf das man gerade schaut, bekommt den Platz. Es ist ein Gegenstand: quadratisch, gerahmt, nie beschnitten. Steht das echte auf dem Tisch, zeigt das iPhone stattdessen groß, was zu tun ist.
2. **Auf einen Blick klar.** Jeder Bildschirm hat eine Überschrift und eine Hauptaktion und sagt zuerst, worum es geht, dann, was es bedeutet, dann die Zahlen. Was iOS schon kann, sieht aus und bedient sich wie dort. Seltenes steht unter „Mehr“.
3. **Gleiches sieht überall gleich aus und tut dasselbe.** Für jedes Element gibt es einen Baustein. Wer abweicht, braucht einen Grund, der im Bildschirm liegt.
4. **Verlässlich bis ins Detail.** Nichts springt, flackert oder liegt übereinander. Jede Aktion hinterlässt eine sichtbare Spur, am Element selbst oder als kurzer Hinweis. Die App sagt ehrlich, was gerade ist, auch wenn sie sucht, rechnet oder etwas fehlt, und dann, wie es weitergeht. Was man versehentlich tut, lässt sich zurücknehmen, wo immer es geht.
5. **Gute Vorauswahl statt vieler Fragen.** Wer nichts ändert, bekommt eine gute Partie. Vorlieben stehen in den Einstellungen, im Ablauf höchstens als eine Zeile.
6. **Alltagssprache zuerst, Technik in die Details.** Vorn steht, was man ohne Vorwissen versteht. Engine, Elo und Kürzel stehen leise daneben oder am Ende.
7. **Bewegung ist wohldosiert, Emotionen haben ihren Moment.** Meist zeigt Bewegung, was zusammengehört. Schmücken darf sie sparsam, nie, nur weil es geht. Gefeiert wird, was gerade gelungen ist, und die Geste wächst mit dem Anlass.

## Colors

Warm statt kühl, dunkel und hell gleichwertig. Farbe trägt nie allein eine Bedeutung.

- **Grün** (`action`) heißt tippbar: grüne Schrift auf zarter Tönung. Kräftiges Grün (`active`) heißt eingeschaltet oder ausgewählt.
- **Die Hauptaktion** (`main-top` nach `main-bottom`) ist der stärkste Kontrast auf dem Bildschirm, sonst nichts.
- **Rot** (`blunder`) heißt Patzer oder dass etwas verloren geht. „Trennen“ und „Abmelden“ sind gewöhnliche Aktionen.
- **Blau** (`connection`) zeigt, worüber sich Geräte verbinden: WLAN, Bluetooth oder Internet. Es ist nie tippbar, das Wort steht dabei. Das Bluetooth-Zeichen behält sein eigenes Blau.
- **Bernstein** gehört den Feldern und LEDs auf dem gezeigten Brett, nie einer Schrift oder einem Zeichen. `mistake` ist allein die Einstufung „Fehler“.
- **Lila** (`extra`) gehört dem Zusatzpaket und steht nur, wo noch etwas gesperrt ist. Das Angebot dazu öffnet sich nie von selbst.
- Text hat mindestens 4,5:1 Kontrast auf Grund und Fläche, Zustände 3:1.

## Typography

SF Pro in den Textstilen von iOS, Zahlen in Tabellenziffern. Dynamic Type bis AX2: Bei sehr großer Schrift steht untereinander, was sonst nebeneinander steht, und kein Wort bricht mittendrin um. Größer als „Large Title“ ist nur, was man auf Armlänge vom Brett aus liest.

## Layout

Abstände 4, 8, 12, 16 und 24. Nähe zeigt, was zusammengehört: Zwischen zwei Gruppen ist sichtbar mehr Platz als in ihnen. Trennlinien stehen nur zwischen eigenständigen Einträgen. Alles muss auf dem iPhone 13 mini passen, Ziele sind mindestens 44 pt groß. Kopf- und Fußleiste sind durchsichtig, der Inhalt läuft darunter weich aus.

## Elevation & Depth

Flach ist der Normalfall. Tiefe haben nur Hauptaktion, Auswahl, Sprechblase und ein ausprobierter Zug, dazu das Brett im Rahmen. Knöpfe mit Systemlook stehen in der Kopfleiste, nur dort folgt ihr Glas den Einstellungen des iPhones. Was sonst über dem Inhalt schwebt, bekommt `floating(in:)`.

Gesperrt behält ein Knopf Form und Farbe, nur leise und flach. Wartet er darauf, dass etwas fertig wird, zeigt er das an sich selbst.

## Shapes

Weiche, durchgehende Rundungen. Haupt- und Nebenaktion sind Rechtecke mit runden Ecken, nur kleine Aktionen sind Pills.

## Motion & Micro-interaction

- Eine Einheit bewegt sich als Ganzes: die Seite, die Karte, das Brett. Texte, Symbole und Zahlen darin bewegen sich nicht für sich.
- Dasselbe Element darf sich verwandeln. Verschiedenes wechselt mit klarem Schnitt oder nacheinander, nie durchscheinend übereinander.
- Dauern und Kurven kommen aus `Theme.swift`, neue nur mit Grund.
- Die Gesten steigern sich: Der Coach freut sich (Vorsatz gehalten), dazu eine Vibration (Aufgabe gelöst), dazu Konfetti (Sieg, auch zu zweit an einem Gerät). Konfetti bleibt dem Sieg vorbehalten. Niederlage und Remis bleiben ruhig.
- Klänge folgen denselben Stufen: eine Figur auf Holz beim Zug, zwei Töne zur gelösten Aufgabe, die Fanfare zum Sieg. Was auf dem Tisch schon klingt, was man nur durchblättert und was misslingt, bleibt still.
- Jede Bewegung hat eine Fassung für „Bewegung reduzieren“.

## Voice & Content Strategy

Kurz, konkret, du-Form. Erst warum, dann was zu tun ist. Jede Zeile bringt etwas Neues, jede Sache hat ein Wort. Was der Nutzer auslöst, ist ein Befehl („An Computer übergeben“), was die App tut, ein Zustand („Brett wird gesucht“). Der Coach heißt Jess: einmal vorgestellt („Jess, dein Coach“), danach nur mit Namen, nie mit „er“ oder „sie“. Jess spricht in ganzen Sätzen, nennt zu jedem besseren Zug den Grund und erscheint nur, wo es etwas zu sagen gibt. Knöpfe, die ein Gespräch mit Jess öffnen, tragen das Gesicht von Jess.

## Components

Erst in der Galerie nachsehen (`-demo -galerie`), dann bauen. Welcher Baustein wofür da ist, steht in [UI.md](UI.md#bausteine).

Das App-Icon ist `App/AppIcon.icon`, erzeugt von `scripts/app-icon.py` (Skill `app-icon`): flache Ebenen als SVG, je eine für hell, dunkel und getönt. Glanz und Schatten macht iOS.

## Do's and Don'ts

**Do**

- Vor dem Pull-Request jeden geänderten Bildschirm hell, dunkel, mit sehr großer Schrift und auf dem kleinsten iPhone ansehen.
- Auch den leeren, den wartenden und den gestörten Zustand gestalten.
- VoiceOver beschriften, auch jedes Feld des Bretts.

**Don't**

- Belohnungspunkte, Serien, Abzeichen oder anderes, was zum Wiederkommen drängt.
- Verläufe in Lila und Blau, Funkel-Symbole, Emojis, „KI-gestützt“, Marketingtexte, erfundene Kennzahlen.
- Karten in Karten, farbige Kanten links, Großbuchstaben-Labels über Überschriften.
- Mittelpunkte als Trenner. Es steht ein Komma oder ein Halbgeviertstrich.
- `glassEffect` und `.glass`: iOS 27 stürzt damit beim Seitenwechsel gelegentlich ab (#138).
- `.bordered` und `.tint(Color.ink)` an Schaltern und Reglern, sie verlieren den Kontrast.
