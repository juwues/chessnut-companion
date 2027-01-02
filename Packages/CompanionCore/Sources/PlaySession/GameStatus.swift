import BoardLink
import ChessDomain
import Foundation

/// Was gerade zählt, in Worten: für den Bildschirm der Partie und die Live-Aktivität.
extension GameSession {
    /// Was am echten Brett zu tun ist. Nach dem Ende zählt das Ergebnis; den letzten Zug des Gegners zeigen dann LEDs und Brett.
    public var boardTask: BoardTask? {
        guard let board, board.state.isConnected, !isEnded else { return nil }
        if board.isSettingUp { return BoardGuide.setupTask(for: board.status, on: board.livePlacement, game: game) }
        return BoardGuide.task(for: board.status, game: game)
    }

    /// Warum der Zug nicht geht, der gerade auf dem echten Brett steht.
    var refusal: MoveRefusal? {
        guard let board, board.state.isConnected, !board.isSettingUp, !isEnded, case .forbiddenMove(let move, let squares) = board.status else { return nil }
        return MoveRefusal(move, squares: squares, in: game)
    }

    /// Wer dran ist oder wie es ausging.
    public var statusText: String {
        if talk?.looksBack == true { return "Vor dem Gegnerzug" }
        // Erst nachziehen, dann bist du dran.
        if case .playerToMove = phase, let board, case .executeOpponentMove = board.status, board.state.isConnected, !board.isSettingUp,
           let last = game.lastMove, isTwoPlayer || last.side != playerSide {
            return "\(isTwoPlayer ? name(of: last.side) : "Gegner") hat gezogen"
        }
        return switch phase {
        case .settingUp: "Brett aufstellen"
        case .playerToMove where isTwoPlayer: (game.checkedKing == nil ? "" : "Schach, ") + "\(name(of: game.sideToMove)) ist am Zug"
        case .playerToMove: game.checkedKing == nil ? "Dein Zug" : "Schach, dein Zug"
        case .opponentThinking where record.mode == .watching: game.sideToMove == playerSide ? "Dort bist du am Zug" : "\(name(of: game.sideToMove)) ist am Zug"
        case .opponentThinking: remote == nil ? "Gegner denkt" : "Gegner ist am Zug"
        case .connecting: "Lichess wird verbunden"
        case .aborted: "Partie abgebrochen"
        case .coachInterrupts: talk?.isOpen == true ? "Gegner wartet auf dich" : "Gegner wartet kurz"
        case .opponentFailed: "Gegner antwortet nicht"
        // Erst der Zug, der es entschieden hat, dann wer gewinnt.
        case .over(.win(_, .checkmate)) where !showsResult: "Schachmatt"
        case .over(let outcome) where isTwoPlayer: outcome.winner.map { "\(name(of: $0)) gewinnt" } ?? "Remis"
        case .over(let outcome): outcome.title(for: playerSide)
        }
    }

    /// Ein Satz dazu, wenn am Brett nichts zu tun ist.
    public var statusDetail: String? {
        if let lookedBackMove { return "Dein Zug war: \(MoveWording(lookedBackMove).text)" }
        switch phase {
        case .over(.win(_, .checkmate)) where !showsResult: return game.lastMove.map { MoveWording($0).text }
        case .over: return record.resultText
        case .aborted: return "Ihr habt noch nicht beide gezogen, deshalb zählt sie nicht."
        case _ where board?.isShowingAdvice == true: return "Der gezeigte Zug leuchtet auf deinem Brett."
        case .settingUp: return nil
        default:
            guard let last = game.lastMove else { return phase == .playerToMove ? "Zieh auf deinem Brett." : nil }
            return "Zuletzt: \(MoveWording(last).text)"
        }
    }

    /// Der Gegner rechnet oder wartet nur kurz: So lange braucht die App im Hintergrund Rechenzeit.
    public var isBusy: Bool {
        switch phase {
        case .opponentThinking: remote == nil
        case .coachInterrupts: opponentPause != nil
        default: false
        }
    }

    public var liveGame: LiveGame {
        let players = [playerSide, playerSide.opposite].map { LiveGame.Player(side: $0, name: name(of: $0), time: clock.liveTime($0)) }
        if case .reconnecting = board?.state, !isEnded {
            return LiveGame(title: "Brett getrennt", detail: "Es wird neu verbunden.", piece: nil, players: players)
        }
        let task = boardTask
        // In der App bleibt der Hinweis stehen. Hier zählt er nur bis zum nächsten Zug, sonst meldete er sich nach der Antwort noch einmal.
        if task == nil, let talk, talk.kind == .mistake, talk.ply == game.moves.count, let teaser = talk.teaser {
            // Zu zweit muss klar sein, wer gemeint ist.
            return LiveGame(title: statusText, detail: isTwoPlayer ? "Für \(name(of: talk.side)): \(teaser)" : teaser, piece: concernedPiece,
                            players: players, isFromCoach: true)
        }
        return LiveGame(title: task?.title ?? statusText, detail: task?.detail ?? statusDetail, piece: concernedPiece, players: players, isOver: isEnded)
    }

    private var concernedPiece: Piece? {
        if case .over(let outcome) = phase { return Piece(outcome.winner ?? playerSide, .king) }
        if let board, board.state.isConnected {
            switch board.status {
            case .placing(let piece, _, _): return piece
            case .forbiddenMove(let move, _): return game.placement[move.from]
            case .mismatch: return nil
            case .inSync, .lifted, .executeOpponentMove: break
            }
        }
        return game.lastMove.map { MoveWording($0).piece } ?? Piece(game.sideToMove, .king)
    }
}

extension GameOutcome {
    public func title(for side: Side) -> String {
        guard let winner else { return "Remis" }
        return winner == side ? "Gewonnen" : "Verloren"
    }
}
