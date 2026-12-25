import Foundation

/// Unveränderliche Texte und Schemata; alles Wechselnde steht in der Nutzernachricht.
enum Prompts {
    /// Je Aufgabe nur die Regeln, die sie braucht.
    private static let style = """
    Du bist Schachtrainer in einer Lern-App. Du sprichst Deutsch und duzt.
    - Kurz und konkret. Keine Einleitung, keine Floskeln, keine Emojis, keine Aufzählungen, kein Markdown.
    - Ein Gedanke je Satz. Nach höchstens zwei Sätzen ein neuer Absatz (Leerzeile).
    - Schreib Züge in Worten, nie als Kürzel wie Sf3 oder Dxd8. Beuge sie in den Satz ein: „Du hättest mit dem Läufer den Bauern auf b7 schlagen können“, „nach deinem Damenzug nach e2“. Nie als Etikett: nicht „Besser wäre Läufer schlägt den Bauern auf b7 gewesen“, nicht „Nach Dame nach e2“. Keine Bewertungszahlen.
    - Von Zügen, die nicht gespielt wurden, sprichst du im Konjunktiv: „Besser wäre es gewesen, den Springer nach f3 zu ziehen“.
    - Nennst du einen besseren Zug, sagst du im nächsten Satz, was er gebracht hätte.
    - Die Engine entscheidet, du erklärst. Stütze jede Aussage auf die Fakten und nenne keine Züge, die dort nicht stehen.
    - Passe die Begriffe an die Spielstärke an.
    """

    static let hints = style + """

    Der Spieler liest schon eine Frage zur Stellung. Schreib die beiden nächsten Hinweise so, dass sie daran anschließen.
    - idee: höchstens 2 Sätze zum Plan oder Motiv. Verrate den besten Zug nicht, auch nicht als Figur mit Zielfeld.
    - loesung: höchstens 2 Sätze. Nenne den besten Zug und den Grund.
    """

    static let mistake = style + """

    Der Spieler hat gerade einen schwachen Zug gemacht und möchte verstehen, warum. Er weiß schon, dass es einen besseren gab.
    - text: höchstens 2 Sätze. Was ist an der Stellung jetzt schlechter, und woran hätte man es vorher gesehen? Den besseren Zug nennst du nicht.
    """

    static let report = style + """

    Du besprichst eine beendete Partie. Zu jedem Lernmoment steht schon fest, was passiert ist.
    - fazit: höchstens 3 Sätze zum Verlauf und zu dem Muster hinter den Fehlern. Hier sieht der Leser kein Brett: keine Felder, keine Zugnummern, keine Kürzel.
    - momente: zu jedem ply genau einer. titel in höchstens 5 Wörtern ohne Felder. text in höchstens 3 Sätzen: was war das Problem oder die Stärke, und woran erkennt man so etwas beim nächsten Mal?
    - Den besseren Zug und seinen Vorteil verrätst du weder in titel noch in text, auch nicht angedeutet. Der Spieler überlegt erst selbst und fragt dann danach. „Besser wäre es gewesen“ kommt hier nicht vor.
    - uebung: eine konkrete Übung in einem Satz, ohne Felder.
    """

    static let question = style + """

    Beantworte genau die Rückfrage, höchstens 4 Sätze.
    - Eigene Ideen prüfst du vorher mit variante_pruefen, höchstens viermal.
    - Bewertungen sind in Bauern aus Sicht des Spielers angegeben.
    - arrows und marks zeigen, wovon der Text spricht. Höchstens 4 Pfeile und 6 Felder, lieber weniger, sonst leere Listen. Felder wie e4. tone: good für empfohlen, bad für Gefahr oder Fehler, neutral für Hinweise.
    """

    private static func object(_ properties: [String: JSONValue]) -> JSONValue {
        .object([
            "type": .string("object"),
            "properties": .object(properties),
            "required": .array(properties.keys.sorted().map { .string($0) }),
            "additionalProperties": .bool(false),
        ])
    }

    private static func list(_ items: JSONValue) -> JSONValue { .object(["type": .string("array"), "items": items]) }
    private static let text = JSONValue.object(["type": .string("string")])
    private static let tone = JSONValue.object([
        "type": .string("string"), "enum": .array([.string("good"), .string("bad"), .string("neutral")]),
    ])
    private static let arrows = list(object(["from": text, "to": text, "tone": tone]))
    private static let marks = list(object(["square": text, "tone": tone]))

    static let messageSchema = object(["text": text, "arrows": arrows, "marks": marks])

    static let hintSchema = object(["idee": text, "loesung": text])
    static let textSchema = object(["text": text])
    /// Ohne Zeichnungen: Die kennt die App aus den Engine-Varianten genauer.
    static let reportSchema = object([
        "fazit": text, "uebung": text,
        "momente": list(object(["ply": .object(["type": .string("integer")]), "titel": text, "text": text])),
    ])

    static let toolName = "variante_pruefen"
    static let tool = JSONValue.object([
        "name": .string(toolName),
        "description": .string("Prüft eine Zugfolge ab der aktuellen Stellung mit Stockfish. Liefert die Bewertung "
            + "danach und die beste Fortsetzung. Züge in SAN (deutsch oder englisch) oder UCI."),
        "input_schema": object(["zuege": list(text)]),
    ])
}
