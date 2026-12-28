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
    /// Ändert sich, wenn unter der Antwort des Nutzers die des Coachs steht.
    @State private var replyHeight: CGFloat = 0
    @State private var viewport = CGSize.zero
    @State private var rowHeight: CGFloat = 32
    @State private var measuredHeadline: CGFloat = 0
    @State private var coachHeight: CGFloat = 0
    @State private var belowHeight: CGFloat = 0
    /// Was der Gegner vorschlägt oder ob er fehlt, soll ohne Rollen zu sehen sein.
    @State private var remoteHeight: CGFloat = 0
    @State private var nextStepsHeight: CGFloat = 0
    /// Wer auf der großen Uhr links steht. Ohne Tausch der Nutzer.
    @State private var clockLeft: Side?
    @State private var scrolled = Scrolled.none

    @Environment(\.isSearchingBoard) private var isSearching
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Niemand kann ziehen, also läuft keine Zeit. Der Gegner am anderen Gerät wartet nicht, bis hier ein Brett gefunden ist.
    private var isAway: Bool { scenePhase == .background || isSearching.wrappedValue && session.remote == nil }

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
                AnimationCount.dropRepeatedStarts()
                if Demo.showsClock { ScreenOrientation.turn(to: .landscapeRight) }
                #endif
            }
            .onDisappear {
                // Bei einer Revanche ist schon die nächste Partie an der Reihe.
                guard model.session === session else { return }
                model.narrator.follow(nil)
                UIApplication.shared.isIdleTimerDisabled = false
                ScreenOrientation.allowLandscape(false)
                model.leaveGame()
            }
            .onChange(of: narration, initial: true) { _, new in model.narrator.follow(new) }
            .onChange(of: isLandscape) { _, isLandscape in if isLandscape { model.settings.hasSeenClockHint = true } }
            .onChange(of: isAway) { _, isAway in session.setInBackground(isAway) }
            .onChange(of: model.hub.isSettingUp) { _, isSettingUp in
                if isSettingUp, let boardInstruction { AccessibilityNotification.Announcement(boardInstruction).post() }
            }
            .sensoryFeedback(.success, trigger: model.hub.state.isConnected) { _, isConnected in isConnected && !isSearching.wrappedValue }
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
                guard session.talk != nil, roomForBoard < smallestBoard else { return }
                withAnimation(.page) { scroll.scrollTo("coach") }
            }
            .onChange(of: session.talk == nil) { _, isOver in
                // Danach geht es am Brett weiter.
                guard isOver else { return }
                withAnimation(.page) { scroll.scrollTo("top", anchor: .top) }
            }
            .onChange(of: session.isEnded) { withAnimation(.page) { scroll.scrollTo("top", anchor: .top) } }
            .onChange(of: replyHeight) {
                // Sonst läge gerade das Vereinbarte außerhalb des Bildes.
                withAnimation(.page) { scroll.scrollTo(AfterGameTalk.reply) }
            }
        }
    }

    // MARK: - Platz für Überschrift und Coach

    /// Wie weit der Inhalt unter der Kopfleiste liegt.
    private enum Scrolled { case none, headline, all }

    private var isTalkOpen: Bool { session.talk?.isOpen == true }
    private var fullWidth: CGFloat { max(0, viewport.width - 8) }
    /// Mit echtem Brett hat man die Stellung schon vor sich, dann zählt die Überschrift.
    private var widestBoard: CGFloat { fullWidth * (model.isAtBoard ? 0.8 : 1) }
    private var smallestBoard: CGFloat { fullWidth * (model.isAtBoard ? 0.5 : 0.7) }
    /// Am echten Brett zeigt sie, was zu tun ist, nach dem Ende überall das Ergebnis.
    private var showsHeadline: Bool { model.isAtBoard || session.isEnded }
    private var headlineHeight: CGFloat { showsHeadline ? measuredHeadline : 0 }
    /// 36 Punkte sind die Abstände zwischen Spielerzeilen, Brett und Coach, mit Überschrift darüber einer mehr.
    private var roomForBoard: CGFloat {
        // Zur Erinnerung vor dem ersten Zug gehört, was der Gegner gerade gezogen hat.
        let below = session.talk != nil ? coachHeight : reminder != nil || model.isAtBoard ? belowHeight : max(64, remoteHeight)
        return viewport.height - headlineHeight - (showsPlayers ? 2 * rowHeight : 0) - (model.isAtBoard && showsPlayers ? 44 : 36) - below
    }

    /// Spricht der Coach, macht das Brett Platz. Sonst läge gerade die Figur außerhalb des Bildes, um die es geht.
    private var boardWidth: CGFloat? {
        guard viewport != .zero else { return nil }
        if session.isEnded { return finalBoardWidth }
        guard session.talk != nil || reminder != nil || model.isAtBoard || remoteHeight > 0 else { return widestBoard }
        return min(widestBoard, max(smallestBoard, roomForBoard))
    }

    /// So breit wie Überschrift und Knöpfe. Kleiner nur, damit beide Wege ohne Rollen zu sehen sind und der Coach darunter mit
    /// seinen ersten Zeilen hervorschaut.
    private var finalBoardWidth: CGFloat {
        let room = viewport.height - headlineHeight - nextStepsHeight - 32 - (hasAfterword ? 80 : 0)
        return min(viewport.width - 32, max(fullWidth * 0.5, room))
    }

    private var content: some View {
        @Bindable var settings = model.settings
        return ScrollView {
            VStack(spacing: 8) {
                VStack(spacing: 8) {
                    if showsHeadline {
                        // Titel und Satz gehören zusammen, darunter beginnt etwas Neues.
                        headline.padding(.bottom, 16).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measuredHeadline = $0 }
                            // Beim Schließen des Coachs gleitet das Brett nach unten, sie muss mit. Beim Öffnen rückt beides sofort hoch.
                            .animation(reduceMotion || session.talk != nil ? nil : .page, value: session.talk == nil)
                    }
                    if showsPlayers {
                        playerRow(opponentSide, isThinking: session.phase == .opponentThinking && session.remote == nil)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { rowHeight = $0 }
                            // Unter der Kopfleiste läge sonst der Name der einen Seite über „Weiß ist am Zug“.
                            .opacity(scrolled == .all ? 0 : 1)
                            .animation(.easeOut(duration: 0.15), value: scrolled)
                    }
                }
                .padding(.horizontal, 16)
                BoardView(placement: shownPlacement, bottom: bottom, lastMove: isEarlier ? nil : session.game.lastMove?.move,
                          checkedKing: isEarlier ? nil : session.game.checkedKing, lit: model.hub.litSquares, annotation: annotation,
                          legalMoves: legalMoves,
                          // Nach dem Ende soll ein Wischen über das Brett die Seite rollen.
                          onMove: session.isEnded ? nil : { move($0, $1) })
                    .boardFrame()
                    .frame(maxWidth: boardWidth ?? .infinity)
                    .padding(.horizontal, 4)
                    .animation(reduceMotion ? nil : .page, value: boardWidth)
                if showsPlayers { playerRow(session.playerSide, isThinking: false).padding(.horizontal, 16) }
                below.padding(.horizontal, 16).padding(.top, session.isEnded ? 8 : 4)
            }
            .padding(.vertical, 4)
            // Samt Abstand, sonst rollt die Überschrift ein Stück unter die Kopfleiste und wird unscharf.
            .id("top")
            .animation(reduceMotion ? nil : .page, value: session.isEnded)
        }
        .scrollBounceBehavior(.basedOnSize)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { viewport = $0 }
        .onScrollGeometryChange(for: Scrolled.self) { [height = headlineHeight] geometry in
            let offset = geometry.contentOffset.y + geometry.contentInsets.top - 12
            return offset <= 0 ? .none : offset <= height ? .headline : .all
        } action: { _, value in scrolled = value }
        .screen()
        .safeAreaBar(edge: .bottom) { actions }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(turnText).font(.headline).accessibilityIdentifier("status")
                    .opacity(showsTitle ? 1 : 0)
                    .animation(.easeOut(duration: 0.15), value: showsTitle)
                    .accessibilityHidden(!showsTitle)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    // Mit dem Schalterstil der App zeigt iOS im Menü leere Zeilen mit Häkchen.
                    if !session.isEnded, session.remote == nil {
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
                    if let remote = session.remote, canAskForTakeBack {
                        Button { remote.ask(for: .takeback) } label: {
                            Text("Zug zurücknehmen")
                            Text("Dein Gegner muss zustimmen")
                            Image(systemName: "arrow.uturn.backward")
                        }
                        .disabled(remote.asked != nil || !remote.isConnected)
                    }
                    // Auch bei eingeschalteter Ausrichtungssperre erreichbar.
                    if !session.isEnded { Button("Große Schachuhr", systemImage: "timer") { ScreenOrientation.turn(to: .landscapeRight) } }
                    Button("Brett drehen", systemImage: "arrow.up.arrow.down") { isFlipped.toggle() }
                    if !session.isEnded, session.remote == nil {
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

    // MARK: - Am echten Brett

    private var headline: some View {
        let task = boardTask
        return BoardHeadline(title: task?.title ?? turnText, detail: task?.detail ?? headlineDetail, isTask: task != nil,
                             reservesSpace: session.talk == nil && !session.isEnded)
    }

    private var headlineDetail: String? {
        switch session.phase {
        case .over: return session.record.resultText
        case .aborted: return "Ihr habt noch nicht beide gezogen, deshalb zählt sie nicht."
        case _ where model.hub.isShowingAdvice: return "Der gezeigte Zug leuchtet auf deinem Brett."
        case .settingUp: return nil
        default:
            guard let last = session.game.lastMove else { return session.phase == .playerToMove ? "Zieh auf deinem Brett." : nil }
            return "Zuletzt: \(MoveWording(last).text)"
        }
    }

    private var boardTask: BoardTask? {
        // Nach dem Ende zählt das Ergebnis. Den letzten Zug des Gegners zeigen die LEDs und das Brett darunter.
        guard case .connected = model.hub.state, !session.isEnded else { return nil }
        if model.hub.isSettingUp {
            return BoardGuide.setupTask(for: model.hub.status, on: model.hub.livePlacement, game: session.game)
        }
        return BoardGuide.task(for: model.hub.status, game: session.game)
    }

    /// Steht der Status schon groß darunter, bleibt die Kopfleiste leer, bis er aus dem Bild gerollt ist.
    private var showsTitle: Bool {
        guard showsHeadline else { return true }
        return scrolled == .all || scrolled == .none && boardTask != nil
    }

    /// Am echten Brett sieht man die geschlagenen Figuren und weiß, wer mitspielt. Nur die Uhr und der Gegner am anderen Gerät fehlen dort.
    /// Nach dem Ende sagt die Überschrift, wer gewonnen hat und wie.
    private var showsPlayers: Bool { !session.isEnded && (!model.isAtBoard || session.clock.control != nil || session.remote != nil) }

    private var isSettingUp: Bool { session.phase == .settingUp || model.hub.state.isConnected && model.hub.isSettingUp }

    /// `nil`, solange nichts angesagt wird. Beim Aufbauen hat der letzte Zug noch nichts zu bedeuten.
    private var narration: Narration? {
        let parts = model.settings.readAloud.intersection(session.readable)
        return !parts.isEmpty && session.phase != .settingUp && !model.hub.isSettingUp ? session.narration.only(parts) : nil
    }

    // MARK: - Spieler

    @ViewBuilder private var handover: some View {
        if session.isTwoPlayer {
            Button { isHandingOver = true } label: {
                Text("An Computer übergeben")
                Text("Er spielt eine Seite weiter")
                Image(systemName: GameKind.computer.symbol)
            }
        } else {
            Button { session.letHumanTakeOver() } label: {
                Text("An Mensch übergeben")
                Text("Ihr spielt zu zweit weiter")
                Image(systemName: "person.2")
            }
        }
    }

    /// Auf dem Bildschirm geht es auch mit Brett immer, deshalb wechselt man nur das Brett dazu oder weg.
    @ViewBuilder private var boardSwitch: some View {
        switch model.hub.state {
        case .connected, .reconnecting:
            Button { model.disconnectBoard() } label: {
                Text("Zum Bildschirm wechseln")
                Text("und in der App weiterspielen")
                Image(systemName: "iphone")
            }
        default:
            Button { isSearching.wrappedValue = true } label: {
                Text("Zu physischem Brett wechseln")
                Text("und dort weiterspielen")
                Image(systemName: "checkerboard.rectangle")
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
        // Erst nachziehen, dann bist du dran.
        if case .playerToMove = session.phase, case .executeOpponentMove = model.hub.status, model.hub.state.isConnected, !model.hub.isSettingUp,
           let last = session.game.lastMove, session.isTwoPlayer || last.side != session.playerSide {
            return "\(session.isTwoPlayer ? session.name(of: last.side) : "Gegner") hat gezogen"
        }
        return switch session.phase {
        case .settingUp: "Brett aufstellen"
        case .playerToMove where session.isTwoPlayer:
            (session.game.checkedKing == nil ? "" : "Schach, ") + "\(session.name(of: session.game.sideToMove)) ist am Zug"
        case .playerToMove: session.game.checkedKing == nil ? "Dein Zug" : "Schach, dein Zug"
        case .opponentThinking: session.remote == nil ? "Gegner denkt" : "Gegner ist am Zug"
        case .connecting: "Lichess wird verbunden"
        case .aborted: "Partie abgebrochen"
        case .coachInterrupts: isTalkOpen ? "Gegner wartet auf dich" : "Gegner wartet kurz"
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
                if session.online != nil, isSettingUp {
                    note("Deine Uhr läuft beim Aufstellen weiter.")
                } else if showsClockHint {
                    clockHint
                }
                // Eine leere Gruppe bekäme im Stapel trotzdem ihren Abstand.
                if session.remote != nil {
                    Group {
                        if let online = session.online { OnlinePanel(online: online, name: session.name(of: opponentSide)) }
                        if let nearby = session.nearby { NearbyPanel(session: session, nearby: nearby, name: session.name(of: opponentSide)) }
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { remoteHeight = $0 }
                }
                CoachPanel(session: session, reminder: reminder)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { coachHeight = $0 }
                    .id("coach")
            }
            // Beim Aufstellen hilft sie nicht, nach dem Ende steht die ganze Zugfolge in der Auswertung.
            if !session.isEnded, !isSettingUp { moves }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { belowHeight = $0 }
    }

    /// Wer schon gezogen hat, ist in der Partie und braucht keine Erinnerung mehr.
    private var reminder: Resolution? {
        guard !session.isTwoPlayer, !session.record.startsFromPosition, !showsClockHint,
              !session.game.moves.contains(where: { $0.side == session.playerSide }) else { return nil }
        return model.progress.resolution()
    }

    private var showsClockHint: Bool { session.record.clock?.control != nil && !model.settings.hasSeenClockHint && session.talk == nil }

    /// Einmalig. Wer das iPhone dreht oder „Verstanden“ tippt, kennt die große Uhr.
    private var clockHint: some View {
        HStack(spacing: 12) {
            Text("Leg dein Gerät quer, dann zeigt es eine große Schachuhr.")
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
    private var setup: some View { note("Die Partie geht weiter, sobald alles richtig steht.") }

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
                // Am echten Brett steht er schon groß darüber.
                if !model.isAtBoard {
                    MoveLabel(MoveWording(last), detail: session.name(of: last.side))
                }
                MoveStrip(game: session.game)
            }
        }
    }

    /// In einem Satz, für die große Uhr und VoiceOver.
    private var boardInstruction: String? {
        guard case .connected = model.hub.state else { return nil }
        if model.hub.isSettingUp {
            return BoardGuide.setupText(for: model.hub.status, on: model.hub.livePlacement, game: session.game)
        }
        return BoardGuide.text(for: model.hub.status, game: session.game)
    }

    /// Die Verbindung zum Brett ist abgerissen.
    @ViewBuilder private var boardMessage: some View {
        if case .reconnecting = model.hub.state {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                Text("Physisches Brett getrennt, wird neu verbunden").font(.subheadline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                // Beim Aufstellen steht dieser Weg schon in der Leiste unten.
                if !session.isEnded, session.phase != .settingUp { Button("Ohne Brett weiter") { model.disconnectBoard() }.buttonStyle(.compact) }
            }
        }
    }

    /// Stand aus der Bibliothek, dort kommt die Auswertung an.
    private var record: GameRecord { model.gameLibrary[session.id] ?? session.record }

    private var hasAfterword: Bool {
        guard case .over = session.phase else { return false }
        return afterword.hasContent
    }

    private var afterword: AfterGameTalk {
        AfterGameTalk(record: record, progress: model.progress, nextOpponent: $nextOpponent, replyHeight: $replyHeight)
    }

    private var evaluate: some View {
        MainBar(piece: Piece(session.playerSide, .king), title: "Partie auswerten", subtitle: "Fehler finden und verstehen", symbol: "magnifyingglass") {
            model.path = [.review(session.id, closes: true)]
        }
    }

    /// Erst die zwei Wege, die es jetzt gibt, dann der Coach: Ihn darf man übergehen.
    private var result: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(spacing: 8) {
                evaluate
                if let nearby = session.nearby {
                    // Einen Vorschlag des Gegners zeigt die Karte darunter.
                    if nearby.isConnected, nearby.offer == nil, nearby.asked == nil {
                        Button(rematchTitle) { nearby.ask(for: .rematch) }.buttonStyle(.secondary)
                    }
                    NearbyPanel(session: session, nearby: nearby, name: session.name(of: opponentSide))
                } else if session.record.online?.isGuest != true {
                    Button(rematchTitle) { model.rematch(of: session.record, against: nextOpponent) }.buttonStyle(.secondary)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { nextStepsHeight = $0 }
            if hasAfterword { VStack(alignment: .leading, spacing: 16) { afterword } }
        }
    }

    private var rematchTitle: String {
        if let name = session.record.remoteName { return "Revanche gegen \(name)" }
        if session.record.startsFromPosition { return "Noch einmal ab dieser Stellung" }
        return session.isTwoPlayer ? "Revanche mit getauschten Farben" : "Revanche mit \(session.playerSide.opposite == .white ? "Weiß" : "Schwarz")"
    }

    private var aborted: some View {
        MainBar(piece: Piece(.white, .knight), title: "Neue Partie") { model.path = [.newGame(.online)] }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { nextStepsHeight = $0 }
    }

    // MARK: - Werkzeuge

    @ViewBuilder private var actions: some View {
        if session.phase == .settingUp {
            skipSetup
        } else if !session.isEnded {
            tools
        }
    }

    private var tools: some View {
        HStack(spacing: 8) {
            if let remote = session.remote {
                if let online = session.online, session.canAbort {
                    tool("Abbrechen", "xmark", isEnabled: online.isConnected) { online.abort() }
                } else {
                    // Am zweiten iPhone muss die Aufgabe ankommen, Lichess nimmt sie auch später.
                    tool("Aufgeben", "flag", isEnabled: session.nearby == nil ? remote.isSynced : remote.isConnected && !session.game.moves.isEmpty) { isEnding = true }
                }
                tool("Remis anbieten", "equal", isEnabled: remote.isConnected && session.game.moves.count >= 2 && remote.asked == nil) { remote.ask(for: .draw) }
            } else {
                // Sein Platz bleibt frei, sonst schieben sich die anderen Werkzeuge darüber.
                ZStack {
                    Color.clear.frame(maxWidth: .infinity).frame(height: 1)
                    if !coachOffersTakeBack {
                        tool("Zurücknehmen", "arrow.uturn.backward", isEnabled: session.canTakeBack) { session.takeBack() }.transition(.opacity)
                    }
                }
            }
            if session.hasCoach {
                tool("Tipp", "lightbulb", isEnabled: session.phase == .playerToMove) { session.requestHint() }
            }
            if !session.readable.isEmpty { readAloud }
        }
        .animation(.easeOut(duration: 0.15), value: coachOffersTakeBack)
        // Wie in den Leisten von iOS: Die Schrift wächst nur, solange alle Beschriftungen gleich groß bleiben.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .bottomBar()
    }

    private var readAloud: some View {
        let settings = model.settings, offered = session.readable
        let selection = Binding { settings.readAloud.intersection(offered) } set: { settings.readAloud = settings.readAloud.choosing($0, of: offered) }
        return ToolMenu(title: "Ansagen", symbol: selection.wrappedValue.isEmpty ? "speaker.slash" : "speaker.wave.2",
                        options: offered.choices, selection: selection) { $0.title(of: offered) }
    }

    /// Vor dem eigenen ersten Zug gibt es nichts zurückzunehmen.
    private var canAskForTakeBack: Bool { !session.isEnded && session.game.moves.count >= 2 }

    private var coachOffersTakeBack: Bool { isTalkOpen && session.talk?.kind == .mistake }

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
                        Text(move.side == .white ? "\(move.number)." : "\(move.number)…").foregroundStyle(Color.inkMuted).padding(.leading, index == 0 ? 0 : 6)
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
