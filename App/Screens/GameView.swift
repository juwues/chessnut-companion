import BoardLink
import ChessDomain
import Coach
import EngineKit
import PlaySession
import SwiftUI

struct GameView: View {
    let session: GameSession

    @Environment(AppModel.self) private var model
    @State private var isFlipped = false
    @State private var promotions: [ChessMove] = []
    @State private var isEnding = false
    @State private var isHandingOver = false
    /// Nach der Partie mit dem Coach vereinbart, gilt schon für die Revanche.
    @State private var nextOpponent: OpponentConfig?
    @State private var viewport = CGSize.zero
    @State private var rowHeight: CGFloat = 32
    @State private var coachHeight: CGFloat = 0
    /// Wer auf der großen Uhr links steht. Ohne Tausch der Nutzer.
    @State private var clockLeft: Side?
    @State private var isRowUnderTitle = false
    /// Hier in der Partie auf „Brett verbinden“ getippt. Eine Suche, die schon seit dem Start der App läuft, bleibt unerwähnt.
    @State private var wantsBoard = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Auf jedem iPhone genau im Querformat.
    private var isLandscape: Bool { verticalSizeClass == .compact }

    var body: some View {
        // Der feste Stapel trägt alles, was beim Drehen bestehen bleibt.
        ZStack { if isLandscape { bigClock } else { board } }
            .toolbarVisibility(isLandscape ? .hidden : .visible, for: .navigationBar)
            .alert(session.isTwoPlayer ? "Wie endet die Partie?" : "Partie aufgeben?", isPresented: $isEnding) {
                if session.isTwoPlayer {
                    ForEach(Side.allCases, id: \.self) { side in
                        Button("\(session.name(of: side)) gibt auf", role: .destructive) { session.resign(side) }
                    }
                    Button("Remis vereinbaren") { session.agreeDraw() }
                } else {
                    Button("Aufgeben", role: .destructive) { session.resign() }
                }
                Button("Weiterspielen", role: .cancel) {}
            }
            .sheet(isPresented: $isHandingOver) { HandoverView(session: session, settings: model.settings) }
            .promotionSheet($promotions) { session.play($0) }
            .onAppear {
                UIApplication.shared.isIdleTimerDisabled = true
                ScreenOrientation.allowLandscape(true)
                #if DEBUG
                if Demo.showsClock { ScreenOrientation.turn(to: .landscapeRight) }
                #endif
            }
            .onDisappear {
                // Bei einer Revanche ist schon die nächste Partie an der Reihe.
                guard model.session === session else { return }
                UIApplication.shared.isIdleTimerDisabled = false
                ScreenOrientation.allowLandscape(false)
                model.leaveGame()
            }
            .onChange(of: isLandscape) { _, isLandscape in if isLandscape { model.settings.hasSeenClockHint = true } }
            .onChange(of: scenePhase) { _, phase in session.setInBackground(phase == .background) }
            .onChange(of: model.hub.state) { _, state in
                if state.isConnected || state == .disconnected { wantsBoard = false }
            }
            .onChange(of: model.hub.isSettingUp) { _, isSettingUp in
                if isSettingUp, let boardInstruction { AccessibilityNotification.Announcement(boardInstruction).post() }
            }
            .sensoryFeedback(.success, trigger: model.hub.state.isConnected) { _, isConnected in isConnected }
    }

    private var bigClock: some View {
        ClockView(session: session,
                  left: Binding { clockLeft ?? session.playerSide } set: { clockLeft = $0 },
                  status: turnText, instruction: boardInstruction) {
            ScreenOrientation.turn(to: .portrait)
        }
    }

    private var board: some View {
        ScrollViewReader { scroll in
            content.onChange(of: coachHeight) {
                // Reicht der Platz auch mit kleinem Brett nicht, zählt die Nachricht, die der Spieler lesen will.
                guard isTalkOpen, roomForBoard < smallestBoard else { return }
                withAnimation(.page) { scroll.scrollTo("coach") }
            }
            .onChange(of: isTalkOpen) {
                // Zugeklappt oder geschlossen geht es am Brett weiter.
                guard !isTalkOpen else { return }
                withAnimation(.page) { scroll.scrollTo("top", anchor: .top) }
            }
        }
    }

    // MARK: - Platz für den Coach

    private var isTalkOpen: Bool { session.talk?.isOpen == true }
    private var widestBoard: CGFloat { max(0, viewport.width - 8) }
    private var smallestBoard: CGFloat { widestBoard * 0.7 }
    /// 36 Punkte sind die Abstände zwischen Spielerzeilen, Brett und Coach.
    private var roomForBoard: CGFloat { viewport.height - 2 * rowHeight - 36 - coachHeight }

    /// Spricht der Coach, macht das Brett Platz. Sonst läge gerade die Figur außerhalb des Bildes, um die es geht.
    private var boardWidth: CGFloat? {
        guard viewport != .zero else { return nil }
        guard session.talk != nil else { return hasAfterword ? smallestBoard : widestBoard }
        return min(widestBoard, max(smallestBoard, roomForBoard))
    }

    private var content: some View {
        @Bindable var settings = model.settings
        return ScrollView {
            VStack(spacing: 8) {
                playerRow(opponentSide, isThinking: session.phase == .opponentThinking && session.online == nil)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { rowHeight = $0 }
                    .padding(.horizontal, 16)
                    // Unter der Kopfleiste läge sonst der Name der einen Seite über „Weiß ist am Zug“.
                    .opacity(isRowUnderTitle ? 0 : 1)
                    .animation(.easeOut(duration: 0.15), value: isRowUnderTitle)
                    .id("top")
                BoardView(placement: shownPlacement, bottom: bottom, lastMove: isEarlier ? nil : session.game.lastMove?.move,
                          checkedKing: isEarlier ? nil : session.game.checkedKing, lit: model.hub.litSquares, annotation: annotation,
                          legalMoves: legalMoves,
                          // Nach dem Ende soll ein Wischen über das Brett die Seite rollen.
                          onMove: session.isEnded ? nil : move)
                    .boardFrame()
                    .frame(maxWidth: boardWidth ?? .infinity)
                    .padding(.horizontal, 4)
                    .animation(reduceMotion ? nil : .page, value: boardWidth)
                playerRow(session.playerSide, isThinking: false).padding(.horizontal, 16)
                below.padding(.horizontal, 16).padding(.top, 4)
            }
            .padding(.vertical, 4)
        }
        .scrollBounceBehavior(.basedOnSize)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { viewport = $0 }
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 12 } action: { _, value in isRowUnderTitle = value }
        .screen()
        .safeAreaBar(edge: .bottom) { actions }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { Text(turnText).font(.headline).accessibilityIdentifier("status") }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    // Mit dem Schalterstil der App zeigt iOS im Menü leere Zeilen mit Häkchen.
                    if !session.isEnded, session.online == nil {
                        if session.isTwoPlayer {
                            Picker("Live-Coach", selection: $settings.coachForTwo) {
                                ForEach(CoachAudience.allCases, id: \.self) { Text($0.title(ownSide: session.playerSide, name: session.name)).tag($0) }
                            }
                            .pickerStyle(.menu)
                        } else {
                            Toggle("Live-Coach", isOn: $settings.liveCoach).toggleStyle(.automatic)
                        }
                    }
                    if !session.isEnded { boardSwitch }
                    if session.canHandOver { handover }
                    if let online = session.online, session.game.moves.count >= 2, !session.isEnded {
                        Button { online.ask(for: .takeback) } label: {
                            Text("Zug zurücknehmen")
                            Text("Dein Gegner muss zustimmen")
                            Image(systemName: "arrow.uturn.backward")
                        }
                        .disabled(online.asked != nil)
                    }
                    // Auch bei eingeschalteter Ausrichtungssperre erreichbar.
                    if !session.isEnded { Button("Große Uhr", systemImage: "timer") { ScreenOrientation.turn(to: .landscapeRight) } }
                    if session.isEnded || session.phase == .settingUp {
                        Button("Brett drehen", systemImage: "arrow.up.arrow.down") { isFlipped.toggle() }
                    }
                    if !session.isEnded, session.online == nil {
                        Button(session.isTwoPlayer ? "Partie beenden" : "Aufgeben", systemImage: "flag", role: .destructive) { isEnding = true }
                            .disabled(session.game.moves.isEmpty)
                    }
                } label: { Image(systemName: "ellipsis") }
                    .accessibilityLabel("Mehr")
                    .tint(Color.ink)
            }
        }
    }

    // MARK: - Brett

    private var bottom: Side { isFlipped ? session.playerSide.opposite : session.playerSide }
    private var opponentSide: Side { session.playerSide.opposite }

    private var shownPlacement: Placement { session.coachBoard?.placement ?? session.game.placement }
    /// Der Coach zeigt gerade die Stellung vor dem letzten Zug.
    private var isEarlier: Bool { shownPlacement != session.game.placement }

    private var annotation: BoardAnnotation {
        session.coachBoard?.annotation ?? .none
    }

    private func legalMoves(_ square: Square) -> [ChessMove] {
        guard session.phase == .playerToMove else { return [] }
        return session.game.legalMoves(from: square)
    }

    private func move(_ from: Square, _ to: Square) {
        let options = legalMoves(from).filter { $0.to == to }
        if options.count > 1 { promotions = options } else if let move = options.first { session.play(move) }
    }

    // MARK: - Spieler

    @ViewBuilder private var handover: some View {
        if session.isTwoPlayer {
            Button { isHandingOver = true } label: {
                Text("Computer spielt weiter")
                Text("für Weiß oder Schwarz")
                Image(systemName: "desktopcomputer")
            }
        } else {
            Button { session.letHumanTakeOver() } label: {
                Text("Mensch spielt weiter")
                Text("anstelle des Computers")
                Image(systemName: "person.2")
            }
        }
    }

    /// Auf dem Bildschirm geht es auch mit Brett immer, deshalb wechselt man nur das Brett dazu oder weg.
    @ViewBuilder private var boardSwitch: some View {
        switch model.hub.state {
        case .connected, .reconnecting:
            Button { model.disconnectBoard() } label: {
                Text("Brett trennen")
                Text("und in der App weiterspielen")
                Image(systemName: "iphone")
            }
        default:
            if !wantsBoard {
                Button {
                    wantsBoard = true
                    model.connectBoard()
                } label: {
                    Text("Brett verbinden")
                    Text("und dort weiterspielen")
                    Image(systemName: "checkerboard.rectangle")
                }
            }
        }
    }

    private func playerRow(_ side: Side, isThinking: Bool) -> some View {
        HStack(spacing: 8) {
            SideDot(side: side)
            Text(session.name(of: side)).font(.body.weight(.medium)).lineLimit(1)
            if side == opponentSide, let rating = session.record.online?.opponentRating {
                Text(verbatim: "\(rating)").foregroundStyle(Color.inkMuted).monospacedDigit().accessibilityLabel("Wertung \(rating)")
            }
            if isThinking { ProgressView().controlSize(.small).accessibilityLabel("denkt nach") }
            Spacer(minLength: 8)
            CapturedPieces(placement: session.game.placement, by: side)
            ClockLabel(clock: session.clock, side: side)
        }
        .frame(minHeight: 32)
    }

    // MARK: - Unter dem Brett

    private var turnText: String {
        switch session.phase {
        case .settingUp: "Brett aufstellen"
        case .playerToMove where session.isTwoPlayer:
            (session.game.checkedKing == nil ? "" : "Schach, ") + "\(session.name(of: session.game.sideToMove)) ist am Zug"
        case .playerToMove: session.game.checkedKing == nil ? "Dein Zug" : "Schach, dein Zug"
        case .opponentThinking: session.online == nil ? "Gegner denkt" : "Gegner ist am Zug"
        case .connecting: "Verbinde mit Lichess"
        case .aborted: "Partie abgebrochen"
        case .coachInterrupts: "Kurze Pause"
        case .opponentFailed: "Gegner antwortet nicht"
        case .over(let outcome) where session.isTwoPlayer: outcome.winner.map { "\(session.name(of: $0)) gewinnt" } ?? "Remis"
        case .over(let outcome): outcome.title(for: session.playerSide)
        }
    }

    @ViewBuilder private var below: some View {
        VStack(alignment: .leading, spacing: 12) {
            boardMessage
            switch session.phase {
            case .settingUp: setup
            case .over: result
            case .aborted: aborted
            case .opponentFailed(let reason):
                HStack {
                    Text(reason).foregroundStyle(Color.inkMuted)
                    Spacer()
                    Button("Noch einmal") { session.retryOpponent() }.buttonStyle(.compact)
                }
            default:
                if session.online != nil, model.hub.state.isConnected, model.hub.isSettingUp {
                    note("Deine Uhr läuft beim Aufstellen weiter. Leuchtende Felder stimmen noch nicht.")
                } else if showsClockHint {
                    clockHint
                }
                if let online = session.online { OnlinePanel(online: online, name: session.name(of: opponentSide)) }
                CoachPanel(session: session, reminder: reminder)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { coachHeight = $0 }
                    .id("coach")
            }
            moves
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Wer schon gezogen hat, ist in der Partie und braucht keine Erinnerung mehr.
    private var reminder: Resolution? {
        guard !session.isTwoPlayer, session.record.continuedFrom == nil, !showsClockHint,
              !session.game.moves.contains(where: { $0.side == session.playerSide }) else { return nil }
        return model.progress.resolution()
    }

    private var showsClockHint: Bool { session.record.clock?.control != nil && !model.settings.hasSeenClockHint && session.talk == nil }

    /// Einmalig. Wer das iPhone dreht oder „Verstanden“ tippt, kennt die große Uhr.
    private var clockHint: some View {
        HStack(spacing: 12) {
            Text("Leg dein iPhone quer, dann zeigt es eine große Schachuhr.")
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Verstanden") { model.settings.hasSeenClockHint = true }.buttonStyle(.compact).fixedSize()
        }
        .padding(.leading, 16)
        .padding(.trailing, 12)
        .padding(.vertical, 8)
        .panel()
    }

    /// Beim Fortsetzen und nach dem Verbinden: Erst wenn die Figuren stehen, geht es weiter.
    private var setup: some View { note("Die Partie geht weiter, sobald alles richtig steht. Leuchtende Felder stimmen noch nicht.") }

    private func note(_ text: String) -> some View {
        Text(text).foregroundStyle(Color.inkMuted).fixedSize(horizontal: false, vertical: true)
    }

    /// Steht statt der Werkzeuge, die vor dem ersten Zug nichts bewirken.
    private var skipSetup: some View {
        Button("Auf dem Bildschirm weiterspielen") { session.finishSetup() }
            .buttonStyle(.secondary)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .bottomBar()
    }

    /// Der letzte Zug in Worten, darunter leise die ganze Zugfolge.
    @ViewBuilder private var moves: some View {
        if let last = session.game.lastMove {
            VStack(alignment: .leading, spacing: 12) {
                // Steht der Zug schon als Anweisung fürs echte Brett da, reicht das.
                if boardInstruction == nil {
                    MoveLabel(MoveWording(last), detail: session.name(of: last.side))
                }
                MoveStrip(game: session.game)
            }
        }
    }

    private var boardInstruction: String? {
        guard case .connected = model.hub.state else { return nil }
        if model.hub.isSettingUp {
            return BoardGuide.setupText(for: model.hub.status, on: model.hub.livePlacement, game: session.game)
        }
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
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                Text("Brett getrennt, verbinde neu").font(.subheadline).foregroundStyle(Color.led)
                    .frame(maxWidth: .infinity, alignment: .leading)
                // Beim Aufstellen steht dieser Weg schon in der Leiste unten.
                if !session.isEnded, session.phase != .settingUp { Button("Ohne Brett weiter") { model.disconnectBoard() }.buttonStyle(.compact) }
            }
        case .disconnected: EmptyView()
        case .scanning, .connecting, .bluetoothOff, .unauthorized:
            if wantsBoard, !session.isEnded {
                VStack(alignment: .leading, spacing: 8) {
                    BoardStatusRow()
                    if session.online != nil, !session.game.moves.isEmpty {
                        note("Danach stellst du die Figuren auf. Deine Uhr läuft dabei weiter.")
                    }
                }
            }
        }
    }

    /// Stand aus der Bibliothek, dort kommt die Auswertung an.
    private var record: GameRecord { model.gameLibrary[session.id] ?? session.record }

    private var hasAfterword: Bool {
        guard case .over = session.phase else { return false }
        return AfterGameTalk(record: record, progress: model.progress, nextOpponent: $nextOpponent).hasContent
    }

    private var evaluate: some View {
        MainBar(piece: Piece(session.playerSide, .king), title: "Partie auswerten", subtitle: "Fehler finden und verstehen", symbol: "chevron.right") {
            model.path = [.review(session.id)]
        }
    }

    private var result: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let text = session.record.resultText {
                Text(text).foregroundStyle(Color.inkMuted).fixedSize(horizontal: false, vertical: true)
            }
            // In der Leiste nähme sie bei sehr großer Schrift dem Text den Platz.
            if typeSize.isAccessibilitySize { evaluate }
            AfterGameTalk(record: record, progress: model.progress, nextOpponent: $nextOpponent)
            if session.record.online?.isGuest != true {
                Button(rematchTitle) { model.rematch(of: session.record, against: nextOpponent) }.buttonStyle(.secondary)
            }
        }
    }

    private var rematchTitle: String {
        if let online = session.record.online { return "Revanche gegen \(online.opponentName)" }
        if session.record.continuedFrom != nil { return "Noch einmal ab dieser Stellung" }
        return session.isTwoPlayer ? "Revanche mit getauschten Farben" : "Revanche mit \(session.playerSide.opposite == .white ? "Weiß" : "Schwarz")"
    }

    private var aborted: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Ihr habt noch nicht beide gezogen, deshalb zählt sie nicht.").foregroundStyle(Color.inkMuted).fixedSize(horizontal: false, vertical: true)
            MainBar(piece: Piece(.white, .knight), title: "Neue Partie", symbol: "chevron.right") { model.path = [.newGame(.online)] }
        }
    }

    // MARK: - Werkzeuge

    @ViewBuilder private var actions: some View {
        if session.phase == .settingUp {
            skipSetup
        } else if case .over = session.phase {
            // Bleibt in Reichweite, auch wenn der Coach nach der Partie noch etwas zu sagen hat.
            if !typeSize.isAccessibilitySize {
                evaluate
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .bottomBar()
            }
        } else if !session.isEnded {
            tools
        }
    }

    private var tools: some View {
        HStack(spacing: 8) {
            if let online = session.online {
                if session.canAbort {
                    tool("Abbrechen", "xmark", isEnabled: online.isConnected) { online.abort() }
                } else {
                    tool("Aufgeben", "flag", isEnabled: online.isSynced) { isEnding = true }
                }
                tool("Remis anbieten", "equal", isEnabled: online.isConnected && !session.canAbort && online.asked == nil) { online.ask(for: .draw) }
            } else {
                tool("Zurücknehmen", "arrow.uturn.backward", isEnabled: session.canTakeBack) { session.takeBack() }
            }
            if session.hasCoach {
                tool("Tipp", "lightbulb", isEnabled: session.phase == .playerToMove) { session.requestHint() }
            }
            tool("Drehen", "arrow.up.arrow.down", isEnabled: true) { isFlipped.toggle() }
        }
        // Wie in den Leisten von iOS: Die Schrift wächst nur, solange alle Beschriftungen gleich groß bleiben.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .bottomBar()
    }

    private func tool(_ title: String, _ symbol: String, isEnabled: Bool, action: @escaping () -> Void) -> some View {
        ToolButton(title: title, symbol: symbol, isEnabled: isEnabled, action: action)
    }
}

/// Farbe einer Seite neben ihrem Namen.
struct SideDot: View {
    var side: Side

    var body: some View {
        Circle()
            .fill(side == .white ? Color.white : .black)
            .strokeBorder(Color.inkMuted, lineWidth: 1)
            .frame(width: 14, height: 14)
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
