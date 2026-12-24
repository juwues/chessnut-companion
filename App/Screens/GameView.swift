import BoardLink
import ChessDomain
import Coach
import PlaySession
import SwiftUI

struct GameView: View {
    let session: GameSession

    @Environment(AppModel.self) private var model
    @State private var isFlipped = false
    @State private var promotion: (from: Square, to: Square)?
    @State private var isConfirmingResign = false

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                playerRow(opponentSide, name: session.record.opponent.displayName, isThinking: session.phase == .opponentThinking)
                    .padding(.horizontal, 16)
                BoardView(placement: session.game.placement, bottom: bottom, lastMove: session.game.lastMove?.move,
                          checkedKing: session.game.checkedKing, lit: model.hub.litSquares, annotation: annotation,
                          legalMoves: legalMoves, onMove: move)
                    .padding(.horizontal, 4)
                playerRow(session.playerSide, name: "Du", isThinking: false).padding(.horizontal, 16)
                below.padding(.horizontal, 16).padding(.top, 4)
            }
            .padding(.vertical, 4)
        }
        .scrollBounceBehavior(.basedOnSize)
        .screen()
        .safeAreaBar(edge: .bottom) { if !session.game.isOver { tools } }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { Text(turnText).font(.headline).accessibilityIdentifier("status") }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if session.game.isOver {
                        Button("Brett drehen", systemImage: "arrow.up.arrow.down") { isFlipped.toggle() }
                    } else {
                        Button("Aufgeben", systemImage: "flag", role: .destructive) { isConfirmingResign = true }
                            .disabled(session.game.moves.isEmpty)
                    }
                } label: { Image(systemName: "ellipsis") }
                    .accessibilityLabel("Mehr")
                    .tint(Color.ink)
            }
        }
        .alert("Partie aufgeben?", isPresented: $isConfirmingResign) {
            Button("Aufgeben", role: .destructive) { session.resign() }
            Button("Weiterspielen", role: .cancel) {}
        }
        .sheet(isPresented: Binding(get: { promotion != nil }, set: { if !$0 { promotion = nil } })) { promotionSheet }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            // Beim Weg zur Auswertung ist schon die nächste Ansicht an der Reihe.
            if model.session === session { model.leaveGame() }
        }
    }

    // MARK: - Brett

    private var bottom: Side { isFlipped ? session.playerSide.opposite : session.playerSide }
    private var opponentSide: Side { session.playerSide.opposite }

    private var annotation: BoardAnnotation {
        if case .shown(let message, _) = session.hint { message.annotation } else { .none }
    }

    private func legalMoves(_ square: Square) -> [ChessMove] {
        guard session.phase == .playerToMove else { return [] }
        return session.game.legalMoves(from: square)
    }

    private func move(_ from: Square, _ to: Square) {
        let options = legalMoves(from).filter { $0.to == to }
        if options.count > 1 { promotion = (from, to) } else if let move = options.first { session.play(move) }
    }

    private var promotionSheet: some View {
        HStack(spacing: 8) {
            ForEach(PieceKind.promotions, id: \.self) { kind in
                Button {
                    if let promotion { session.play(ChessMove(from: promotion.from, to: promotion.to, promotion: kind)) }
                    promotion = nil
                } label: {
                    Image(Piece(session.playerSide, kind).imageName)
                        .resizable().scaledToFit().padding(8)
                        .background(Color.darkSquare, in: .rect(cornerRadius: 8))
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel(kind.germanName)
            }
        }
        .padding(16)
        .presentationDetents([.height(130)])
        .presentationBackground(Color.surface)
    }

    // MARK: - Spieler

    private func playerRow(_ side: Side, name: String, isThinking: Bool) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(side == .white ? Color.white : .black)
                .strokeBorder(Color.inkMuted, lineWidth: 1)
                .frame(width: 14, height: 14)
            Text(name).font(.body.weight(.medium))
            if isThinking { ProgressView().controlSize(.small).accessibilityLabel("denkt nach") }
            Spacer(minLength: 8)
            CapturedPieces(placement: session.game.placement, by: side)
        }
        .frame(minHeight: 32)
    }

    // MARK: - Unter dem Brett

    private var turnText: String {
        switch session.phase {
        case .playerToMove: session.game.checkedKing == nil ? "Dein Zug" : "Schach, dein Zug"
        case .opponentThinking: "Gegner denkt"
        case .opponentFailed: "Gegner antwortet nicht"
        case .over(let outcome): outcome.title(for: session.playerSide)
        }
    }

    @ViewBuilder private var below: some View {
        VStack(alignment: .leading, spacing: 12) {
            boardMessage
            switch session.phase {
            case .over(let outcome): result(outcome)
            case .opponentFailed(let reason):
                HStack {
                    Text(reason).foregroundStyle(Color.inkMuted)
                    Spacer()
                    Button("Noch einmal") { session.retryOpponent() }.buttonStyle(.compact)
                }
            default: hint
            }
            moves
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Der letzte Zug in Worten, darunter leise die ganze Zugfolge.
    @ViewBuilder private var moves: some View {
        if let last = session.game.lastMove {
            VStack(alignment: .leading, spacing: 12) {
                // Steht der Zug schon als Anweisung fürs echte Brett da, reicht das.
                if boardInstruction == nil {
                    MoveLabel(MoveWording(last), detail: last.side == session.playerSide ? "Du" : session.record.opponent.displayName)
                }
                MoveStrip(game: session.game)
            }
        }
    }

    private var boardInstruction: String? {
        guard case .connected = model.hub.state else { return nil }
        return BoardGuide.text(for: model.hub.status, game: session.game)
    }

    /// Einzige Stelle mit LED-Farbe im Text: Hier ist am echten Brett etwas zu tun.
    @ViewBuilder private var boardMessage: some View {
        switch model.hub.state {
        case .connected:
            if let text = boardInstruction {
                Text(text)
                    .font(.headline)
                    .foregroundStyle(Color.led)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("brettanweisung")
            }
        case .reconnecting:
            Text("Brett getrennt, verbinde neu").font(.subheadline).foregroundStyle(Color.led)
        default: EmptyView()
        }
    }

    @ViewBuilder private var hint: some View {
        switch session.hint {
        case .none: EmptyView()
        case .loading:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Coach sieht sich die Stellung an").foregroundStyle(Color.inkMuted)
            }
        case .shown(let message, let level):
            VStack(alignment: .leading, spacing: 12) {
                Text(message.text).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 16) {
                    if let next = HintLevel(rawValue: level.rawValue + 1) {
                        Button(next == .idea ? "Mehr verraten" : "Zug zeigen") { session.requestHint(next) }
                    }
                    Button("Schließen") { session.dismissHint() }.foregroundStyle(Color.inkMuted)
                }
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 32)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .panel()
        case .failed(let error):
            Text(error.text).foregroundStyle(Color.inkMuted)
        }
    }

    private func result(_ outcome: GameOutcome) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            let count = (session.game.moves.count + 1) / 2
            Text("\(outcome.reason) nach \(count) \(count == 1 ? "Zug" : "Zügen")").foregroundStyle(Color.inkMuted)
            MainBar(piece: Piece(session.playerSide, .king), title: "Partie auswerten", subtitle: "Fehler finden und verstehen", symbol: "chevron.right") {
                model.path = [.review(session.id)]
            }
            Button("Revanche mit \(session.playerSide.opposite == .white ? "Weiß" : "Schwarz")") { model.rematch(of: session.record) }
                .buttonStyle(.secondary)
        }
    }

    // MARK: - Werkzeuge

    private var tools: some View {
        HStack(spacing: 8) {
            tool("Zurücknehmen", "arrow.uturn.backward", isEnabled: session.canTakeBack) { session.takeBack() }
            if session.hasCoach {
                tool("Tipp", "lightbulb", isEnabled: session.phase == .playerToMove) { session.requestHint(.question) }
            }
            tool("Drehen", "arrow.up.arrow.down", isEnabled: true) { isFlipped.toggle() }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func tool(_ title: String, _ symbol: String, isEnabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).frame(height: 22).foregroundStyle(Color.action)
                Text(title).font(.caption).lineLimit(1).minimumScaleFactor(0.5).padding(.horizontal, 8)
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .glassEffect(.regular.tint(Color.surface.opacity(0.6)).interactive(), in: .capsule)
            .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(PressStyle())
        .disabled(!isEnabled)
    }
}

/// Geschlagene Figuren einer Seite und ihr Materialvorsprung.
struct CapturedPieces: View {
    var placement: Placement
    var by: Side

    private static let initial: [(PieceKind, count: Int, value: Int)] = [(.queen, 1, 9), (.rook, 2, 5), (.bishop, 2, 3), (.knight, 2, 3), (.pawn, 8, 1)]

    var body: some View {
        let captured = Self.initial.flatMap { kind, count, _ in Array(repeating: kind, count: max(0, count - self.count(kind, by.opposite))) }
        let lead = material(by) - material(by.opposite)
        HStack(spacing: -5) {
            ForEach(Array(captured.enumerated()), id: \.offset) { _, kind in
                Image(Piece(by.opposite, kind).imageName).resizable().frame(width: 18, height: 18)
            }
            if lead > 0 { Text("+\(lead)").font(.subheadline).monospacedDigit().foregroundStyle(Color.inkMuted).padding(.leading, 12) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(lead > 0 ? "\(lead) Bauerneinheiten Vorsprung" : "")
        .accessibilityHidden(lead <= 0)
    }

    private func count(_ kind: PieceKind, _ side: Side) -> Int { placement.pieces.count { $0.piece == Piece(side, kind) } }
    private func material(_ side: Side) -> Int { Self.initial.reduce(0) { $0 + count($1.0, side) * $1.value } }
}

/// Einzeilige Zugfolge, der letzte Zug bleibt sichtbar.
struct MoveStrip: View {
    var game: ChessGame

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(Array(game.moves.enumerated()), id: \.offset) { index, move in
                    if index == 0 || move.side == .white {
                        Text("\(move.number).").foregroundStyle(Color.inkMuted).padding(.leading, index == 0 ? 0 : 6)
                    }
                    Text(GermanNotation.display(move.san))
                        .fontWeight(index == game.moves.count - 1 ? .semibold : .regular)
                        .foregroundStyle(index == game.moves.count - 1 ? Color.ink : Color.inkMuted)
                }
            }
            .font(.subheadline)
            .monospacedDigit()
        }
        .scrollIndicators(.hidden)
        .defaultScrollAnchor(.trailing)
        .defaultScrollAnchor(.leading, for: .alignment)
        // Der letzte Zug steht darüber in Worten, die Kürzel vorzulesen hilft niemandem.
        .accessibilityHidden(true)
    }
}
