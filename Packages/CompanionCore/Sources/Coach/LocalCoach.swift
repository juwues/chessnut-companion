import Analysis
import ChessDomain
import EngineKit

/// Coach-Texte ohne LLM: aus Engine-Varianten erkannte Motive, in Worte gefasst.
/// Sagt nur, was die Varianten belegen. `isConcrete` meldet, ob ein LLM noch etwas beitragen könnte.
public enum LocalCoach {
    static let plainReason = "So stehst du am besten."

    // MARK: - Tipp

    public static func hints(for game: ChessGame, evaluation: PositionEvaluation) -> (set: HintSet, isConcrete: Bool) {
        let line = evaluation.best?.pv.compactMap(ChessMove.init(uci:)) ?? []
        guard let position = ChessGame(fen: game.fen), let best = line.first, let piece = position.placement[best.from],
              let phrase = MovePhrase(best, in: position) else {
            let message = CoachMessage(text: "Welche deiner Figuren steht am schlechtesten, und wo wäre sie besser?")
            return (HintSet(question: message, idea: message, solution: message), false)
        }
        let score = evaluation.best?.score ?? .centipawns(0)
        let board = position.placement, me = position.sideToMove, voice = Voice(isPlayer: true)
        var purpose = Purpose.find(line, score: score, in: position)
        if case .mate = purpose {} else if let last = game.lastMove, last.isCapture, last.move.to == best.to { purpose = .recapture }

        let question: String, idea: String
        var marks: [Square] = []
        switch purpose {
        case .mate(let count):
            question = "Schau dir den gegnerischen König an. Hat er noch ein sicheres Feld?"
            idea = count == 1 ? "Ein einziger Zug setzt hier matt." : "Hier ist ein Matt in \(count) Zügen möglich. Fang mit den Zügen an, die ihm keine Wahl lassen."
            marks = king(me.opposite, board)
        case .tactic(.wins(let victim, let square, true)):
            let isFree = Attacks.attackers(of: square, by: me.opposite, in: board).isEmpty
            question = isFree ? "Hat dein Gegner alle Figuren gedeckt?" : "Welcher Tausch lohnt sich hier für dich?"
            idea = isFree ? "\(German.capitalized(German.the(victim, .nominative))) deines Gegners ist ungedeckt."
                : "Nimm \(German.the(victim, .accusative)) deines Gegners ins Visier. Du gibst dafür weniger her, als du bekommst."
            marks = [square]
        case .tactic(.wins(let victim, _, false)):
            question = "Kannst du deinen Gegner zu etwas zwingen?"
            idea = "Mit den richtigen Zügen gewinnst du \(German.own("ein", victim, .accusative)). Der erste Zug schlägt noch nichts Entscheidendes."
        case .tactic(.fork(let kind, let targets, _)):
            question = "Kann eine deiner Figuren zwei Ziele auf einmal angreifen?"
            idea = "\(German.capitalized(German.own("dein", kind, .nominative))) kann \(names(targets, board)) gleichzeitig angreifen."
            marks = targets
        case .tactic(.promotes):
            question = "Wie weit ist dein vorderster Bauer?"
            idea = "Einer deiner Bauern ist kaum noch aufzuhalten."
        case .recapture:
            question = "Dein Gegner hat gerade geschlagen. Was ist deine beste Antwort darauf?"
            idea = "Schlag zurück. Überleg nur, mit welcher Figur."
        case .castles:
            question = "Wie sicher steht dein König?"
            idea = "Bring deinen König aus der Mitte, bevor es dort eng wird."
            marks = king(me, board)
        case .rescues(let kind), .guards(let kind):
            question = "Eine deiner Figuren ist in Gefahr. Siehst du, welche?"
            let target = Attacks.endangered(me, in: board).first
            idea = "Dein Gegner greift \(German.own("dein", kind, .accusative)) an. Kümmere dich zuerst darum."
            marks = target.map { [$0] } ?? []
        case .develops:
            // In den ersten Zügen stehen fast alle dort, und noch keine hat gezogen.
            let home = me == .white ? 0 : 7
            let waiting = board.pieces.filter { [Piece(me, .knight), Piece(me, .bishop)].contains($0.piece) && $0.square.rank == home }
            question = waiting.count == 4 ? "Welche deiner Figuren soll als Erste ins Spiel kommen?"
                : "Welche deiner Figuren steht noch auf ihrem Ausgangsfeld?"
            idea = waiting.count == 4 ? "Springer und Läufer bewirken auf ihrem Ausgangsfeld noch wenig. Hol einen davon ins Spiel."
                : "Hol eine weitere Figur ins Spiel, statt mit denselben noch einmal zu ziehen."
        case .escapesCheck:
            question = "Du stehst im Schach. Ausweichen, dazwischenstellen oder schlagen, was passt am besten?"
            idea = piece.kind == .king ? "Hier ist es am besten, mit dem König selbst zu ziehen."
                : "Dein König kann bleiben. Eine andere Figur löst das Problem."
        case .center:
            question = "Wer beherrscht gerade die Mitte des Bretts?"
            idea = "Ein Bauernzug verschafft dir mehr Platz."
        case .trade:
            question = "Gibt es einen Abtausch, der dir hilft?"
            idea = "Tausch eine Figur deines Gegners ab, die ihm nützt."
        case .freePawn, .pawnTension:
            question = "Wo stehen sich gerade Bauern und Figuren direkt gegenüber?"
            idea = "Hier lohnt sich ein Schlagzug gegen einen Bauern."
        default:
            question = "Was hat der letzte Zug deines Gegners verändert, und welche deiner Figuren könnte mehr leisten?"
            idea = piece.kind == .king ? "Dein König steht noch nicht ideal. Such ihm ein besseres Feld."
                : piece.kind == .pawn ? "Diesmal bringt dich ein Bauernzug weiter."
                : "\(German.capitalized(German.own("dein", piece.kind, .nominative))) kann mehr. Such \(German.pronoun(piece.kind, .dative)) eine bessere Aufgabe."
        }

        let reason = purpose.map { " " + Purpose.sentence($0, voice) } ?? " " + plainReason
        return (HintSet(
            question: CoachMessage(text: question),
            idea: CoachMessage(text: idea, annotation: BoardAnnotation(marks: marks.map { .init(square: $0, tone: .neutral) })),
            solution: CoachMessage(text: "\(phrase.imperative).\(reason)", annotation: arrow(best, .good))
        ), Purpose.isConcrete(purpose))
    }

    // MARK: - Schwacher Zug

    public struct MistakeTalk: Sendable, Equatable {
        /// Ein kurzer Satz, den man auch übergehen kann.
        public var teaser: String
        /// Was am Zug schwach war. Die Zeichnung passt zur Stellung nach dem Zug.
        public var problem: CoachMessage
        /// Was besser gewesen wäre. Die Zeichnung passt zur Stellung vor dem Zug.
        public var better: CoachMessage
        public var isConcrete: Bool
        /// Antwort auf „Und wenn er zurückschlägt?“. `nil`, wenn sich die Frage nicht stellt oder niemand nachgerechnet hat.
        public var objection: CoachMessage?
        /// Die Ursache nennt nicht, wie der Gegner den Zug ausnutzt. Danach darf man fragen.
        var leavesWayOpen = false
        /// Worum es in der Ursache ging. Darauf kommt die Bestätigung des nächsten Zugs zurück.
        var stake: Stake?
    }

    /// Was am schwachen Zug hing.
    enum Stake: Sendable, Equatable {
        case mate, promotion
        /// Eigene Figur, die verloren ginge, mit ihrem Feld vor dem Zug.
        case loss(of: Square)
        /// Figur des Gegners, die zu haben war.
        case chance(on: Square)
        /// Dort war das Schlagen richtig, nur mit einer anderen Figur.
        case taker(on: Square)
        /// Eigene Figur, die der bessere Zug gedeckt hätte.
        case cover(Square)
    }

    /// Womit der Gegner den Zug bestraft. Was der Nutzer stattdessen verpasst, steht hier nicht, das verriete den besseren Zug.
    static func threat(_ facts: MoveFacts, _ voice: Voice) -> CoachMessage? {
        let found = problem(facts, voice)
        switch found.lapse {
        case .allowsMate, .losesPiece, .allowsFork, .allowsPromotion: return CoachMessage(text: found.text, annotation: found.annotation)
        case .missesMate, .missesPiece, .unclear: return nil
        }
    }

    static func better(_ facts: MoveFacts, _ voice: Voice) -> CoachMessage {
        guard let best = facts.best.first, best != facts.move, let phrase = MovePhrase(best, in: facts.before, voice) else {
            return CoachMessage(text: "Einen besseren Zug gab es hier nicht.")
        }
        let statement = phrase.better(voice, variant: MovePhrase.variant(best, of: MovePhrase.betterVariants))
        return CoachMessage(text: CoachText.join([statement, reason(facts, voice)]), annotation: arrow(best, .good))
    }

    static let smallDifference = "Der Unterschied ist klein und zeigt sich erst einige Züge später."

    /// Das wievielte Highlight ein Zug ist. Danach wechseln die Sätze ab, die nichts Eigenes über den Zug sagen:
    /// Zwei Highlights hintereinander klingen so nie gleich, und beim Zurückblättern steht wieder derselbe Satz da.
    static func turn(of ply: Int, in review: GameReview, for side: Side) -> Int {
        review.highlights(for: side).firstIndex { $0.ply == ply } ?? 0
    }

    static func pick(_ sentences: [String], _ turn: Int) -> String { sentences[turn % sentences.count] }

    /// Warum der beste Zug mehr gebracht hätte. Ohne belegbaren Grund steht hier die Folge, nichts Erfundenes.
    static func reason(_ facts: MoveFacts, _ voice: Voice) -> String {
        let reasons = Purpose.advantages(facts, voice)
        guard let best = facts.best.first, !reasons.isEmpty else {
            let before = Int(facts.winBefore.rounded()), after = Int(facts.winAfter.rounded())
            guard before - after >= 3 else { return smallDifference }
            let whose = voice.isPlayer ? "Deine Gewinnchance" : "Seine Gewinnchance"
            return "Der Vorteil zeigt sich erst einige Züge später. \(whose) wäre bei \(before) % geblieben, jetzt sind es \(after) %."
        }
        let variant = MovePhrase.variant(best, of: 2)
        return reasons.enumerated().map { Purpose.missed($1, voice, variant: variant, after: $0 > 0 ? reasons[$0 - 1] : nil) }.joined(separator: " ")
    }

    struct Problem { var lapse: Lapse; var title: String; var teaser: String; var text: String; var annotation: BoardAnnotation }

    /// `turn`: siehe `turn(of:in:for:)`.
    static func problem(_ facts: MoveFacts, _ voice: Voice, turn: Int = 0) -> Problem {
        let board = facts.after.placement, before = facts.before.placement
        let me = facts.side
        let opponent = voice.isPlayer ? "dein Gegner" : "du"
        let can = voice.isPlayer ? "kann" : "kannst"
        let threat = facts.reply.first.map { arrow($0, .bad).arrows } ?? []

        if case .mate(let count) = facts.scoreAfter, (-Motif.longestMate...0).contains(count), !isLost(facts.scoreBefore) {
            let text = abs(count) <= 1 ? "Jetzt \(can) \(opponent) sofort matt setzen."
                : "Jetzt \(can) \(opponent) in \(abs(count)) Zügen matt setzen."
            return Problem(lapse: .allowsMate, title: "Matt zugelassen", teaser: "Achte auf deinen König.", text: text,
                           annotation: BoardAnnotation(arrows: threat, marks: king(me, board).map { .init(square: $0, tone: .bad) }))
        }
        if case .mate(let count) = facts.scoreBefore, (1...Motif.longestMate).contains(count) {
            let had = voice.isPlayer ? "Du hattest" : "Dein Gegner hatte"
            return Problem(lapse: .missesMate, title: "Matt verpasst", teaser: "Da wäre mehr drin gewesen.",
                           text: count == 1 ? "\(had) ein Matt in einem Zug auf dem Brett." : "\(had) ein Matt in \(count) Zügen auf dem Brett.",
                           annotation: .none)
        }

        switch facts.loss {
        case .wins(let kind, let square, let isImmediate):
            let marks: [BoardAnnotation.Mark] = isImmediate ? [.init(square: square, tone: .bad)] : []
            return Problem(lapse: .losesPiece(kind), title: "\(kind.germanName) verloren",
                           teaser: isImmediate ? "Schau noch einmal auf \(German.own("dein", kind, .accusative))." : "Dein Gegner hat jetzt eine starke Antwort.",
                           text: isImmediate ? loss(of: kind, on: square, facts, voice)
                               : "Jetzt \(can) \(opponent) mit den richtigen Zügen \(voice.own(kind, .accusative)) gewinnen.",
                           annotation: BoardAnnotation(arrows: threat, marks: marks))
        case .fork(let kind, let targets, _):
            // Aus Sicht des Angreifers sind es fremde Figuren, hier also die eigenen.
            return Problem(lapse: .allowsFork, title: "Gabel übersehen", teaser: "Dein Gegner hat jetzt eine starke Antwort.",
                           text: "Jetzt \(can) \(opponent) mit \(German.the(kind, .dative)) \(names(targets, board)) gleichzeitig angreifen. Nur eins davon lässt sich retten.",
                           annotation: BoardAnnotation(arrows: threat, marks: targets.prefix(4).map { .init(square: $0, tone: .bad) }))
        case .promotes:
            return Problem(lapse: .allowsPromotion, title: "Bauer läuft durch", teaser: "Achte auf den Bauern deines Gegners.",
                           text: "Jetzt ist ein Bauer nicht mehr aufzuhalten.", annotation: BoardAnnotation(arrows: threat))
        case .mate, nil: break
        }

        let could = voice.isPlayer ? "Du hättest" : "Dein Gegner hätte"
        switch Motif.find(facts.best, score: facts.scoreBefore, in: facts.before) {
        case .wins(let kind, let square, true) where square == facts.move.to:
            return Problem(lapse: .unclear, title: "Mit der falschen Figur geschlagen", teaser: "Hier gäbe es einen stärkeren Zug.",
                           text: wrongTaker(of: kind, facts, voice), annotation: BoardAnnotation(arrows: threat))
        case .wins(_, let square, _) where square == facts.move.to: break
        case .wins(let kind, _, let isImmediate):
            return Problem(lapse: .missesPiece(kind), title: "\(kind.germanName) nicht gewonnen", teaser: "Da wäre mehr drin gewesen.",
                           text: "\(could) \(voice.other(kind, .accusative)) \(isImmediate ? "schlagen" : "gewinnen") können.", annotation: .none)
        case .fork(let kind, let targets, let victim):
            return Problem(lapse: .missesPiece(victim), title: "Gabel nicht gesehen", teaser: "Da wäre mehr drin gewesen.",
                           text: "\(could) mit \(German.the(kind, .dative)) \(names(targets, before)) gleichzeitig angreifen können.", annotation: .none)
        case .promotes:
            return Problem(lapse: .unclear, title: "Bauer nicht vorgerückt", teaser: "Da wäre mehr drin gewesen.",
                           text: "\(could) einen Bauern zur Umwandlung bringen können.", annotation: .none)
        case .mate, nil: break
        }

        // Zu eigenen Zügen mehrere Fassungen mit demselben Inhalt, über Züge des Gegners spricht der Coach nie mehrmals hintereinander.
        let texts = switch (facts.winBefore, facts.winAfter, voice.isPlayer) {
        case (_, 60..., true): ["Du stehst weiter gut, aber dein Vorsprung ist kleiner geworden.",
                                "Damit gibst du etwas von deinem Vorsprung ab, stehst aber weiter gut.",
                                "Dein Vorsprung schrumpft dadurch, gut stehst du trotzdem noch."]
        case (60..., 55..., true): ["Von deinem Vorteil bleibt damit nur ein kleiner Rest.", "Damit gibst du den größten Teil deines Vorteils ab.",
                                   "Du stehst noch etwas besser, aber längst nicht mehr so gut wie vorher."]
        case (60..., 40..., true): ["Damit ist dein Vorteil weg.", "Danach hat keiner mehr einen klaren Vorteil.", "Damit gibst du deinen Vorteil aus der Hand."]
        case (_, 40..., true): ["Die Stellung bleibt spielbar, war vorher aber angenehmer für dich.",
                                "Damit machst du es dir etwas schwerer, spielbar bleibt es.",
                                "Du kannst gut weiterspielen, hattest es vorher aber leichter."]
        case (..<40, _, true): ["Damit wird es für dich noch schwieriger.", "Dein Gegner stand schon besser und baut seinen Vorteil dadurch aus.",
                                "Du warst schon im Nachteil, jetzt wird er größer."]
        case (_, _, true): ["Damit steht jetzt dein Gegner besser.", "Danach liegt der Vorteil bei deinem Gegner.", "Damit überlässt du deinem Gegner den Vorteil."]
        case (_, 60..., false): ["Dein Gegner steht weiter gut, aber sein Vorsprung ist kleiner geworden."]
        // Erst, wem der Zug nützt: „Damit stehst du besser“ klänge nach einem eigenen guten Zug.
        case (_, 40..., false): ["Das hilft dir: Für dich ist wieder mehr drin."]
        case (..<40, _, false): ["Das hilft dir: Dein Vorsprung wird noch größer."]
        case (_, _, false): ["Das hilft dir: Jetzt stehst du besser."]
        }
        // Ohne Überschrift: Mehr als dieser Satz ließe sich nicht belegen.
        return Problem(lapse: .unclear, title: "",
                       teaser: "Hier gäbe es einen stärkeren Zug.", text: pick(texts, turn), annotation: .none)
    }

    /// Geschlagen hat der Spieler, nur mit der falschen Figur. „Du hättest schlagen können“ wäre dann falsch.
    static func wrongTaker(of victim: PieceKind, _ facts: MoveFacts, _ voice: Voice) -> String {
        let board = facts.before.placement
        guard let taker = board[facts.move.from]?.kind else { return "" }
        let isSameKind = facts.best.first.flatMap { board[$0.from]?.kind } == taker
        let tool = isSameKind ? (taker == .queen ? "mit dieser Dame" : "mit diesem \(taker == .pawn ? "Bauern" : taker.germanName)") : "mit \(German.the(taker, .dative))"
        return "\(German.capitalized(voice.other(victim, .accusative))) zu schlagen war richtig, aber nicht \(tool)."
    }

    /// Warum eine Figur jetzt geschlagen werden kann.
    static func loss(of kind: PieceKind, on square: Square, _ facts: MoveFacts, _ voice: Voice) -> String {
        let before = facts.before.placement, after = facts.after.placement
        let me = facts.side, taker = facts.reply.first.flatMap { after[$0.from]?.kind } ?? .pawn
        let opponent = voice.isPlayer ? "dein Gegner" : "du", can = voice.isPlayer ? "kann" : "kannst"
        let with = "mit \(German.the(taker, .dative))"
        let it = German.pronoun(kind, .accusative)
        let isBare = Attacks.attackers(of: square, by: me, in: after).isEmpty
        if square == facts.move.to {
            return isBare ? "\(German.capitalized(voice.own(kind, .nominative))) steht dort ungedeckt. \(German.capitalized(opponent)) \(can) \(it) \(with) schlagen."
                : "Dort \(can) \(opponent) \(voice.own(kind, .accusative)) \(with) schlagen. Der Tausch lohnt sich nicht."
        }
        if !Attacks.attackers(of: square, by: me.opposite, in: before).isEmpty {
            if Attacks.attackers(of: square, by: me, in: before).contains(facts.move.from), isBare, let mover = before[facts.move.from]?.kind {
                return "\(German.capitalized(voice.own(mover, .nominative))) hat \(voice.own(kind, .accusative)) gedeckt. Jetzt \(can) \(opponent) \(it) \(with) schlagen."
            }
            return "\(German.capitalized(voice.own(kind, .nominative))) war schon angegriffen. Jetzt \(can) \(opponent) \(it) \(with) schlagen."
        }
        return "Der Zug macht den Weg frei: Jetzt \(can) \(opponent) \(voice.own(kind, .accusative)) \(with) schlagen."
    }

    // MARK: - Auswertung

    /// Ein bis zwei Sätze zu jedem Zug der Partie. Der Zug selbst steht schon daneben und wird nicht wiederholt. Bei Fehlern passt die Zeichnung zur Stellung nach dem Zug.
    public static func comment(on ply: Int, of review: GameReview, in game: ChessGame, player: Side) -> CoachMessage {
        moment(ply, review, game, player)?.message ?? CoachMessage(text: "")
    }

    /// Was besser gewesen wäre und warum, je ein Absatz.
    public static func betterAdvice(on ply: Int, of review: GameReview, in game: ChessGame, player: Side) -> String {
        facts(ply, review, game).map { better($0, Voice(isPlayer: $0.side == player)).text } ?? ""
    }

    /// Wie es nach dem Zug am stärksten weiterginge und wozu das gut wäre. Ist er schwach, heißt das: wie die Gegenseite ihn ausnutzt.
    /// `nil`, wenn es danach nicht weiterging oder `comment` das schon gesagt hat.
    public static func reply(on ply: Int, of review: GameReview, in game: ChessGame, player: Side) -> CoachMessage? {
        guard let facts = facts(ply, review, game), let best = facts.reply.first else { return nil }
        let voice = Voice(isPlayer: facts.side != player), isWeak = facts.judgement != .best && facts.judgement != .good
        // „Jetzt kannst du den Turm auf e5 schlagen“ steht dann schon da.
        if isWeak, case .wins(_, let square, true) = facts.loss, square == best.to { return nil }
        guard let phrase = MovePhrase(best, in: facts.after, voice) else { return nil }
        let purposes = Purpose.all(facts.reply, score: facts.scoreAfter.negated, in: facts.after)
        // „Das gibt Schach“ erklärt noch nicht, was der Zug bringt. Dann ist ehrlicher, wie es danach steht.
        let reason = purposes.first(where: Purpose.isStrong).map { Purpose.sentence($0, voice) }
            ?? (voice.isPlayer ? standing(100 - facts.winAfter) : purposes.first.map { Purpose.sentence($0, voice) })
        let statement = voice.isPlayer ? "Am stärksten ist jetzt, \(phrase.toInfinitive)." : "Am stärksten ist für deinen Gegner jetzt, \(phrase.toInfinitive)."
        let happened = review.moves[ply + 1].move == best ? "Genau das \(voice.isPlayer ? "hast du" : "hat er") auch gespielt." : nil
        return CoachMessage(text: CoachText.join([reason.map { "\(statement) \($0)" } ?? statement, happened]),
                            annotation: arrow(best, voice.isPlayer ? .good : .bad))
    }

    /// Genau ein Moment je Highlight.
    public static func report(for game: ChessGame, review: GameReview, player: Side) -> CoachReport {
        let found = review.highlights(for: player).compactMap { moment($0.ply, review, game, player, isHighlight: true) }
        return CoachReport(summary: review.verdict(for: player, in: game).text,
                           moments: found.map { CoachMoment(ply: $0.ply, title: $0.title, message: $0.message) },
                           training: training(found.compactMap(\.lapse)))
    }

    private struct Moment { var ply: Int; var title: String; var message: CoachMessage; var lapse: Lapse? }

    private static func moment(_ ply: Int, _ review: GameReview, _ game: ChessGame, _ player: Side, isHighlight: Bool = false) -> Moment? {
        guard let facts = facts(ply, review, game) else { return nil }
        let voice = Voice(isPlayer: facts.side == player), turn = turn(of: ply, in: review, for: player)
        guard facts.judgement == .best || facts.judgement == .good else {
            let found = problem(facts, voice, turn: turn)
            return Moment(ply: ply, title: found.title, message: CoachMessage(text: found.text, annotation: found.annotation), lapse: found.lapse)
        }
        let isBest = facts.judgement == .best
        var text: String
        if facts.before.legalMoves.count == 1 {
            text = "Etwas anderes war nicht erlaubt."
        } else {
            let isRecapture = ply > 0 && review.moves[ply - 1].move.to == facts.move.to
                && Placement(fen: game.fen(atPly: ply - 1))?[facts.move.to] != nil
            let purpose = facts.after.outcome?.winner == facts.side ? .mate(in: 1) : isRecapture ? .recapture
                : Purpose.find([facts.move] + facts.reply, score: isBest ? facts.scoreBefore : facts.scoreAfter, in: facts.before)
            text = purpose.map { Purpose.achieved($0, voice, variant: MovePhrase.variant(facts.move, of: 2)) } ?? (isBest ? "Das war hier der beste Zug." : "Ein ordentlicher Zug.")
            if voice.isPlayer, isBest, (review.moves[ply].alternativeLoss ?? 0) >= 12 { text = CoachText.join([text, "Alles andere wäre deutlich schwächer gewesen."]) }
            if voice.isPlayer, !isBest { text = refined(text, facts, review.moves[ply], turn: isHighlight ? turn : nil) }
        }
        return Moment(ply: ply, title: isBest ? "Starker Zug" : "Kleine Verbesserung",
                      message: CoachMessage(text: text, annotation: arrow(facts.move, .good)), lapse: nil)
    }

    /// Ein guter, aber nicht bester Zug: Nur bei spürbarem Abstand lohnt der Hinweis auf die Alternative.
    /// `turn` nur bei einem Highlight, siehe `turn(of:in:for:)`.
    private static func refined(_ text: String, _ facts: MoveFacts, _ move: ReviewedMove, turn: Int?) -> String {
        guard let best = facts.best.first, best != facts.move else { return text }
        let voice = Voice(isPlayer: true)
        // Welcher Zug das war, fragt der Nutzer im Gespräch selbst. Was er gebracht hätte, muss er vorher wissen, sonst bleibt „besser“ leer.
        if let turn {
            let hint = pick(["Ein anderer Zug wäre aber noch etwas besser gewesen.", "Einen etwas besseren Zug gab es aber noch.",
                             "Etwas mehr hättest du hier aber noch herausholen können."], turn)
            let gain = Purpose.advantages(facts, voice).first.map { Purpose.missed($0, voice, variant: MovePhrase.variant(best, of: 2)) }
            return CoachText.join([text, "\(hint) \(gain ?? smallDifference)"])
        }
        guard move.winLoss >= 2, let phrase = MovePhrase(best, in: facts.before) else { return text }
        return CoachText.join([text, "Noch etwas besser wäre es gewesen, \(phrase.toInfinitive).", reason(facts, voice)])
    }

    static func facts(_ ply: Int, _ review: GameReview, _ game: ChessGame) -> MoveFacts? {
        guard review.moves.indices.contains(ply), let before = ChessGame(fen: game.fen(atPly: ply)) else { return nil }
        let move = review.moves[ply]
        func own(_ score: Score) -> Score { move.side == .white ? score : score.negated }
        var next = before
        guard (try? next.play(move.move)) != nil else { return nil }
        let reply = review.moves.indices.contains(ply + 1) ? moves(review.moves[ply + 1].bestLine, in: next) : []
        return MoveFacts(before: before, move: move.move, scoreBefore: own(move.scoreBefore), scoreAfter: own(move.scoreAfter),
                         best: moves(move.bestLine, in: before), reply: reply, judgement: move.judgement)
    }

    private static func moves(_ line: [String], in game: ChessGame) -> [ChessMove] {
        var position = game
        var result: [ChessMove] = []
        // Weiter reicht kein Motiv, und jeder Schritt kostet einen Durchgang durch alle legalen Züge.
        for san in line.prefix(7) {
            guard let move = position.move(san: san), (try? position.play(move)) != nil else { break }
            result.append(move)
        }
        return result
    }

    private static func training(_ lapses: [Lapse]) -> String {
        if let resolution = Resolution.mostNeeded(for: lapses) { return resolution.advice }
        return lapses.isEmpty ? "Such dir für die nächste Partie einen etwas stärkeren Gegner."
            : "Frag dich vor jedem Zug, welche deiner Figuren am wenigsten zu tun hat, und verbessere zuerst sie."
    }

    /// Alle Fehler einer Seite mit ihrer Art, auch die ohne Platz unter den Highlights.
    public static func slips(of side: Side, in review: GameReview, game: ChessGame) -> [Slip] {
        review.errors(of: side).compactMap { slip($0.ply, review, game) }
    }

    static func slip(_ ply: Int, _ review: GameReview, _ game: ChessGame) -> Slip? {
        facts(ply, review, game).map { Slip(ply: ply, lapse: problem($0, Voice(isPlayer: true)).lapse) }
    }

    // MARK: - Bausteine

    private static func isLost(_ score: Score) -> Bool { if case .mate(let count) = score { count <= 0 } else { false } }

    private static func king(_ side: Side, _ board: Placement) -> [Square] {
        board.pieces.filter { $0.piece == Piece(side, .king) }.map(\.square)
    }

    private static func names(_ squares: [Square], _ board: Placement) -> String {
        let kinds = squares.compactMap { board[$0]?.kind }
        // „Turm und Turm“ klingt nach einem Versehen.
        if kinds.count == 2, kinds[0] == kinds[1] { return "beide \(German.plural(kinds[0]))" }
        return German.list(kinds.reduce(into: [PieceKind]()) { if !$0.contains($1) { $0.append($1) } }.map(\.germanName))
    }

    static func arrow(_ move: ChessMove, _ tone: BoardAnnotation.Tone) -> BoardAnnotation {
        BoardAnnotation(arrows: [.init(from: move.from, to: move.to, tone: tone)])
    }
}

extension MoveFacts {
    /// Was die Antwort auf den Zug die ziehende Seite kostet, aus Sicht der Gegenseite.
    var loss: Motif? {
        // Verglichen wird mit dem Stand vor dem Zug, sonst sähe jeder Abtausch wie ein Verlust aus.
        Motif.find(reply, score: scoreAfter.negated, in: after, baseline: -Motif.balance(side, before.placement), given: before.placement[move.to]?.kind)
    }

    /// Wo die Figur, die `loss` verloren gibt, vor dem Zug stand.
    func home(ofLost kind: PieceKind) -> Square? {
        let course = Course(reply, in: after, for: side.opposite)
        let square: Square? = if case .wins(_, let square, _) = loss { square } else { nil }
        let index = course.steps.firstIndex { $0.side != side && $0.victim == kind && (square == nil || $0.move.to == square) }
        return index.flatMap(course.origin).map { $0 == move.to ? move.from : $0 }
    }
}
