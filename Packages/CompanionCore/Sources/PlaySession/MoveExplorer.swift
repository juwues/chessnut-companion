import Analysis
import ChessDomain
import EngineKit
import Observation

/// Zugwahl an einer Stelle der Partie: was Stockfish spielt, was Menschen spielen, und eigene Versuche neben der Partie.
/// Ohne Versuch zeigt er die Stellung, an der der Rundgang (`ReviewTour`) steht. Ein Versuch ändert daran nichts, er steht ganz in `trial`.
@MainActor @Observable
public final class MoveExplorer {
    /// Ein Zug, der an der Stelle des gezeigten möglich war.
    public struct Candidate: Hashable, Sendable, Identifiable {
        public let move: ChessMove
        public let wording: MoveWording
        /// Bewertung danach, aus Sicht des Nutzers. `nil`, solange gerechnet wird.
        public let score: Score?
        /// Wie wahrscheinlich ein Mensch dieser Stärke so zieht (0...1).
        public let likelihood: Double?
        public let isPlayed: Bool
        public let isShown: Bool
        public var id: ChessMove { move }
    }

    /// Einer der höchstens zwei Züge, die statt des gespielten möglich waren.
    public struct Choice: Hashable, Sendable, Identifiable {
        public enum Role: Hashable, Sendable { case best, popular, other }
        public let candidate: Candidate
        public let role: Role
        public var id: ChessMove { candidate.move }
    }

    /// Ein Versuch neben der Partie: „Was wäre, wenn?“
    public struct Trial: Equatable, Sendable {
        public enum Comparison: Equatable, Sendable { case better, similar, worse }
        /// Ab dem ersten anderen Zug: was ausprobiert ist und wie es weitergehen könnte. Nie leer.
        public let moves: [PlayedMove]
        /// Index des Zugs, der auf dem Brett zu sehen ist.
        public let current: Int
        /// Was in der Partie statt des ersten Zugs geschah. `nil` nach deren Ende.
        public let instead: PlayedMove?
        /// Gewinnchance des Nutzers in der gezeigten Stellung, 0...100. `nil`, solange gerechnet wird.
        public let winChance: Double?
        /// Dieselbe nach `instead`.
        public let playedWinChance: Double?
        /// Wie es weitergehen könnte, kommt noch.
        public let isLooking: Bool

        /// Aus Sicht des Nutzers, auch wenn der Gegner zieht. Gemessen an den Prozenten, wie sie dastehen, sonst widerspräche ihnen das Wort.
        public var comparison: Comparison? {
            guard let winChance, let playedWinChance else { return nil }
            let gain = winChance.rounded() - playedWinChance.rounded()
            return gain >= 5 ? .better : gain <= -5 ? .worse : .similar
        }
    }

    private struct Detour {
        /// Alle Züge ab der Ausgangsstellung, auch die der Partie.
        var path: [ChessMove]
        /// Rest der Variante, der der Nutzer gerade folgt. Neu gerechnet, wechselte sie ihm unter den Fingern.
        var ahead: [ChessMove]
        /// Bewertung auf dem Weg durch die Variante. Sie gilt bis zu ihrem Ende, also muss die Zahl nicht bei jedem Schritt kurz fehlen.
        var expected: Score?
    }

    /// Alles aus Sicht der Seite am Zug.
    private struct Findings {
        var lines: [EngineLine] = []
        /// Züge außerhalb von `lines`, einzeln gerechnet. `pv` beginnt mit der Antwort.
        var others: [ChessMove: EngineLine] = [:]
        var likelihoods: [ChessMove: Double]?
        /// Alle Suchen sind durch, auch wenn es kein Maia gibt.
        var isComplete = false
        var favourite: ChessMove? { likelihoods?.max { ($0.value, $1.key.uci) < ($1.value, $0.key.uci) }?.key }
    }

    private let session: ReviewSession
    private let gameMoves: [ChessMove]
    private var detour: Detour?
    /// Nach den Zügen, die zur Stellung führen.
    private var findings: [[ChessMove]: Findings] = [:]
    @ObservationIgnored private var positions: [[ChessMove]: ChessGame] = [:]

    public init(session: ReviewSession) {
        self.session = session
        gameMoves = session.game.moves.map(\.move)
    }

    // MARK: - Wo der Nutzer steht

    public var isOffGame: Bool { detour != nil }

    /// Züge bis zur gezeigten Stellung.
    public var path: [ChessMove] { detour?.path ?? Array(gameMoves.prefix(session.ply)) }

    public var position: ChessGame { position(after: path) }

    /// Dieselbe Stellung in der Zählung von `ReviewSession.position(at:_:)`.
    public var place: (ply: Int, showing: ReviewSession.Showing) {
        guard let detour else { return (session.ply, .played) }
        let shared = shared(detour.path)
        return (shared + 1, .line(Array(detour.path[shared...])))
    }

    // MARK: - Bewegen

    public func play(_ move: ChessMove) {
        guard position.isLegal(move) else { return }
        let ahead = ahead
        if ahead.first == move { go(to: path + [move], ahead: Array(ahead.dropFirst()), expected: score) } else { go(to: path + [move]) }
    }

    /// Zeigt einen anderen Zug anstelle des gespielten.
    public func show(_ move: ChessMove) {
        guard let before = crossroads, position(after: before).isLegal(move) else { return }
        go(to: before + [move])
    }

    /// Einen Schritt weiter durch die Partie, auch wenn gerade etwas ausprobiert wird.
    public func advance() { if canAdvance { session.tour.advance() } }

    /// Die Schlussstellung ist mit dem letzten Zug schon zu sehen.
    public var canAdvance: Bool { if case .move = session.tour.next { true } else { false } }

    public func stepBack() { session.tour.goBack() }

    public var canStepBack: Bool { session.tour.previous != nil }

    /// Springt zu einem Zug aus `trial`. Heraus führt nur `returnToGame()`.
    public func follow(to index: Int) {
        guard let detour else { return }
        let base = shared(detour.path), moves = detour.path[base...] + ahead
        guard index >= 0, index < moves.count else { return }
        go(to: detour.path.prefix(base) + moves.prefix(index + 1), ahead: Array(moves.dropFirst(index + 1)), expected: score)
    }

    public func returnToGame() { detour = nil }

    private func go(to path: some Collection<ChessMove>, ahead: [ChessMove] = [], expected: Score? = nil) {
        let path = Array(path)
        if shared(path) == path.count {
            // Wer die Partie nachspielt, macht keinen Umweg.
            detour = nil
            session.tour.show(ply: path.count)
        } else {
            detour = Detour(path: path, ahead: ahead, expected: expected)
        }
    }

    // MARK: - Was dazu zu sagen ist

    /// Bewertung der gezeigten Stellung aus Sicht des Nutzers.
    public var score: Score? { detour.map { candidates.first(where: \.isShown)?.score ?? $0.expected } ?? gameScore }

    /// Bewertung an der Stelle der Partie, auch wenn gerade etwas ausprobiert wird.
    private var gameScore: Score? {
        guard let moves = session.record.review?.moves else { return nil }
        return own(moves.indices.contains(session.ply - 1) ? moves[session.ply - 1].scoreAfter : moves.first?.scoreBefore)
    }

    /// Gewinnchance des Nutzers an der Stelle der Partie, 0...100.
    public var gameWinChance: Double? { gameScore.map(WinProbability.percent(for:)) }

    /// Was der Nutzer gerade ausprobiert. `nil`, solange die Partie selbst zu sehen ist.
    public var trial: Trial? {
        guard let detour else { return nil }
        let base = shared(detour.path), ahead = ahead
        var game = position(after: Array(detour.path.prefix(base)))
        let start = game.moves.count
        for move in detour.path[base...] + ahead { guard (try? game.play(move)) != nil else { break } }
        let isKnown = findings[Array(detour.path.dropLast())]?.isComplete == true
        return Trial(moves: Array(game.moves[start...]), current: detour.path.count - base - 1,
                     instead: gameMoves.indices.contains(base) ? session.game.moves[base] : nil,
                     winChance: score.map(WinProbability.percent(for:)),
                     playedWinChance: own(reviewed(after: Array(detour.path.prefix(base)))?.scoreAfter).map(WinProbability.percent(for:)),
                     isLooking: ahead.isEmpty && !isKnown && !position.isOver)
    }

    private func own(_ white: Score?) -> Score? { session.side == .white ? white : white?.negated }

    /// Züge zur Wahl, der beste zuerst. Vor dem ersten Zug leer.
    public var candidates: [Candidate] { path.last.map { candidates(after: Array(path.dropLast()), shown: $0) } ?? [] }

    /// Züge bis vor den gezeigten Zug der Partie. In der Ausgangsstellung geht es um den ersten, der noch bevorsteht.
    private var crossroads: [ChessMove]? { gameMoves.isEmpty ? nil : Array(gameMoves.prefix(max(0, session.ply - 1))) }

    /// Der gezeigte Zug der Partie mit seinen Werten, auch wenn gerade etwas ausprobiert wird. `nil` vor dem ersten Zug.
    public var played: Candidate? { session.ply > 0 ? atCrossroads.first(where: \.isPlayed) : nil }

    /// Die wichtigsten Alternativen zum gespielten Zug, die beste zuerst: der beste Zug, der häufigste, dann die nächstbesten.
    /// Der gespielte fehlt: Er steht schon darüber, und nur die anderen führen von der Partie weg.
    /// Sie gehören zur Partie und bleiben stehen, solange der Nutzer etwas ausprobiert.
    public var choices: [Choice] {
        guard let before = crossroads else { return [] }
        let every = atCrossroads, all = every.filter { !$0.isPlayed }, known = findings[before]
        let best = every.first { $0.score != nil }, favourite = known?.favourite.flatMap { move in all.first { $0.move == move } }
        var chosen: [Candidate] = []
        // Wer erst später dazukommt, verdrängte sonst einen Zug, den man schon gelesen hat.
        let rest = known?.isComplete == true ? [favourite] + all.map(Optional.some) : []
        for candidate in [all.first { $0 == best }] + rest {
            if let candidate, chosen.count < Self.choiceCount, !chosen.contains(candidate) { chosen.append(candidate) }
        }
        return all.filter(chosen.contains).map { Choice(candidate: $0, role: $0 == best ? .best : $0 == favourite ? .popular : .other) }
    }

    private var atCrossroads: [Candidate] { crossroads.map { candidates(after: $0, shown: session.ply > 0 ? gameMoves[session.ply - 1] : nil) } ?? [] }

    public static let choiceCount = 2
    /// Ob zu `choices` noch etwas dazukommen kann.
    public var isLooking: Bool { crossroads.map { findings[$0]?.isComplete != true } ?? false }

    private func candidates(after before: [ChessMove], shown: ChessMove?) -> [Candidate] {
        let position = position(after: before), known = findings[before] ?? Findings()
        let reviewed = reviewed(after: before)
        // Die zweite Suche geht manchmal knapp anders aus. Vorn bleibt der Zug, den die Auswertung und Jess den besten nennen.
        let leader = reviewed.flatMap { $0.judgement == .best ? $0.move : session.betterMove(at: before.count + 1) }

        var scores: [ChessMove: Score] = [:]
        for line in known.lines { if let move = line.firstMove { scores[move] = line.score } }
        for (move, line) in known.others { scores[move] = line.score }
        if let reviewed {
            let isWhite = reviewed.side == .white
            // Bis die eigene Suche fertig ist, genügt, was die Auswertung schon weiß.
            if let best = reviewed.bestMove, known.lines.isEmpty || best == leader && scores[best] == nil { scores[best] = isWhite ? reviewed.scoreBefore : reviewed.scoreBefore.negated }
            // Zum gespielten Zug steht überall dieselbe Zahl.
            scores[reviewed.move] = Self.own(isWhite ? reviewed.scoreAfter : reviewed.scoreAfter.negated, mates: reviewed.san.hasSuffix("#"))
        }
        // Auch seine Zahl soll keine andere übertreffen, sonst stünde neben dem besten Zug scheinbar ein besserer.
        if let leader, let best = scores[leader] {
            for (move, score) in scores where move != reviewed?.move && score.rank > best.rank { scores[move] = best }
        }
        let moves = Set(scores.keys).union([shown, known.favourite, reviewed?.move].compactMap(\.self))
        func rank(_ move: ChessMove) -> Int { move == leader ? .max : scores[move]?.rank ?? .min }
        return moves.sorted { (rank($0), $1.uci) > (rank($1), $0.uci) }.compactMap { move in
            guard let wording = MoveWording(move, in: position) else { return nil }
            let score = scores[move]
            return Candidate(move: move, wording: wording, score: position.sideToMove == session.side ? score : score?.negated,
                             likelihood: known.likelihoods.map { $0[move] ?? 0 } ?? (reviewed?.move == move ? reviewed?.humanLikelihood : nil),
                             isPlayed: reviewed?.move == move, isShown: move == shown)
        }
    }

    /// Wie es weitergehen könnte: die beste Folge nach dem gezeigten Zug.
    private var ahead: [ChessMove] {
        if let detour, !detour.ahead.isEmpty { return detour.ahead }
        let limit = 6
        if detour == nil, let next = reviewed(after: path) {
            var game = position
            return next.bestLine.prefix(limit).compactMap { san in
                guard let move = game.move(san: san), (try? game.play(move)) != nil else { return nil }
                return move
            }
        }
        guard let shown = path.last, let known = findings[Array(path.dropLast())] else { return [] }
        let replies = known.others[shown]?.pv ?? known.lines.first { $0.firstMove == shown }.map { Array($0.pv.dropFirst()) } ?? []
        return replies.prefix(limit).compactMap(ChessMove.init(uci:))
    }

    /// Rechnet nach, was zur gezeigten Stellung noch fehlt. Beim Weiterblättern bricht der Aufrufer ab.
    public func look() async {
        // In der Ausgangsstellung geht es um den ersten Zug.
        if let shown = path.last ?? gameMoves.first { await look(at: shown, after: Array(path.dropLast())) }
    }

    private func look(at shown: ChessMove, after before: [ChessMove]) async {
        guard !Task.isCancelled else { return }
        var known = findings[before] ?? Findings()
        let position = position(after: before)
        if known.lines.isEmpty {
            // Wer über den Verlauf streicht, soll nicht für jede Stellung eine Suche auslösen.
            guard (try? await Task.sleep(for: .milliseconds(250))) != nil,
                  let evaluation = try? await session.reviewer.evaluate(position, lines: 3), !Task.isCancelled else { return }
            known.lines = evaluation.lines
            findings[before] = known
        }
        if needsSearch(shown, after: before, known) {
            guard let line = await search(shown, from: position) else { return }
            known.others[shown] = line
            findings[before] = known
        }
        if known.likelihoods == nil, let likelihoods = await session.reviewer.likelihoods(in: position, elo: session.record.referenceElo) {
            guard !Task.isCancelled else { return }
            known.likelihoods = likelihoods
            findings[before] = known
        }
        if let favourite = known.favourite, reviewed(after: before)?.move != favourite, needsSearch(favourite, after: before, known),
           let line = await search(favourite, from: position) {
            known.others[favourite] = line
        }
        guard !Task.isCancelled else { return }
        known.isComplete = true
        findings[before] = known
    }

    private func needsSearch(_ move: ChessMove, after before: [ChessMove], _ known: Findings) -> Bool {
        if known.others[move] != nil || known.lines.contains(where: { $0.firstMove == move }) { return false }
        // Zur Partie kennt die Auswertung Bewertung und Fortsetzung, nur nicht, wie es nach dem letzten Zug weiterginge.
        return reviewed(after: before)?.move != move || before.count == gameMoves.count - 1
    }

    private func search(_ move: ChessMove, from position: ChessGame) async -> EngineLine? {
        var next = position
        guard let played = try? next.play(move), let reply = try? await session.reviewer.evaluate(next).best, !Task.isCancelled else { return nil }
        return EngineLine(score: Self.own(reply.score.negated, mates: played.san.hasSuffix("#")), pv: reply.pv, depth: reply.depth)
    }

    /// Nach dem Zug gezählt, fehlt beim Matt der Zug selbst. Davor gezählt, wie in `lines`, gehört er dazu.
    private static func own(_ after: Score, mates: Bool) -> Score {
        if mates { return .mate(1) }
        if case .mate(let moves) = after, moves > 0 { return .mate(moves + 1) }
        return after
    }

    private func reviewed(after path: [ChessMove]) -> ReviewedMove? {
        guard let moves = session.record.review?.moves, moves.indices.contains(path.count), shared(path) == path.count else { return nil }
        return moves[path.count]
    }

    private func shared(_ path: [ChessMove]) -> Int { zip(path, gameMoves).prefix { $0 == $1 }.count }

    private func position(after path: [ChessMove]) -> ChessGame {
        if let known = positions[path] { return known }
        // Aufgabe und Vereinbarung gehören zur Partie, nicht zur Stellung: Auch vom Ende aus lässt sich weiterprobieren.
        let game = (try? ChessGame(startFEN: session.game.startFEN, moves: path, isRefereed: session.game.isRefereed)) ?? session.game
        positions[path] = game
        return game
    }
}

private extension EngineLine {
    var firstMove: ChessMove? { pv.first.flatMap(ChessMove.init(uci:)) }
}

extension Score {
    /// Größer ist besser, ein schnelles Matt besser als ein spätes.
    fileprivate var rank: Int {
        switch self {
        case .centipawns(let value): value
        case .mate(let moves): moves > 0 ? 1_000_000 - moves : -1_000_000 - moves
        }
    }

    /// In Bauern: „+1,3“, „−0,6“, bei erzwungenem Matt die Zahl der Züge: „+M3“
    public var text: String {
        switch self {
        case .centipawns(let value):
            let tenths = Int((Double(value) / 10).rounded())
            return "\(tenths > 0 ? "+" : tenths < 0 ? "−" : "")\(abs(tenths) / 10),\(abs(tenths) % 10)"
        case .mate(let moves): return "\(moves > 0 ? "+" : "−")M\(abs(moves))"
        }
    }

    /// `person`: aus wessen Sicht bewertet wird, „dich“ oder ein Name.
    public func spokenText(for person: String) -> String {
        switch self {
        case .centipawns: text
        case .mate(let moves): "Matt in \(abs(moves)) \(moves > 0 ? "für" : "gegen") \(person)"
        }
    }
}
