import Analysis
import ChessDomain
import EngineKit
import Foundation

/// Die Fakten, auf die sich das Sprachmodell stützen darf (C2). Alles in Worten und aus Sicht des Spielers:
/// Aus FEN und Zugkürzeln muss ein Modell erst selbst ablesen, wer wo steht, und verliest sich dabei.
struct FactPack {
    let player: Side
    private(set) var text = ""
    /// Alle Stellungen, von denen die Fakten handeln. Daran misst `Claims` die Antwort.
    private(set) var positions: [ChessGame] = []

    init(player: Side, playerElo: Int) {
        self.player = player
        text = "Spieler: \(Self.name(player)), Stärke etwa \(playerElo)"
    }

    mutating func add(_ line: String) { text += "\n" + line }

    // MARK: - Stellung

    mutating func addPosition(_ game: ChessGame) {
        let board = game.placement
        positions.append(game)
        for side in [player, player.opposite] {
            add("\(side == player ? "Deine Figuren" : "Figuren des Gegners") (\(Self.name(side))): \(Self.pieces(side, board))")
        }
        add("Material: \(material(board))")
        for side in [player, player.opposite] {
            let attacked = board.pieces.filter { $0.piece.side == side && $0.piece.kind != .king }.compactMap { item -> String? in
                guard let contact = Self.contact(item.square, board) else { return nil }
                return "\(Self.at(item.square, board)) (\(contact))"
            }
            add("\(side == player ? "Angegriffene Figuren von dir" : "Angegriffene Figuren des Gegners"): \(attacked.isEmpty ? "keine" : attacked.joined(separator: "; "))")
            let pinned = Attacks.pinned(side, in: board).map { "\(Self.at($0.piece, board)) durch \(Self.at($0.by, board))" }
            if !pinned.isEmpty { add("\(side == player ? "Bei dir" : "Beim Gegner") an den König gefesselt: \(pinned.joined(separator: "; "))") }
        }
        for side in [player, player.opposite] {
            let passed = board.pieces.filter { $0.piece == Piece(side, .pawn) && Attacks.isPassed($0.square, side, in: board) }
            if !passed.isEmpty { add("Freibauern \(side == player ? "von dir" : "des Gegners"): \(passed.map(\.square.name).joined(separator: ", "))") }
        }
        let castling = [player, player.opposite].compactMap { side in
            let rights = game.fen.split(separator: " ").dropFirst(2).first.map { $0.filter { $0.isUppercase == (side == .white) } } ?? ""
            let ways = [("k", "kurz"), ("q", "lang")].filter { rights.lowercased().contains($0.0) }.map(\.1)
            return ways.isEmpty ? nil : "\(side == player ? "du" : "der Gegner") \(ways.joined(separator: " und "))"
        }
        if !castling.isEmpty { add("Rochade noch nicht verspielt: \(castling.joined(separator: "; "))") }
        if let outcome = game.outcome {
            add(outcome.winner.map { "Die Partie ist beendet, \($0 == player ? "du hast" : "der Gegner hat") gewonnen." } ?? "Die Partie ist beendet, remis.")
        } else {
            add("Am Zug: \(game.sideToMove == player ? "du" : "der Gegner")\(game.checkedKing != nil ? ", im Schach" : "")")
        }
    }

    mutating func addLastMove(_ played: PlayedMove) {
        guard let before = ChessGame(fen: played.fenBefore) else { return }
        let effects = effects(played.move, in: before)
        add("Letzter Zug: \(step(played))\(effects.isEmpty ? "" : " (\(effects))")")
    }

    /// Was die Gegenseite täte, wenn der Spieler aussetzen dürfte. Nur ein Zug, der etwas einbringt, ist eine Drohung;
    /// ein Schach, das die Dame kostet, ist keine.
    mutating func addThreat(_ line: EngineLine?, in flipped: ChessGame) {
        guard let line, let told = tell(line.pv, in: flipped) else { return }
        guard told.gain > 0 || line.score.isMate else {
            add("Drohung des Gegners: Er droht gerade weder Matt noch einen Materialgewinn.")
            return
        }
        positions += told.positions
        add("Drohung des Gegners, wenn du nichts dagegen tust: \(told.text)")
    }

    // MARK: - Züge

    /// Die besten Züge der Seite am Zug, jeder mit Wirkung, Grund und Fortsetzung.
    /// `after`: der Zug davor, wenn es in der Antwort auch um ihn geht. Schlug er etwas, zählt das zur Bilanz.
    mutating func addCandidates(_ evaluation: PositionEvaluation, in game: ChessGame, after played: PlayedMove? = nil) {
        guard let best = evaluation.best, let position = ChessGame(fen: game.fen) else { return }
        for (index, line) in evaluation.lines.prefix(3).enumerated() {
            guard let move = line.pv.first.flatMap(ChessMove.init(uci:)), let told = tell(line.pv, in: position, after: played) else { continue }
            positions += told.positions
            let actor = position.sideToMove == player ? "Dein" : "Sein"
            let loss = WinProbability.percent(for: best.score) - WinProbability.percent(for: line.score)
            let rank = index == 0 ? "\(actor) bester Zug" : "\(actor) \(index + 1). Zug zur Wahl (\(Self.gap(loss)))"
            add("\n\(rank): \(step(move, in: position))")
            let effects = effects(move, in: position)
            if !effects.isEmpty { add("- Wirkung: \(effects)") }
            let reasons = reasons(line, in: position)
            if !reasons.isEmpty { add("- Gesicherter Grund: \(reasons)") }
            add("- So ginge es weiter: \(told.text)")
            add("- Danach: \(standing(line.score, sideToMove: position.sideToMove))")
        }
    }

    /// Ein gespielter Zug, seine beste Widerlegung und was besser gewesen wäre.
    mutating func addMistake(_ facts: MoveFacts, tellsEffect: Bool = true) {
        let voice = Voice(isPlayer: facts.side == player)
        let whose = voice.isPlayer ? "Dein" : "Sein"
        add("\n\(whose) gespielter Zug: \(step(facts.move, in: facts.before)) (\(Self.name(facts.judgement)))")
        let effects = effects(facts.move, in: facts.before)
        if tellsEffect { add("- Wirkung: \(effects.isEmpty ? "greift nichts Neues an und deckt nichts Neues" : effects)") }
        positions += [facts.before, facts.after]
        if let told = tell(facts.reply.map(\.uci), in: facts.after, after: facts.after.moves.last, atLeast: 6) {
            positions += told.positions
            if let reply = facts.reply.first { add("- Stärkste Antwort: \(step(reply, in: facts.after)). \(self.effects(reply, in: facts.after))") }
            add("- So ginge es weiter: \(told.text)")
        }
        add("- Vorher: \(standing(facts.scoreBefore, sideToMove: facts.side)). Jetzt: \(standing(facts.scoreAfter, sideToMove: facts.side)).")
        guard let best = facts.best.first, best != facts.move, let told = tell(facts.best.map(\.uci), in: facts.before) else { return }
        positions += told.positions
        add("Besser gewesen wäre (nur für dich, nicht verraten): \(step(best, in: facts.before))")
        let better = self.effects(best, in: facts.before)
        if !better.isEmpty { add("- Wirkung: \(better)") }
        add("- Gesicherter Grund: \(LocalCoach.reason(facts, voice))")
        add("- So wäre es weitergegangen: \(told.text)")
    }

    /// Eine Variante, die das Modell selbst nachrechnen ließ. `line`: was nach `moves` am stärksten ist.
    /// Die Bilanz zählt ab dem ersten Zug, sonst fehlte gerade die geopferte Figur.
    mutating func addTrial(_ moves: [ChessMove], then line: EngineLine, in start: ChessGame) -> String {
        guard let told = tell(moves.map(\.uci) + line.pv, in: start, atLeast: moves.count + 6, hiding: moves.count) else { return "" }
        positions += told.positions
        let side = moves.count.isMultiple(of: 2) ? start.sideToMove : start.sideToMove.opposite
        return "\(told.hidden)\n- Danach: \(standing(line.score, sideToMove: side))\n- Stärkste Fortsetzung: \(told.text)"
    }

    // MARK: - Wortlaut

    /// „du: Bauer c2 schlägt Bauer d3 (Schach)“
    func step(_ played: PlayedMove) -> String {
        "\(played.side == player ? "du" : "Gegner"): \(Self.plain(played))"
    }

    private func step(_ move: ChessMove, in game: ChessGame) -> String {
        var game = game
        return (try? game.play(move)).map(Self.plain) ?? move.uci
    }

    static func plain(_ played: PlayedMove) -> String {
        let move = played.move, board = Placement(fen: played.fenBefore) ?? .empty
        let kind = board[move.from]?.kind ?? .pawn
        let ending = played.san.hasSuffix("#") ? " (Matt)" : played.isCheck ? " (Schach)" : ""
        if kind == .king, abs(move.from.file - move.to.file) == 2 { return (move.to.file == 6 ? "kurze Rochade" : "lange Rochade") + ending }
        let promotion = move.promotion.map { ", wird \($0.germanName)" } ?? ""
        let action = played.isCapture ? "schlägt \((board[move.to]?.kind ?? .pawn).germanName)" : "nach"
        return "\(kind.germanName) \(move.from) \(action) \(move.to)\(promotion)\(ending)"
    }

    private struct Told { var text: String; var hidden: String; var positions: [ChessGame]; var gain: Int }

    /// Eine Variante Zug für Zug, bis die Schlagzüge zu Ende sind, und was dabei vom Brett ging.
    /// `after` ist der Zug davor: Was er schlug, gehört zur Bilanz, sonst sieht ein Tausch wie ein Verlust aus.
    /// Die ersten `hiding` Züge zählen mit, stehen aber in `hidden` statt im Text.
    private func tell(_ line: [String], in game: ChessGame, after played: PlayedMove? = nil, atLeast count: Int = 4, hiding: Int = 0) -> Told? {
        guard var position = ChessGame(fen: game.fen) else { return nil }
        let mover = position.sideToMove
        var steps: [String] = [], positions: [ChessGame] = [], captured: [Side: [PieceKind]] = [:]
        let start = Motif.balance(mover, position.placement)
        if let played, played.isCapture {
            captured[played.side] = [Placement(fen: played.fenBefore)?[played.move.to]?.kind ?? .pawn]
        }
        for move in line.prefix(12 + hiding).compactMap(ChessMove.init(uci:)) {
            let victim = position.placement[move.to]?.kind
            // Danach nur noch zu Ende tauschen, sonst stimmt die Bilanz nicht.
            if steps.count >= count, victim == nil || steps.count >= count + 4 { break }
            guard let played = try? position.play(move) else { break }
            if played.isCapture { captured[played.side, default: []].append(victim ?? .pawn) }
            steps.append(step(played))
            positions.append(ChessGame(fen: position.fen) ?? position)
        }
        guard !steps.isEmpty else { return nil }
        let losses = [(player, "du schlägst"), (player.opposite, "der Gegner schlägt")].compactMap { side, verb in
            captured[side].map { "\(verb) \($0.map(\.germanName).joined(separator: ", "))" }
        }
        let shown = steps.dropFirst(hiding)
        return Told(text: (shown.isEmpty ? "keine, die Partie ist zu Ende" : shown.joined(separator: ", ")) + ". " + (losses.isEmpty ? "Dabei wird nichts geschlagen" : "Bilanz\(played?.isCapture == true ? " samt gespieltem Zug" : hiding > 0 ? " ab dem ersten Zug" : ""): \(losses.joined(separator: "; "))"),
                    hidden: steps.prefix(hiding).joined(separator: ", "), positions: positions, gain: Motif.balance(mover, position.placement) - start)
    }

    private func reasons(_ line: EngineLine, in game: ChessGame) -> String {
        let voice = Voice(isPlayer: game.sideToMove == player)
        return Purpose.all(line.pv.compactMap(ChessMove.init(uci:)), score: line.score, in: game)
            .prefix(3).map { Purpose.sentence($0, voice) }.joined(separator: " ")
    }

    /// Was sich durch den Zug auf dem Brett ändert: Angriffe, Deckungen, offene und verstellte Wege.
    /// Leer heißt nur, dass sich hier nichts ablesen lässt; „ändert nichts“ schreiben Modelle sonst in den Hinweis.
    private func effects(_ move: ChessMove, in game: ChessGame) -> String {
        var next = game
        guard let played = try? next.play(move) else { return "" }
        let before = game.placement, after = next.placement, side = played.side, to = move.to
        var found: [String] = []
        func names(_ squares: [Square]) -> String { squares.map { Self.at($0, after) }.joined(separator: ", ") }

        let own = after.pieces.filter { $0.piece.side == side }.map(\.square)
        func isValid(_ square: Square) -> Bool { after[square]?.kind != .king }
        let hits = Attacks.targets(from: to, in: after).filter { isValid($0) && !Attacks.targets(from: move.from, in: before).contains($0) }
        if !hits.isEmpty {
            found.append("greift neu an: " + hits.map { square in
                "\(Self.at(square, after)) (\(Attacks.attackers(of: square, by: side.opposite, in: after).isEmpty ? "ungedeckt" : "gedeckt"))"
            }.joined(separator: ", "))
        }
        for square in own where square != to && before[square] == after[square] {
            let opened = Attacks.targets(from: square, in: after).filter { isValid($0) && !Attacks.targets(from: square, in: before).contains($0) && $0 != to }
            if !opened.isEmpty { found.append("öffnet \(Self.at(square, after)) den Weg zu \(names(opened))") }
            let reach = Attacks.reach(from: square, in: after) - Attacks.reach(from: square, in: before)
            if after[square]?.kind != .king, after[square]?.kind != .pawn {
                if reach >= 3, opened.isEmpty { found.append("macht Platz für \(Self.at(square, after))") }
                if reach <= -3 { found.append("verstellt \(Self.at(square, after)) den Weg") }
            }
        }
        func guarded(_ square: Square, by origin: Square, _ board: Placement) -> Bool { Attacks.attackers(of: square, by: side, in: board).contains(origin) }
        let others = own.filter { $0 != to && isValid($0) && before[$0] == after[$0] }
        let gained = others.filter { guarded($0, by: to, after) && !guarded($0, by: move.from, before) && !Attacks.attackers(of: $0, by: side.opposite, in: after).isEmpty }
        if !gained.isEmpty { found.append("deckt neu: \(names(gained))") }
        let lost = others.filter { guarded($0, by: move.from, before) && !guarded($0, by: to, after) && Attacks.attackers(of: $0, by: side, in: after).isEmpty && !Attacks.attackers(of: $0, by: side.opposite, in: after).isEmpty }
        if !lost.isEmpty { found.append("lässt ohne Deckung: \(names(lost))") }
        if after[to]?.kind == .pawn, let king = after.pieces.first(where: { $0.piece == Piece(side, .king) })?.square, abs(king.file - move.from.file) <= 2 {
            // Bauern ziehen nicht zurück: Was sie nicht mehr bewachen, bleibt am eigenen König schwach.
            let forward = side == .white ? 1 : -1
            let weak = [-1, 1].compactMap { Square(file: move.from.file + $0, rank: move.from.rank + forward) }.filter { square in
                !Attacks.attackers(of: square, by: side, in: after).contains { after[$0]?.kind == .pawn }
            }
            if !weak.isEmpty { found.append("neben dem König bewacht kein Bauer mehr: \(weak.map(\.name).joined(separator: ", "))") }
        }
        if let contact = Self.contact(to, after), after[to]?.kind != .king { found.append("steht dort \(contact)") }
        return found.joined(separator: "; ")
    }

    /// „angegriffen von Läufer g4, gedeckt von Dame d1“; `nil`, wenn niemand angreift.
    private static func contact(_ square: Square, _ board: Placement) -> String? {
        guard let side = board[square]?.side else { return nil }
        let attackers = Attacks.attackers(of: square, by: side.opposite, in: board)
        guard !attackers.isEmpty else { return nil }
        let guards = Attacks.attackers(of: square, by: side, in: board)
        // Eine gefesselte Figur deckt und droht oft nur zum Schein.
        // Die Figur, die sie fesselt, darf sie aber schlagen.
        let pinned = Set((Attacks.pinned(.white, in: board) + Attacks.pinned(.black, in: board)).filter { $0.by != square }.map(\.piece))
        func list(_ squares: [Square]) -> String {
            squares.map { at($0, board) + (pinned.contains($0) ? " (gefesselt)" : "") }.joined(separator: " und ")
        }
        return "angegriffen von \(list(attackers)), \(guards.isEmpty ? "ungedeckt" : "gedeckt von \(list(guards))")"
    }

    private static func at(_ square: Square, _ board: Placement) -> String { "\(board[square]?.kind.germanName ?? "Feld") \(square)" }

    private static func pieces(_ side: Side, _ board: Placement) -> String {
        [PieceKind.king, .queen, .rook, .bishop, .knight, .pawn].flatMap { kind in
            board.pieces.filter { $0.piece == Piece(side, kind) }.map { at($0.square, board) }
        }.joined(separator: ", ")
    }

    private func material(_ board: Placement) -> String {
        func count(_ side: Side, _ kind: PieceKind) -> Int { board.pieces.count { $0.piece == Piece(side, kind) } }
        let names: [(PieceKind, String, String)] = [(.queen, "Dame", "Damen"), (.rook, "Turm", "Türme"), (.bishop, "Läufer", "Läufer"), (.knight, "Springer", "Springer"), (.pawn, "Bauer", "Bauern")]
        func extra(_ side: Side) -> String {
            names.compactMap { kind, one, many in
                let more = count(side, kind) - count(side.opposite, kind)
                return more > 0 ? "\(more) \(more == 1 ? one : many)" : nil
            }.joined(separator: ", ")
        }
        let mine = extra(player), other = extra(player.opposite)
        if mine.isEmpty, other.isEmpty { return "gleich" }
        return [mine.isEmpty ? nil : "du hast mehr: \(mine)", other.isEmpty ? nil : "der Gegner hat mehr: \(other)"].compactMap { $0 }.joined(separator: "; ")
    }

    /// Bewertung in Worten. Zahlen sollen nicht im Text landen.
    func standing(_ score: Score, sideToMove: Side) -> String {
        let own = sideToMove == player
        if case .mate(let moves) = score {
            if moves == 0 { return own ? "du bist matt" : "der Gegner ist matt" }
            return "\((moves > 0) == own ? "du setzt" : "der Gegner setzt") \(abs(moves) == 1 ? "mit dem nächsten Zug" : "in \(abs(moves)) Zügen") matt"
        }
        let win = WinProbability.percent(for: own ? score : score.negated)
        let who = win >= 50 ? "du stehst" : "der Gegner steht"
        return switch abs(win - 50) {
        case ..<6: "die Stellung ist ausgeglichen"
        case ..<18: "\(who) etwas besser"
        case ..<35: "\(who) klar besser"
        default: "\(who) auf Gewinn"
        }
    }

    private static func gap(_ loss: Double) -> String {
        switch loss {
        case ..<3: "fast genauso gut"
        case ..<10: "etwas schwächer"
        default: "deutlich schwächer"
        }
    }

    static func name(_ side: Side) -> String { side == .white ? "Weiß" : "Schwarz" }

    static func name(_ judgement: MoveJudgement) -> String {
        switch judgement {
        case .best: "bester Zug"
        case .good: "gut"
        case .inaccuracy: "Ungenauigkeit"
        case .mistake: "Fehler"
        case .blunder: "Patzer"
        }
    }

    /// Dieselbe Stellung mit der Gegenseite am Zug; `nil` bei Schach.
    static func flipped(_ game: ChessGame) -> ChessGame? {
        guard game.checkedKing == nil else { return nil }
        var fields = game.fen.split(separator: " ").map(String.init)
        guard fields.count == 6 else { return nil }
        fields[1] = fields[1] == "w" ? "b" : "w"
        fields[3] = "-"
        return ChessGame(fen: fields.joined(separator: " "))
    }
}

private extension Score {
    var isMate: Bool { if case .mate(let moves) = self { moves > 0 } else { false } }
}
