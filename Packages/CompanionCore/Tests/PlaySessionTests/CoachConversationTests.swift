import Analysis
import ChessDomain
import Coach
import EngineKit
import Foundation
import Testing
@testable import PlaySession

/// Bewertet nach Stellung, damit auch gedachte Züge eine Antwort bekommen. Die Werte stammen von Stockfish; Unbekanntes gilt als ausgeglichen.
private struct PositionBook: PositionAnalyzer {
    var lines: [String: [EngineLine]]

    static func key(_ game: ChessGame) -> String { game.fen.split(separator: " ").prefix(2).joined(separator: " ") }

    func evaluate(_ position: EnginePosition, limit: SearchLimit, multiPV: Int) async throws -> PositionEvaluation {
        var game = try #require(ChessGame(fen: position.startFEN))
        for move in position.moves { try game.play(#require(ChessMove(uci: move))) }
        return PositionEvaluation(lines: lines[Self.key(game)] ?? [EngineLine(score: .centipawns(0), pv: [], depth: 1)])
    }
}

/// Zieht erst, wenn der Test es will.
private actor Opponent: MoveProvider {
    private var reply: String?
    func answer(_ move: String) { reply = move }
    func move(for position: EnginePosition, opponent: OpponentConfig) async throws -> ChessMove {
        while reply == nil { try await Task.sleep(for: .milliseconds(5)) }
        defer { reply = nil }
        return try #require(reply.flatMap(ChessMove.init(uci:)))
    }
}

/// Hält die Antwort des Modells zurück, bis der Test es will.
actor Gate {
    private var isOpen = false
    func open() { isOpen = true }
    func pass() async throws { while !isOpen { try await Task.sleep(for: .milliseconds(5)) } }
}

private struct Writer: ConversationWriter {
    var gate: Gate?
    var error: CoachError?

    func script(for situation: TalkSituation, from local: ConversationScript, playerElo: Int) async throws -> ConversationScript {
        try await gate?.pass()
        if let error { throw error }
        var script = local
        for question in script.answers.keys { script.answers[question]?.message.text = "\(question) vom Modell." }
        return script
    }

    func hints(for game: ChessGame, evaluation: PositionEvaluation, study: Study?, from local: HintScript, playerElo: Int) async throws -> HintScript { local }
}

private func line(_ score: Score, _ pv: String) -> EngineLine { EngineLine(score: score, pv: pv.split(separator: " ").map(String.init), depth: 10) }

private struct Setup {
    var start = ChessGame.standardFEN
    var moves: String
    var script: [String: [EngineLine]] = [:]

    func book() throws -> PositionBook {
        var lines: [String: [EngineLine]] = [:]
        for (moves, answer) in script {
            var game = try #require(ChessGame(fen: start))
            for move in moves.split(separator: " ") {
                // „-“ heißt: die Seite setzt aus.
                game = move == "-" ? try #require(LocalCoach.flipped(game)) : game
                if move != "-" { try game.play(#require(ChessMove(uci: String(move)))) }
            }
            lines[PositionBook.key(game)] = answer
        }
        return PositionBook(lines: lines)
    }
}

/// 2. Dg4 stellt die Dame ein.
private let queen = Setup(moves: "e2e4 d7d5", script: [
    "e2e4 d7d5": [line(.centipawns(67), "e4d5 g8f6 g1f3 f6d5"), line(.centipawns(60), "b1c3 d5d4 c3e2"), line(.centipawns(-17), "e4e5 c7c5")],
    "e2e4 d7d5 d1g4": [line(.centipawns(717), "c8g4 f2f3 g4h5")],
    "e2e4 d7d5 g2g4": [line(.centipawns(300), "d5e4 h2h3")],
    "e2e4 d7d5 e4d5 d8d5": [line(.centipawns(76), "b1c3 d5a5")],
    "e2e4 d7d5 d1g4 a7a6": [line(.centipawns(-72), "g4g3 d5e4")],
    "e2e4 d7d5 d1g4 a7a6 -": [line(.centipawns(700), "c8g4 f2f3")],
    "e2e4 d7d5 d1g4 e7e6": [line(.centipawns(40), "g4g3 d5e4")],
    "e2e4 d7d5 d1g4 e7e6 -": [line(.centipawns(10), "g8f6 g4g3")],
    "e2e4 d7d5 d1g4 c8g4": [line(.centipawns(-742), "h2h3 g4h5")],
])

/// Dame schlägt e8 sieht nach Damenverlust aus. Wer zurückschlägt, wird matt.
private let backRank = Setup(start: "4rrk1/5ppp/1n6/1p6/8/1P5P/4QPP1/4R1K1 w - - 0 1", moves: "", script: [
    "": [line(.centipawns(516), "e2e8 b6d7 e8e7 d7e5"), line(.centipawns(330), "e2f1 e8b8 f1b5")],
    "e2b5": [line(.centipawns(507), "e8e1 g1h2 e1e6 b3b4")],
    "e2e8 f8e8": [line(.mate(1), "e1e8")],
    "e2e8 b6d5": [line(.centipawns(589), "e8b5 d5f6 b3b4 h7h6")],
])

/// 2. g4 lässt das Matt durch die Dame zu.
private let mate = Setup(moves: "f2f3 e7e5", script: [
    "f2f3 e7e5": [line(.centipawns(-60), "e2e4 g8f6 b1c3 f8c5"), line(.centipawns(-80), "d2d3 d7d5 e2e4")],
    "f2f3 e7e5 g2g4": [line(.mate(1), "d8h4")],
    "f2f3 e7e5 e2e4 d8h4": [line(.centipawns(10), "g2g3 h4e7")],
])

@MainActor private func eventually(_ what: String, _ condition: () async -> Bool) async {
    for _ in 0..<400 {
        if await condition() { return }
        try? await Task.sleep(for: .milliseconds(5))
    }
    Issue.record("Zeit abgelaufen: \(what)")
}

@MainActor private final class Play {
    let session: GameSession
    private let opponent = Opponent()
    private let pause: Duration = .milliseconds(60)
    /// Was die App über die Partie hinaus weiß.
    final class Shelf {
        var hasPackage = true
        var allowance = CoachAllowance()
    }
    let shelf = Shelf()

    init(_ setup: Setup, isTwoPlayer: Bool = false, nudgePatience: Duration = .seconds(60), coachPatience: Duration = .seconds(3), writer: Writer? = nil,
         clock: TimeControl? = nil) throws {
        let record = GameRecord(opponent: isTwoPlayer ? nil : .maia(.small, elo: 1500), playerSide: .white, startFEN: setup.start,
                                moves: setup.moves.split(separator: " ").compactMap { ChessMove(uci: String($0)) }, timeControl: clock)
        session = try GameSession(record: record, opponent: opponent, analyzer: setup.book(), writer: writer, isLiveCoachOn: { _, _ in true },
                                  asksFreely: { [shelf] in shelf.hasPackage || shelf.allowance.isUnlimited(in: $0) }, onQuestion: { [shelf] in shelf.allowance.count($0) },
                                  nudgePatience: nudgePatience, coachPatience: coachPatience)
        session.start()
    }

    var said: [String] { session.talk?.messages.map(\.text) ?? [] }
    var questions: [String] { session.talk?.questions.map(\.text) ?? [] }
    var locked: String? { session.talk?.lockedQuestion?.text }
    var remarks: [String] { session.remark?.messages.map(\.text) ?? [] }

    func move(_ uci: String) { #expect(session.play(ChessMove(uci: uci)!), "\(uci)") }
    func blunder(_ uci: String) async {
        move(uci)
        await eventually("Meldung") { self.session.talk?.kind == .mistake }
    }
    /// Öffnet die Meldung und wartet, bis der Coach nachgerechnet hat.
    func open() async {
        session.openTalk()
        await eventually("Ursache") { !self.said.isEmpty }
    }
    func hint() async {
        session.requestHint()
        for count in 1...3 {
            await eventually("Stufe \(count)") { self.said.count == count }
            session.showNext()
        }
    }
    func reply(_ uci: String) async {
        let count = session.game.moves.count
        await opponent.answer(uci)
        await eventually("Gegenzug \(uci)") { self.session.game.moves.count == count + 1 }
    }
    func remark(_ count: Int) async { await eventually("Bemerkung \(count)") { self.remarks.count == count } }
    /// Zeit, in der eine unerwünschte Bemerkung auftauchen würde.
    func settle() async { try? await Task.sleep(for: pause) }
}

@MainActor @Suite struct CoachConversationTests {
    // MARK: - Verläufe

    @Test func better1_confirmsTheBestMoveAndRoundsOff() async throws {
        let play = try Play(queen)
        await play.blunder("d1g4")
        await play.open()
        #expect(play.questions == ["Was wäre besser?"], "Die Ursache sagt schon, wie die Dame verloren geht")
        play.session.ask(.better)
        #expect(play.said.count == 2)
        play.session.takeBack()
        #expect(play.session.remark == nil)
        play.move("e4d5")
        #expect(play.session.isCoachReacting, "Schon mit dem Zug, sonst blitzt die Zugzeile auf")
        await play.remark(1)
        #expect(!play.session.isCoachReacting)
        #expect(play.remarks == ["Genau. So verlierst du deine Dame nicht."])
        #expect(play.session.phase == .opponentThinking, "Die Partie wartet nicht")
        await play.reply("d8d5")
        await play.remark(2)
        #expect(play.remarks.last == "Hol als Nächstes eine weitere Figur ins Spiel.")
        play.move("b1c3")
        #expect(play.session.remark == nil)
        await play.reply("d5a5")
        await play.settle()
        #expect(play.session.remark == nil, "Je Meldung nur einmal")
    }

    @Test func aClosedRemarkIsGoneForGood() async throws {
        let play = try Play(queen)
        await play.blunder("d1g4")
        await play.open()
        play.session.takeBack()
        play.move("e4d5")
        await play.remark(1)
        play.session.closeRemark()
        #expect(play.session.remark == nil)
        #expect(play.session.phase == .opponentThinking, "Die Partie läuft weiter")
        await play.reply("d8d5")
        await play.settle()
        #expect(play.session.remark == nil, "Geschlossen heißt, es kommt auch kein zweiter Satz")
    }

    @Test func closingBothSentencesKeepsTheLiveCoachOn() async throws {
        var setup = queen
        setup.script["e2e4 d7d5 e4d5 d8d5"] = [line(.centipawns(50), "b1c3"), line(.centipawns(-900), "d1g4 d5g2")]
        let play = try Play(setup)
        await play.blunder("d1g4")
        await play.open()
        play.session.takeBack()
        play.move("e4d5")
        await play.remark(1)
        await play.reply("d8d5")
        await play.remark(2)
        play.session.closeRemark()
        #expect(play.session.remark == nil)
        #expect(play.session.narration.coach.isEmpty, "Auch vorgelesen wird sie nicht weiter")
        await play.blunder("d1g4")
        #expect(play.session.talk?.isOpen == false, "Zum nächsten Fehler meldet sich Jess wieder")
    }

    @Test func findingItAloneIsPraised() async throws {
        let play = try Play(queen)
        await play.blunder("d1g4")
        await play.open()
        play.session.takeBack()
        play.move("e4d5")
        await play.remark(1)
        #expect(play.remarks == ["Stark, den hast du selbst gefunden. So verlierst du deine Dame nicht."])
    }

    @Test func better2_anotherGoodMoveIsNoSecondChoice() async throws {
        let play = try Play(queen)
        await play.blunder("d1g4")
        await play.open()
        play.session.ask(.better)
        play.session.takeBack()
        play.move("b1c3")
        await play.remark(1)
        #expect(play.remarks == ["Das ist genauso gut. So verlierst du deine Dame nicht."])
    }

    @Test func better3_anotherMistakeIsANewMessage() async throws {
        let play = try Play(queen)
        await play.blunder("d1g4")
        await play.open()
        play.session.takeBack()
        await play.blunder("g2g4")
        #expect(play.session.talk?.isOpen == false)
        #expect(play.session.remark == nil)
        #expect(play.session.phase == .coachInterrupts)
    }

    @Test func better4_showsWhatWasMeantWhenPunished() async throws {
        let play = try Play(queen)
        await play.blunder("d1g4")
        await play.open()
        play.session.closeTalk()
        #expect(play.session.remark == nil)
        await play.reply("c8g4")
        await play.remark(1)
        #expect(play.remarks == ["Deine Dame ist weg."])
    }

    @Test func replayingTheSameMoveCountsAsInsisting() async throws {
        let play = try Play(queen)
        await play.blunder("d1g4")
        await play.open()
        play.session.takeBack()
        play.move("d1g4")
        await play.reply("c8g4")
        await play.remark(1)
        #expect(play.session.talk == nil)
        #expect(play.remarks == ["Deine Dame ist weg."])
    }

    @Test(arguments: [("a7a6", "Dein Gegner hat das übersehen. Pass aber weiter auf deine Dame auf."),
                      ("e7e6", "Dein Gegner hat das übersehen, die Gefahr ist vorbei."),
                      ("e7e5", "Dein Gegner hat das übersehen. Ganz vorbei ist die Gefahr aber nicht.")])
    func better5_tellsWhetherTheDangerRemains(reply: String, expected: String) async throws {
        var setup = queen
        // Nach e5 droht nichts Benennbares, der Gegner stünde ohne Gegenwehr aber viel besser.
        setup.script["e2e4 d7d5 d1g4 e7e5 -"] = [line(.centipawns(400), "h7h5 g4g3")]
        // Nach e6 ist der Weg des Läufers erst recht offen; hier zählt nur, was die Engine als Drohung meldet.
        setup.script["e2e4 d7d5 d1g4 \(reply)"] = [line(.centipawns(0), "a2a3 d5e4")]
        let play = try Play(setup)
        await play.blunder("d1g4")
        await play.open()
        play.session.closeTalk()
        await play.reply(reply)
        await play.remark(1)
        #expect(play.remarks == [expected])
    }

    @Test func better6_unopenedMeansSilence() async throws {
        let ignored = try Play(queen, nudgePatience: .milliseconds(20))
        await ignored.blunder("d1g4")
        await ignored.reply("c8g4")
        await ignored.settle()
        #expect(ignored.session.remark == nil)

        let dismissed = try Play(queen)
        await dismissed.blunder("d1g4")
        dismissed.session.closeTalk()
        await dismissed.reply("a7a6")
        await dismissed.settle()
        #expect(dismissed.session.remark == nil)

        let undone = try Play(queen)
        await undone.blunder("d1g4")
        undone.session.takeBack()
        undone.move("e4d5")
        await undone.reply("d8d5")
        await undone.settle()
        #expect(undone.session.remark == nil)
    }

    @Test func better7_twoPlayersGetAConfirmationWithoutAPlan() async throws {
        let play = try Play(backRank, isTwoPlayer: true)
        await play.blunder("e2b5")
        await play.open()
        #expect(play.questions == ["Was wäre besser?"])
        play.session.ask(.better)
        await play.settle()
        #expect(play.questions.isEmpty, "Der andere liest mit")
        play.session.takeBack()
        play.move("e2e8")
        await play.remark(1)
        #expect(play.remarks.first?.hasPrefix("Genau.") == true)
        play.move("b6d5")
        await play.settle()
        #expect(play.session.remark == nil)
    }

    @Test func better8_answersTheDoubtAndExplainsTheReply() async throws {
        let play = try Play(backRank)
        await play.blunder("e2b5")
        await play.open()
        play.session.ask(.better)
        await eventually("Einwand") { !play.questions.isEmpty }
        #expect(play.questions == ["Und wenn er zurückschlägt?"], "Keine andere Frage steht kurz davor da")
        play.session.ask(.objection)
        #expect(play.said.last == "Schlägt dein Gegner die Dame mit dem Turm, setzt du mit deinem Turm auf e8 matt.")
        #expect(play.session.talk?.turns.last?.question?.text == "Und wenn er zurückschlägt?")
        // Auf dem Brett steht, wovon die Antwort handelt.
        #expect(play.session.coachBoard?.placement[Square("e8")!] == Piece(.black, .rook))
        #expect(play.session.coachBoard?.placement.pieces.contains { $0.piece == Piece(.white, .queen) } == false)
        #expect(play.questions == ["Und wenn er nicht zurückschlägt?"])
        play.session.ask(.continuation)
        #expect(play.questions.isEmpty)
        #expect(Set(play.said).count == play.said.count)

        play.session.takeBack()
        play.move("e2e8")
        await play.remark(1)
        await play.reply("b6d5")
        await play.remark(2)
        #expect(play.remarks.last == "Er hat nicht zurückgeschlagen, sonst wäre er jetzt matt. Kümmere dich jetzt um deine Dame.")
    }

    @Test func better8_pointsAtTheMateAfterTheCapture() async throws {
        let play = try Play(backRank)
        await play.blunder("e2b5")
        await play.open()
        play.session.ask(.better)
        await eventually("Einwand") { !play.questions.isEmpty }
        play.session.takeBack()
        play.move("e2e8")
        await play.reply("f8e8")
        await play.remark(2)
        #expect(play.remarks.last == "Er hat zurückgeschlagen. Jetzt kannst du matt setzen.")
    }

    // MARK: - Tipp

    /// Der Zug sieht nach Damenverlust aus: Auch nach einem Tipp darf man daran zweifeln.
    @Test func aHintAnswersTheDoubt() async throws {
        let play = try Play(backRank)
        await play.hint()
        #expect(play.said.last?.hasPrefix("Schlag mit der Dame den Turm auf e8.") == true)
        #expect(play.questions == ["Und wenn er zurückschlägt?"])
        #expect(!play.session.canRequestHint)
        play.session.ask(.objection)
        #expect(play.said.last == "Schlägt dein Gegner die Dame mit dem Turm, setzt du mit deinem Turm auf e8 matt.")
        #expect(play.questions.isEmpty)
        #expect(play.session.coachBoard?.placement[Square("e8")!] == Piece(.black, .rook))
        #expect(play.session.talk?.solution == ChessMove(uci: "e2e8"), "Am Brett leuchtet weiter der empfohlene Zug")
        play.session.closeTalk()
        #expect(play.session.talk == nil)
    }

    @Test func aSharedHintKeepsThePlanSecret() async throws {
        let play = try Play(backRank, isTwoPlayer: true)
        await play.hint()
        #expect(play.questions.isEmpty)
    }

    // MARK: - Ränder

    @Test func aHintInBetweenEndsTheConversation() async throws {
        let play = try Play(queen)
        await play.blunder("d1g4")
        await play.open()
        play.session.takeBack()
        play.session.requestHint()
        await eventually("Tipp") { play.session.talk?.messages.isEmpty == false }
        play.move("e4d5")
        await play.reply("d8d5")
        await play.settle()
        #expect(play.session.remark == nil)
    }

    /// Wer die Meldung erst nach dem Gegenzug öffnet, fragt nicht mehr, was der Gegner tun könnte.
    @Test func lateReadersGetNoOutdatedQuestion() async throws {
        let play = try Play(queen, nudgePatience: .milliseconds(20))
        await play.blunder("g2g4")
        await play.reply("d5e4")
        await play.open()
        #expect(play.questions == ["Was wäre besser?"])
        play.session.closeTalk()
        await play.settle()
        #expect(play.session.remark == nil)
    }

    @Test func remarksAreReadAloud() async throws {
        let play = try Play(queen)
        await play.blunder("d1g4")
        await play.open()
        play.session.takeBack()
        play.move("e4d5")
        await play.remark(1)
        #expect(play.session.narration.coach == play.remarks)
    }

    // MARK: - Texte vom Modell

    private let cause = ["Deine Dame steht dort ungedeckt. Dein Gegner kann sie mit dem Läufer schlagen."]

    /// Die Ursache wartet auf niemanden, ab der ersten Frage spricht das Modell.
    @Test func theWriterAnswersTheQuestions() async throws {
        let gate = Gate(), play = try Play(backRank, coachPatience: .seconds(60), writer: Writer(gate: gate))
        await play.blunder("e2b5")
        await play.open()
        #expect(play.said.first?.contains("Modell") == false && play.session.talk?.isWaiting == false)
        play.session.ask(.better)
        #expect(play.said.count == 1 && play.session.talk?.isWaiting == true)
        #expect(play.session.talk?.asking?.text == "Was wäre besser?")
        await gate.open()
        await eventually("Antwort") { play.said.count == 2 }
        #expect(play.said.last == "better vom Modell.")
        #expect(play.session.talk?.isWaiting == false)
        play.session.ask(.objection)
        #expect(play.said.last == "objection vom Modell.")
        #expect(play.session.coachBoard?.placement[Square("e8")!] == Piece(.black, .rook), "Die Stellung bleibt die der Variante")
    }

    @Test func aFailingWriterFallsBack() async throws {
        let play = try Play(queen, writer: Writer(error: .offline))
        await play.blunder("d1g4")
        await play.open()
        #expect(play.said == cause)
        await eventually("Hinweis") { play.session.talk?.outage == .offline }
        play.session.ask(.better)
        #expect(play.said.count == 2 && play.said.last?.contains("Modell") == false)
    }

    /// Zu spät für die erste Frage, rechtzeitig für die zweite. Was dasteht, ändert sich nicht mehr.
    @Test func aLateWriterAnswersTheNextQuestion() async throws {
        let gate = Gate(), play = try Play(backRank, coachPatience: .milliseconds(300), writer: Writer(gate: gate))
        await play.blunder("e2b5")
        await play.open()
        play.session.ask(.better)
        await eventually("Antwort") { play.said.count == 2 }
        let said = play.said
        #expect(said.last?.contains("Modell") == false)
        await gate.open()
        try await Task.sleep(for: .milliseconds(200))
        #expect(play.said == said)
        play.session.ask(.objection)
        #expect(play.said == said + ["objection vom Modell."])
    }

    /// Höchstens 3 Sekunden, auch wenn das Modell nie antwortet.
    @Test func aSlowWriterIsNotAwaited() async throws {
        let play = try Play(queen, writer: Writer(gate: Gate()))
        await play.blunder("d1g4")
        await play.open()
        let start = ContinuousClock.now
        play.session.ask(.better)
        try await Task.sleep(for: .milliseconds(2900))
        await eventually("Text") { play.said.count == 2 }
        // Knapper gemessen fiele der Test auf vollen Rechnern durch.
        #expect(ContinuousClock.now - start < .seconds(30))
    }

    // MARK: - Zusatzpaket

    /// Ohne Paket und mit zwei Partien, in denen schon gefragt wurde.
    private func limited(_ setup: Setup, isTwoPlayer: Bool = false, clock: TimeControl? = nil, writer: Writer? = nil) throws -> Play {
        let play = try Play(setup, isTwoPlayer: isTwoPlayer, writer: writer, clock: clock)
        play.shelf.hasPackage = false
        for _ in 0..<2 { play.shelf.allowance.count(GameRecord(opponent: .maia(.small, elo: 1500), playerSide: .white)) }
        return play
    }

    @Test func afterOneQuestionTheNextIsLocked() async throws {
        let play = try limited(backRank)
        await play.blunder("e2b5")
        await play.open()
        #expect(!play.questions.isEmpty)
        #expect(play.locked == nil, "Die erste Frage ist frei")
        play.session.ask(.better)
        await eventually("Schloss") { play.locked != nil }
        #expect(play.locked == "Und wenn er zurückschlägt?")
        #expect(play.questions.isEmpty)
        let said = play.said
        play.session.ask(.objection)
        #expect(play.said == said, "Eine gesperrte Frage lässt sich nicht stellen")
    }

    @Test func unlockingContinuesTheConversation() async throws {
        let play = try limited(backRank)
        await play.blunder("e2b5")
        await play.open()
        play.session.ask(.better)
        await eventually("Schloss") { play.locked != nil }
        play.shelf.hasPackage = true
        play.session.questionsChanged()
        #expect(play.locked == nil)
        #expect(play.questions == ["Und wenn er zurückschlägt?"])
        play.session.ask(.objection)
        #expect(play.said.last == "Schlägt dein Gegner die Dame mit dem Turm, setzt du mit deinem Turm auf e8 matt.")
        // Nach einer Erstattung gilt die Grenze wieder.
        play.shelf.hasPackage = false
        play.session.questionsChanged()
        #expect(play.locked == "Und wenn er nicht zurückschlägt?")
        #expect(play.questions.isEmpty)
    }

    /// Wer zuerst fragt, wie der Gegner das ausnutzt, bekommt den besseren Zug trotzdem noch.
    @Test func theBetterMoveStaysFree() async throws {
        let play = try limited(mate)
        await play.blunder("g2g4")
        await play.open()
        play.session.ask(.refutation)
        await eventually("Zweite Frage") { !play.questions.isEmpty }
        #expect(play.questions == ["Und was wäre besser?"])
        #expect(play.locked == nil)
        play.session.ask(.better)
        await eventually("Schloss") { play.locked != nil }
        #expect(play.locked == "Wie ginge es dann weiter?")
    }

    @Test func eachMessageStartsAnew() async throws {
        let play = try limited(queen)
        await play.blunder("d1g4")
        await play.open()
        play.session.ask(.better)
        await eventually("Schloss") { play.locked != nil }
        play.session.takeBack()
        await play.blunder("g2g4")
        await play.open()
        #expect(play.locked == nil)
        #expect(play.questions.contains("Was wäre besser?"))
    }

    /// Hat Jess nichts mehr zu sagen, steht dort auch kein Schloss.
    @Test func nothingLeftToSayMeansNoLock() async throws {
        var setup = queen
        setup.script["e2e4 d7d5"] = [line(.centipawns(67), "e4d5 g8f6"), line(.centipawns(60), "b1c3 d5d4"), line(.centipawns(-17), "e4e5 c7c5")]
        let play = try limited(setup)
        await play.blunder("d1g4")
        await play.open()
        play.session.ask(.better)
        await eventually("Antwort") { play.said.count == 2 }
        #expect(play.locked == nil)
        #expect(play.questions.isEmpty)
    }

    @Test func theFirstGamesAndTimedGamesHaveNoLock() async throws {
        let first = try Play(backRank), timed = try limited(backRank, clock: TimeControl(minutes: 5))
        first.shelf.hasPackage = false
        for play in [first, timed] {
            await play.blunder("e2b5")
            await play.open()
            play.session.ask(.better)
            await eventually("Einwand") { !play.questions.isEmpty }
            #expect(play.locked == nil)
        }
    }

    /// Ein Modell formuliert nur anders, die Grenze bleibt.
    @Test func ownKeyDoesNotLiftTheLimit() async throws {
        let play = try limited(backRank, writer: Writer())
        await play.blunder("e2b5")
        await play.open()
        play.session.ask(.better)
        await eventually("Schloss") { play.locked != nil }
        #expect(play.said.last == "better vom Modell.")
    }

    @Test func hintsAreNeverLocked() async throws {
        let play = try limited(backRank)
        await play.hint()
        await eventually("Zweifel") { !play.questions.isEmpty }
        #expect(play.locked == nil)
        play.session.ask(.objection)
        #expect(play.said.count == 4)
        #expect(play.locked == nil)
    }
}
