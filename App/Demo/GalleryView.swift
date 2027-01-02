#if DEBUG
import ChessDomain
import PlaySession
import SwiftUI

/// Alle gemeinsamen Komponenten auf einen Blick, für Screenshots und Kontrastprüfung.
struct GalleryView: View {
    @State private var isOn = true
    @State private var isOff = false
    @State private var choice = "Highlights"
    @State private var tile = 0
    @State private var strength = 0.5
    @State private var engine = "Maia 3"
    @State private var mood = CoachMood.calm

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack { ForEach(CoachMood.allCases, id: \.self) { CoachFigure(size: 56, mood: $0) } }
                HStack(spacing: 16) {
                    CoachFigure(size: 104, mood: mood)
                    CoachFigure(mood: mood)
                    Button("Nächste Miene") { mood = CoachMood.allCases[((CoachMood.allCases.firstIndex(of: mood) ?? 0) + 1) % CoachMood.allCases.count] }
                        .buttonStyle(.compact)
                }
                CoachBubble(mood: .concerned) {
                    Text("Dein Springer steht jetzt ungedeckt.")
                    Button("Mehr dazu") {}.buttonStyle(.compact)
                }
                CoachBubble(title: "Zum Wegräumen", dismiss: DismissButton {}) { Text("Das X bleibt oben rechts.") }
                CoachBubble(style: .summary, mood: .pleased, title: "Gut gesehen") {
                    Text("Du hast den Läufer zurückgeholt und stehst wieder gleichauf. Danach lohnt es sich, den König in Sicherheit zu bringen.")
                }
                VStack(spacing: 12) {
                    UserBubble(text: "Was wäre besser gewesen?")
                    CoachBubble {
                        CoachParagraphs("Besser wäre es gewesen, mit dem Läufer den Bauern auf b7 zu schlagen.\n\nDamit hättest du den Turm auf a8 angegriffen. Kurz darauf hättest du ihn gewonnen.")
                    }
                    MoveSwitch {}
                    VStack(alignment: .trailing, spacing: 8) {
                        SuggestionPill(text: "Und was wäre besser?") {}
                        SuggestionPill(text: "Wie ginge es dann weiter?", isLocked: true) {}
                    }
                    .onUserSide()
                    CoachBubble(mood: .thinking, isTyping: true) { TypingIndicator() }
                }
                ForEach(Self.moves, id: \.self) { MoveLabel($0, detail: "Zug 14") }
                // Auf einer Fläche muss der Spalt zwischen den Figuren deren Farbe zeigen.
                VStack(alignment: .leading, spacing: 16) { ForEach(Self.moves, id: \.self) { MoveLabel($0) } }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .panel()
                ForEach(Side.allCases, id: \.self) { CapturedPieces(placement: Self.endgame, by: $0) }
                VStack(spacing: 8) {
                    Button("Hauptaktion") {}.buttonStyle(.primary)
                    Button {} label: { JessLabel("Mit dem Coach besprechen") }.buttonStyle(.primary)
                    Button("Freischalten") {}.buttonStyle(.unlock)
                    Button("Hauptaktion gesperrt") {}.buttonStyle(.primary).disabled(true)
                    Button("Hauptaktion wartet") {}.buttonStyle(.primary).waiting(true)
                    Button("Hauptaktion zu 45 % fertig") {}.buttonStyle(.primary).waiting(true, progress: 0.45)
                    Button("Freischalten wartet") {}.buttonStyle(.unlock).waiting(true)
                    Button("Nebenaktion") {}.buttonStyle(.secondary)
                    Button("Nebenaktion gesperrt") {}.buttonStyle(.secondary).disabled(true)
                    Button("Nebenaktion wartet") {}.buttonStyle(.secondary).waiting(true)
                    HStack {
                        Button("Klein") {}.buttonStyle(.compact)
                        Button("Leise") {}.buttonStyle(.quiet)
                    }
                    HStack {
                        ForEach([nil, 0, 0.4] as [Double?], id: \.self) { DownloadButton(name: "Beispiel", progress: $0) {} cancel: {} }
                    }
                    HStack {
                        Button("Gesperrt") {}.buttonStyle(.compact).disabled(true)
                        Button("Wartet") {}.buttonStyle(.compact).waiting(true)
                        Button("Gesperrt") {}.buttonStyle(.quiet).disabled(true)
                    }
                    MainBar(piece: Piece(.white, .knight), title: "Startbalken gesperrt", subtitle: "Mit einem Satz dazu") {}.disabled(true)
                    MainBar(piece: Piece(.white, .knight), title: "Startbalken wartet", subtitle: "Mit einem Satz dazu") {}.waiting(true)
                    Button("Hauptaktion, niedriger") {}.buttonStyle(.primary).controlSize(.small)
                    JessRow(text: "Das hilft dir: Dein Vorsprung wird noch größer.") {}
                    JessRow(text: "Das nimmt Raum im Zentrum.")
                }
                VStack(spacing: 12) {
                    Toggle("Schalter an", isOn: $isOn)
                    Toggle("Schalter aus", isOn: $isOff)
                    Slider(value: $strength).tint(Color.active)
                    SegmentedChoice(options: ["Highlights", "Jeder Zug"], selection: $choice) { $0 }
                    HStack(spacing: 8) {
                        ForEach(0..<3) { index in
                            ChoiceTile(isSelected: tile == index) { tile = index } content: {
                                Text("Kachel").font(.subheadline.weight(.medium)).frame(maxWidth: .infinity, minHeight: 48)
                            }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    ForEach([.good, .weak, .away, .lost] as [NearbyPlay.Contact], id: \.self) { ConnectedLabel($0) }
                }
                .font(.footnote)
                .foregroundStyle(Color.inkMuted)
                EmptyNotice("Spiel eine Partie, danach sehen wir sie uns gemeinsam an.") { Button("Hauptaktion") {}.buttonStyle(.primary) }
                NoticeLabel(notice: .liveCoach(true)).frame(maxWidth: .infinity)
                InvitationLabel(name: "anna_b", title: "anna_b fordert dich heraus", detail: "15 Min. + 10 Sek., ungewertet")
                if let game = ChessGame(fen: "4r1k1/8/8/8/8/8/4N3/4K3 w - - 0 1"), let from = Square("e2"), let refusal = MoveRefusal(from: from, to: nil, in: game) {
                    NoticeLabel(notice: .refusal(refusal)).frame(maxWidth: .infinity)
                }
                ResolutionBubble(advice: "Schau vor jedem Zug kurz nach, welche Schachs dein Gegner geben kann.")
                VStack(alignment: .leading, spacing: 14) {
                    FeatureRow("Fähigkeit mit LED", "Ein Satz dazu, der auch über zwei Zeilen gehen darf.") { FieldMark() }
                    FeatureRow("Fähigkeit mit Zeichen", "Ein Satz dazu.", note: "Optional", symbol: "timer")
                    FeatureRow("Fähigkeit mit Figur", "Ein Satz dazu.") { PieceTile(piece: Piece(.white, .knight), size: 44) }
                }
                OptionList {
                    ChoiceRow(title: "Zeile mit Menü", options: ["Maia 3", "Stockfish"], selection: $engine) { $0 }
                    ToggleRow(title: "Zeile mit Schalter", detail: "Mit kurzer Erklärung", isOn: $isOn)
                }
                ForEach(Self.live, id: \.title) { game in
                    LiveGameView(game: game, isTimeUp: game.title == "Uhr").overlay { RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color.hairline) }
                }
                HStack(spacing: 8) {
                    PersonTile(name: "anna_b", isSelected: true) {} face: { Text("A") }
                    PersonTile(name: "Zufall") {} face: { Image(systemName: "shuffle") }
                }
                HStack(spacing: 16) {
                    Text("Gut").foregroundStyle(Color.good)
                    Text("Fehler").foregroundStyle(Color.mistake)
                    Text("Patzer").foregroundStyle(Color.blunder)
                    Text("Leise").foregroundStyle(Color.inkMuted)
                    Image(systemName: "wifi").foregroundStyle(Color.connection)
                }
                .font(.body.weight(.medium))
                VStack(spacing: 0) {
                    let records = Demo.eachKind
                    ForEach(records) { record in
                        GameRow(record: record)
                        if record.id != records.last?.id { GameDivider() }
                    }
                }
                .panel()
            }
            .padding(16)
        }
        .screen()
    }

    /// Die Live-Aktivität, wie sie auf dem Sperrbildschirm liegt.
    private static let live: [LiveGame] = {
        func players(_ own: LiveGame.Time, _ other: LiveGame.Time) -> [LiveGame.Player] {
            [.init(side: .white, name: "Du", time: own), .init(side: .black, name: "Gegner", time: other)]
        }
        return [
            LiveGame(title: "Springer g8 nach f6", detail: "Zieh ihn nach, die Felder leuchten.", piece: Piece(.black, .knight),
                     players: players(.down(until: .now + 583), .stopped("9:12"))),
            LiveGame(title: "Gegner wartet kurz", detail: "Dein Springer auf f3 steht jetzt ungedeckt, dein Gegner kann ihn schlagen.", piece: Piece(.white, .knight),
                     players: players(.stopped("1:02:05"), .stopped("48:31")), isFromCoach: true),
            LiveGame(title: "Uhr", detail: nil, piece: nil, players: players(.down(until: .now), .stopped("0:42"))),
        ]
    }()

    private static let endgame = Placement(fen: "4k3/ppp5/2n5/8/8/8/PPPP4/R3K3") ?? .start

    private static let moves: [MoveWording] = [
        ("e5g4", "4k3/8/8/4n3/6Q1/8/8/4K3 b - - 0 1"),
        ("c3b5", "rn2kb1r/p3qppp/2p2n2/1p2p1B1/2B1P3/1QN5/PPP2PPP/R3K2R w KQkq - 0 10"),
        ("e1g1", "4k3/8/8/8/8/8/8/4K2R w K - 0 1"),
        ("d1d8", "1n2kb1r/p4ppp/4q3/4p1B1/4P3/8/PPP2PPP/2KR4 w k - 0 17"),
    ].compactMap { uci, fen in ChessMove(uci: uci).flatMap { MoveWording($0, fen: fen) } }
}
#endif
