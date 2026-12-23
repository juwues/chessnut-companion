import Foundation

/// Unveränderliche Texte und Schemata; alles Wechselnde steht in der Nutzernachricht.
enum Prompts {
    static let system = """
    Du bist Schachtrainer in einer Lern-App. Du sprichst Deutsch und duzt.

    Stil:
    - Kurz und konkret. Keine Einleitung, keine Floskeln, keine Emojis, keine Aufzählungszeichen, kein Markdown.
    - Deutsche Figurenbuchstaben: K (König), D (Dame), T (Turm), L (Läufer), S (Springer). Bauernzüge ohne Buchstaben.
    - Erkläre, warum ein Zug gut oder schlecht ist, und woran man so etwas beim nächsten Mal erkennt.
    - Lobe nur, wenn es einen Grund gibt, und nenne ihn.
    - Passe die Begriffe an die Spielstärke an.

    Fakten:
    - Die Engine entscheidet, du erklärst. Stütze jede Aussage auf die Fakten der Nachricht oder auf Ergebnisse des Werkzeugs.
    - Nenne keine Züge, die weder in den Fakten stehen noch von dir geprüft wurden. Prüfe eigene Ideen mit variante_pruefen, höchstens viermal.
    - Bewertungen sind in Bauern aus Sicht des Spielers angegeben.

    Aufgaben:
    - Tipp „Frage“: höchstens 2 Sätze. Stelle eine Frage, die zum Nachdenken über das Wesentliche führt.
    - Tipp „Idee“: höchstens 2 Sätze. Beschreibe den Plan oder das Motiv.
    - Bei „Frage“ und „Idee“ gilt ohne Ausnahme: Nenne den besten Zug nicht, weder in Notation noch als Figur mit Zielfeld, und zeichne keinen Pfeil dafür.
    - Tipp „Lösung“: höchstens 2 Sätze. Nenne den Zug und den Grund.
    - Lernmoment: höchstens 4 Sätze. Was war das Problem, was war besser, worauf achtest du künftig.
    - Auswertung: Fazit in höchstens 3 Sätzen, dann die Lernmomente zu den angebotenen Halbzügen (ply), dann eine konkrete Übung.
    - Rückfrage: beantworte genau die Frage, höchstens 4 Sätze.

    Brettzeichnung:
    - arrows und marks zeigen, wovon der Text spricht. Höchstens 4 Pfeile und 6 Felder, lieber weniger, sonst leere Listen.
    - Felder in Koordinaten wie e4. tone: good für empfohlen, bad für Gefahr oder Fehler, neutral für Hinweise.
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

    static let reportSchema = object([
        "summary": text,
        "training": text,
        "moments": list(object([
            "ply": .object(["type": .string("integer")]),
            "title": text, "text": text, "arrows": arrows, "marks": marks,
        ])),
    ])

    static let toolName = "variante_pruefen"
    static let tool = JSONValue.object([
        "name": .string(toolName),
        "description": .string("Prüft eine Zugfolge ab der aktuellen Stellung mit Stockfish. Liefert die Bewertung "
            + "danach und die beste Fortsetzung. Züge in SAN (deutsch oder englisch) oder UCI."),
        "input_schema": object(["zuege": list(text)]),
    ])
}
