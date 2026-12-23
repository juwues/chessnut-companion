#if DEBUG
import Analysis
import BoardLink
import ChessDomain
import Coach
import EngineKit
import Foundation
import PlaySession

/// Startet die App mit simuliertem Brett und Beispielpartien, für UI-Tests und die Arbeit im Simulator.
/// Die Engines sind echt, nur Brett und Coach sind Attrappen.
///
/// Startargumente: `-demo`, optional `-hell`, `-einfuehrung`, `-galerie` und `-boardMoves e2e4,g1f3` für Züge, die „von Hand“ auf dem Brett geschehen.
@MainActor
struct Demo {
    var boardMoves: [ChessMove]
    var isLight = false
    var showsIntro = false

    /// `-galerie` zeigt statt der App alle gemeinsamen Komponenten.
    static let showsGallery = ProcessInfo.processInfo.arguments.contains("-galerie")

    static func fromLaunchArguments(_ arguments: [String] = ProcessInfo.processInfo.arguments) -> Demo? {
        guard arguments.contains("-demo") else { return nil }
        let list = arguments.firstIndex(of: "-boardMoves").flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
        return Demo(boardMoves: (list ?? "").split(separator: ",").compactMap { ChessMove(uci: String($0)) }, isLight: arguments.contains("-hell"),
                    showsIntro: arguments.contains("-einfuehrung"))
    }

    func makeModel() -> AppModel {
        let defaults = UserDefaults(suiteName: "demo") ?? .standard
        defaults.removePersistentDomain(forName: "demo")
        let settings = AppSettings(defaults: defaults)
        settings.remembersBoard = !boardMoves.isEmpty
        settings.hasSeenIntro = !showsIntro
        if isLight { settings.appearance = .light }
        let board = SimulatedBoard()
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let model = AppModel(settings: settings, board: board, directory: folder, coach: DemoCoach())
        model.seed(Self.records)
        model.onGameStart = { [boardMoves] in
            Task {
                for move in boardMoves {
                    try await Task.sleep(for: .seconds(1.5))
                    board.move(from: move.from, to: move.to)
                }
            }
        }
        return model
    }

    /// Morphy gegen Herzog Karl und Graf Isouard, Paris 1858. Der Nutzer spielt hier Schwarz.
    static let operaGame = """
        e2e4 e7e5 g1f3 d7d6 d2d4 c8g4 d4e5 g4f3 d1f3 d6e5 f1c4 g8f6 f3b3 d8e7 b1c3 c7c6 c1g5 b7b5 c3b5 c6b5 c4b5 b8d7 \
        e1c1 a8d8 d1d7 d8d7 h1d1 e7e6 b5d7 f6d7 b3b8 d7b8 d1d8
        """.split(separator: " ").compactMap { ChessMove(uci: String($0)) }

    static var records: [GameRecord] {
        let day = 86_400.0
        // Fester Tag, damit Screenshots vergleichbar bleiben.
        let base = Date(timeIntervalSince1970: 1_797_600_000)
        let scholar = "e2e4 e7e5 f1c4 b8c6 d1h5 g8f6 h5f7".split(separator: " ").compactMap { ChessMove(uci: String($0)) }
        return [
            GameRecord(startedAt: base, opponent: .maia(.small, elo: 1500), playerSide: .black, moves: operaGame, outcome: .win(.white, .checkmate)),
            GameRecord(startedAt: base - 2 * day, opponent: .maia(.small, elo: 1100), playerSide: .white, moves: scholar, outcome: .win(.white, .checkmate)),
            GameRecord(startedAt: base - 20 * day, opponent: .stockfish(elo: 1600), playerSide: .white,
                       moves: Array(operaGame.prefix(18)), outcome: .win(.black, .resignation)),
        ]
    }
}

private struct DemoCoach: ChessCoach {
    private func arrow(_ uci: String, _ tone: BoardAnnotation.Tone) -> [BoardAnnotation.Arrow] {
        ChessMove(uci: uci).map { [.init(from: $0.from, to: $0.to, tone: tone)] } ?? []
    }

    func hint(for game: ChessGame, player: Side, playerElo: Int, level: HintLevel) async throws -> CoachMessage {
        switch level {
        case .question: CoachMessage(text: "Welche deiner Leichtfiguren steht noch auf ihrem Ausgangsfeld und könnte das Zentrum mit angreifen?")
        case .idea: CoachMessage(text: "Entwickle am Königsflügel. Dann kannst du bald rochieren.",
                                 annotation: BoardAnnotation(marks: ["e4", "d4"].compactMap(Square.init).map { .init(square: $0, tone: .neutral) }))
        case .solution: CoachMessage(text: "Sf3 greift das Zentrum an und macht den Weg zur kurzen Rochade frei.",
                                     annotation: BoardAnnotation(arrows: arrow("g1f3", .good)))
        }
    }

    func report(for game: ChessGame, review: GameReview, player: Side, playerElo: Int) async throws -> CoachReport {
        CoachReport(
            summary: "Du hast in der Eröffnung Zeit mit Läufer und Dame verloren, während Weiß jede Figur ins Spiel brachte. Entschieden wurde die Partie, als du b5 gespielt hast und dein König in der Mitte stand.",
            moments: [
                CoachMoment(ply: 5, title: "Läufer zu früh gefesselt", message: CoachMessage(
                    text: "Nach Lg4 schlägt Weiß auf e5, und du musst den Läufer für den Springer geben. Damit hilfst du Weiß bei der Entwicklung.",
                    annotation: BoardAnnotation(arrows: arrow("d4e5", .bad)))),
                CoachMoment(ply: 17, title: "b5 öffnet deinen König", message: CoachMessage(
                    text: "Der Bauer sollte den Läufer vertreiben. Weiß opfert den Springer auf b5, und alle Linien zu deinem König gehen auf.",
                    annotation: BoardAnnotation(arrows: arrow("c3b5", .bad) + arrow("c4b5", .bad), marks: Square("e8").map { [.init(square: $0, tone: .bad)] } ?? []))),
            ],
            training: "Spiel fünf Partien, in denen du bis Zug 8 rochierst und keine Figur zweimal ziehst.")
    }

    func answer(_ question: String, about game: ChessGame, player: Side, playerElo: Int, history: [CoachExchange]) async throws -> CoachMessage {
        CoachMessage(text: "Dein König steht noch auf e8, und die d-Linie gehört Weiß. Deshalb zählt hier jeder Entwicklungszug mehr als ein Bauer.",
                     annotation: BoardAnnotation(marks: Square("e8").map { [.init(square: $0, tone: .bad)] } ?? []))
    }
}
#endif
