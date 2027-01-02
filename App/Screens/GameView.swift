import BoardLink
import ChessDomain
import Coach
import EngineKit
import PlaySession
import SwiftUI

struct GameView: View {
    let session: GameSession

    @Environment(AppModel.self) private var model
    /// Partie, in der der Nutzer das Brett umgedreht hat. In der nächsten liegt seine Seite wieder unten.
    @State private var flippedGame: UUID?
    /// Wessen Figuren unten liegen, solange sich das Brett mit jedem Zug mitdreht.
    @State private var seat: Side?
    @State private var isTurning = false
    @State private var touch = BoardTouch.none
    /// Zu wem Jess zuletzt sprach. Bleibt stehen, bis der Text ausgeblendet ist.
    @State private var reader: Side?
    @State private var farToolsHeight: CGFloat = 0
    @State private var promotions: [ChessMove] = []
    @State private var isResigning = false
    @State private var isSettlingOnDraw = false
    @State private var isSharing = false
    @State private var isHandingOver = false
    /// Titel in der Kopfleiste. Verschwindet er, behält er bis zuletzt seinen Text.
    @State private var shownTitle: String?
    @State private var titleSwaps = 0
    /// Nach der Partie mit dem Coach vereinbart, gilt schon für die Revanche.
    @State private var nextOpponent: OpponentConfig?
    /// Ändert sich, wenn unter der Antwort des Nutzers die des Coachs steht.
    @State private var replyHeight: CGFloat = 0
    @State private var viewport = CGSize.zero
    @State private var rowHeights: [Side: CGFloat] = [:]
    @State private var measuredHeadline: CGFloat = 0
    @State private var coachHeight: CGFloat = 0
    /// Was quer neben dem Brett für Jess und die Züge bleibt.
    @State private var columnHeight: CGFloat = 0
    @State private var talkPage = TalkPage()
    @State private var belowHeight: CGFloat = 0
    /// Was der Gegner vorschlägt oder ob er fehlt, soll ohne Rollen zu sehen sein.
    @State private var remoteHeight: CGFloat = 0
    /// Das andere iPhone fehlt so lange, dass es eine Meldung wert ist.
    @State private var nextStepsHeight: CGFloat = 0
    /// Wer auf der großen Uhr links steht. Ohne Tausch der Nutzer.
    @State private var clockLeft: Side?
    @State private var scrolled = Scrolled.none
    @State private var notice: Notice?
    /// In dieser Partie hat der Nutzer die Erinnerung an den Vorsatz weggeräumt.
    @State private var closedReminder: UUID?
    /// Wartet, bis sich die Anzeige ins Hochformat gedreht hat.
    @State private var afterTurning: (() -> Void)?
    /// Auf dem Weg zu einer anderen Seite, die hochkant gebaut ist.
    @State private var isLeaving = false
    /// Wie weit die Partie nach dem Öffnen dasteht. Bleibt am Ende, auch für die Revanche und nach der großen Uhr.
    @State private var entrance = GameEntrance.Step.waiting
    /// Zum Sieg hat sich das Brett auf den Tisch gelegt. Bleibt so, bis für die Revanche die Figuren wieder auf ihren Plätzen stehen.
    @State private var liesOnTable = false

    @Environment(\.dismiss) private var dismiss
    @Environment(\.isSearchingBoard) private var isSearching
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Dann zieht man höchstens noch am Brett. Der Gegner am anderen Gerät wartet nicht, bis hier ein Brett gefunden ist.
    private var isAway: Bool { scenePhase == .background || isSearching.wrappedValue && session.remote == nil }

    /// Was in dieser Partie zum ersten Mal vorkommt. Nicht hinter dem Fenster, in dem man das Brett verbindet.
    private var dueExplainer: Explainer? {
        entrance != .all || isSearching.wrappedValue || isLandscape || scenePhase != .active ? nil : session.explainer(seen: model.settings.explained)
    }

    /// Auf jedem iPhone genau im Querformat.
    private var isLandscape: Bool { verticalSizeClass == .compact }

    var body: some View {
        seated
            .alert(session.isTwoPlayer ? "Wer gibt auf?" : "Partie aufgeben?", isPresented: $isResigning) {
                if session.isTwoPlayer {
                    ForEach(Side.allCases, id: \.self) { side in
                        Button("\(session.name(of: side)) gibt auf", role: .destructive) { session.resign(side) }
                    }
                } else {
                    Button("Aufgeben", role: .destructive) { session.resign() }
                }
                Button("Weiterspielen", role: .cancel) {}
            } message: { Text("Die Partie ist damit zu Ende.") }
            .alert(session.isTwoPlayer ? "Remis vereinbaren?" : "Remis anbieten?", isPresented: $isSettlingOnDraw) {
                if session.isTwoPlayer {
                    Button("Remis vereinbaren") { session.agreeDraw() }
                } else {
                    Button("Remis anbieten", action: offerDraw)
                }
                Button("Weiterspielen", role: .cancel) {}
            } message: { Text(session.isTwoPlayer ? "Die Partie ist damit zu Ende." : "Nimmt dein Gegner an, ist die Partie zu Ende.") }
            .followsNearby(session, notice: $notice)
            .shareSheet(for: session.record, isPresented: $isSharing)
            .sheet(isPresented: $isHandingOver) { HandoverView(session: session, settings: model.settings) }
            .promotionSheet($promotions, far: isAcross ? bottom.opposite : nil) { session.play($0) }
            .onAppear {
                UIApplication.shared.isIdleTimerDisabled = true
                ScreenOrientation.allowLandscape(!needsPortrait)
                #if DEBUG
                AnimationCount.dropRepeatedStarts()
                #endif
            }
            .onDisappear {
                UIApplication.shared.isIdleTimerDisabled = false
                ScreenOrientation.allowLandscape(false)
                model.leaveGame()
            }
            .task {
                let start = ContinuousClock.now
                for mark in model.entrance.0.marks {
                    try? await Task.sleep(until: start + mark.time, clock: .continuous)
                    entrance = mark.step
                }
                #if DEBUG
                if Demo.isLandscape {
                    ScreenOrientation.allowLandscape(true)
                    ScreenOrientation.turn(to: .landscapeRight)
                }
                #endif
            }
            .task(id: dueExplainer) {
                // Erst soll die Partie dastehen, dann die Karte.
                guard let dueExplainer, (try? await Task.sleep(for: .milliseconds(600))) != nil else { return }
                model.explainer = dueExplainer
            }
            .onChange(of: model.explainer) { _, explainer in
                session.isExplaining = explainer != nil
            }
            // Wer am Brett schon zieht, braucht die Karte nicht mehr. Dahinter ginge die Partie sonst ungesehen weiter.
            .onChange(of: session.isExplaining) { _, isExplaining in if !isExplaining { model.explainer = nil } }
            .onChange(of: isAway) { _, isAway in session.setInBackground(isAway) }
            .onChange(of: session.id) {
                // Die Revanche läuft auf demselben Bildschirm. Was zur Partie davor gehörte, gilt nicht mehr.
                promotions = []
                nextOpponent = nil
                clockLeft = nil
                remoteHeight = 0
                notice = nil
                guard liesOnTable else { return }
                Task {
                    // Erst gehen die Figuren zurück, dann richtet sich das Brett auf. Wechseln die Farben, bleibt es dabei leer (`risesSoon`).
                    try? await Task.sleep(for: TurningBoard.rise)
                    liesOnTable = false
                }
            }
            .onChange(of: session.ending) { _, ending in if let ending, ending >= .table, session.isWonHere, !model.isAtBoard, !reduceMotion { liesOnTable = true } }
            .onChange(of: session.record.opponent == nil) { _, isTwoPlayer in notice = .handover(toComputer: isTwoPlayer ? nil : opponentSide) }
            .onChange(of: model.hub.isSettingUp) { _, isSettingUp in
                if isSettingUp, let boardInstruction { AccessibilityNotification.Announcement(boardInstruction).post() }
            }
            // Spürbar ist nur, was in der Partie passiert: ein Zug und ihr Ende.
            .sensoryFeedback(.impact(weight: .light), trigger: session.game.moves.count) { old, new in new > old }
            .modifier(GameFinale(session: session))
            .sensoryFeedback(.success, trigger: model.hub.state.isConnected) { _, isConnected in isConnected && !isSearching.wrappedValue }
    }

    // MARK: - Querformat

    /// Die Partie in der Lage, in der das Gerät gerade gehalten wird.
    private var turnable: some View {
        // Der feste Stapel trägt alles, was beim Drehen bestehen bleibt.
        ZStack { if isLandscape { landscape } else { board } }
            .toolbarVisibility(isLandscape ? .hidden : .visible, for: .navigationBar)
            // Ein Pfeil zurück sagt mitten in der Partie nicht, was aus ihr wird. Mit ihm entfällt das Wischen vom Rand, das beim Ziehen auf
            // der äußersten Linie versehentlich hinausführte. Nach dem Ende läse er sich als Weg zurück in die Partie.
            .navigationBarBackButtonHidden(entrance != .all || session.isEnded || !session.exits.isEmpty)
            .accessibilityAction(.escape) { if session.showsResult { leave { dismiss() } } }
            .onChange(of: isLandscape) { _, isLandscape in
                // Sonst stünde er nach dem Zurückdrehen noch einmal da.
                notice = nil
                guard isLandscape else {
                    // Das Hochformat beginnt wieder ganz oben.
                    scrolled = .none
                    return continueUpright()
                }
                // Wer das Gerät dreht, hat die große Uhr gefunden, auch ohne Karte.
                guard servesAsClock else { return }
                if model.explainer == .clock { model.explainer = nil } else { model.settings.explained.insert(.clock) }
            }
            .onChange(of: needsPortrait) { _, needsPortrait in ScreenOrientation.allowLandscape(!needsPortrait) }
    }

    /// Siehe `GameSession.servesAsClock`.
    private var servesAsClock: Bool { session.servesAsClock(isAtBoard: model.isAtBoard) }

    private var landscape: some View {
        let showsClock = session.showsClock(isAtBoard: model.isAtBoard)
        return ZStack {
            if showsClock { bigClock.compositingGroup().transition(.page).zIndex(1) } else { besideBoard.compositingGroup().transition(.page) }
        }
        .animation(.page, value: showsClock)
    }

    /// Fenster und andere Seiten sind hochkant gebaut. Nur bei der Karte zur Uhr ist das Drehen gerade die Antwort.
    private var needsPortrait: Bool {
        if let nearby = session.nearby, nearby.isGathering || nearby.conflict != nil { return true }
        if model.pairing != nil || model.packageOccasion != nil || model.explainer == .board { return true }
        // Der Auftritt ist für das Hochformat gemacht, erst danach dreht sich die Partie.
        return entrance != .all || isLeaving || afterTurning != nil || isSharing || isHandingOver || isSearching.wrappedValue
    }

    /// Öffnet etwas, das hochkant gebaut ist. Quer dreht sich erst die Anzeige, sonst käme das Fenster mitten in der Drehung.
    private func upright(_ action: @escaping () -> Void) {
        if isLandscape { afterTurning = action } else { action() }
    }

    private func leave(_ action: @escaping () -> Void) {
        isLeaving = isLandscape
        upright(action)
    }

    private func continueUpright() {
        guard afterTurning != nil else { return }
        Task {
            // So lange dreht iOS.
            try? await Task.sleep(for: .milliseconds(350))
            afterTurning?()
            afterTurning = nil
        }
    }

    private var bigClock: some View {
        ClockView(session: session,
                  left: Binding { clockLeft ?? session.playerSide } set: { clockLeft = $0 },
                  status: session.statusText, instruction: boardInstruction) {
            ScreenOrientation.turn(to: .portrait)
        }
    }

    /// Dieselben Teile wie hochkant, nur daneben statt darüber und darunter.
    private var besideBoard: some View {
        BesideBoard(startsWithText: model.isAtBoard) { side, tableWidth in
            turningBoard(maxTableWidth: tableWidth).frame(width: side)
        } column: {
            // Bei sehr großer Schrift bliebe zwischen festen Zeilen nichts übrig.
            let isLarge = typeSize.isAccessibilitySize
            VStack(spacing: 8) {
                VStack(spacing: 8) {
                    sideBar
                    if !isLarge { above }
                    ScrollViewReader { scroll in
                        ScrollView {
                            VStack(spacing: 8) {
                                if isLarge { above }
                                below.padding(.top, 4)
                                if isLarge, showsPlayers, !isListening { nearRow.modifier(Supporting(isShown: hasStage)).transition(.rearranged) }
                            }
                            .padding(.bottom, 8)
                            .animation(reduceMotion ? nil : .rearrange, value: arrangement)
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { columnHeight = $0 }
                        .onChange(of: coachHeight) {
                            // Wie hochkant gehen die älteren Nachrichten, sobald es eng wird. Sonst rollte das Kreuz oben in der Blase aus dem Bild.
                            let fits = coachHeight + 12 <= columnHeight
                            var page = talkPage
                            page.update(count: session.talk?.messages.count ?? 0, fits: fits)
                            guard page == talkPage else { return talkPage = page }
                            guard isCoachTalking, isLarge || !fits else { return }
                            withAnimation(.page) { scroll.scrollTo("coach", anchor: .top) }
                        }
                    }
                    if !isLarge, showsPlayers, !isListening { nearRow.modifier(Supporting(isShown: hasStage)).transition(.rearranged) }
                }
                .notice($notice)
                if !isListening { actions.modifier(Supporting(isShown: hasStage)).transition(.rearranged) }
            }
            .animation(reduceMotion ? nil : .rearrange, value: isListening)
        }
        .screen()
    }

    /// Erklärt Jess etwas, zählt quer jede Zeile: Der Status rückt in die Zeile oben. Werkzeuge und Spielerzeilen machen
    /// Platz, denn was jetzt hilft, bietet Jess selbst an, und die Uhr steht.
    private var isListening: Bool { isTalkOpen && session.boardTask == nil }

    @ViewBuilder private var above: some View {
        if showsHeadline, !isListening { headline.padding(.bottom, 4).transition(.rearranged) }
        if showsPlayers, !isListening { farRow.modifier(Supporting(isShown: hasStage)).transition(.rearranged) }
    }

    /// Was hochkant in der Kopfleiste steht.
    private var sideBar: some View {
        HStack(spacing: 4) {
            if !session.exits.isEmpty {
                exitMenu.menuStyle(.button).buttonStyle(.compact)
            } else if !session.showsResult {
                Button("Zurück", systemImage: "chevron.left") { leave { dismiss() } }.buttonStyle(.round)
            }
            Text(session.statusText).font(.headline).accessibilityIdentifier("status").lineLimit(1).minimumScaleFactor(0.7)
                .swaps(with: marksTurn && !isListening || showsHeadline && session.boardTask == nil && !isListening ? nil : session.statusText, alignment: .center)
                .frame(maxWidth: .infinity)
                .animation(.fade, value: session.statusText)
            // Kommt wie hochkant erst mit dem Ergebnis.
            if !session.isEnded || session.showsResult, GameFilm.exists(for: session.record) {
                Button("Teilen", systemImage: "square.and.arrow.up") { upright { isSharing = true } }.buttonStyle(.round)
            }
            moreMenu.menuStyle(.button).buttonStyle(.round)
            if session.showsResult {
                Button("Schließen", systemImage: "xmark") { leave { dismiss() } }.buttonStyle(.round).padding(.leading, 8)
            }
        }
        // Wie in der Kopfleiste von iOS wächst die Schrift hier nicht mit.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private var board: some View {
        ScrollViewReader { scroll in
            content.onChange(of: coachHeight) {
                let count = session.talk?.messages.count ?? 0
                var page = talkPage
                page.update(count: count, fits: isCoachInView)
                // Ohne das Ältere wird neu gemessen. Erst dann steht fest, ob noch etwas rollen muss.
                guard page == talkPage else { return talkPage = page }
                guard isCoachTalking, !isCoachInView else { return }
                // Bei sehr großer Schrift reicht der Platz auch für die neueste Nachricht allein nicht. Dann zählt sie, denn der Spieler will sie lesen.
                let last = count - 1, isTooLong = coachHeight > viewport.height && last > 0
                withAnimation(.page) { scroll.scrollTo(isTooLong ? CoachPanel.place(ofMessage: last) : "coach", anchor: isTooLong ? .top : nil) }
            }
            .onChange(of: session.talk == nil) { _, isOver in
                // Der Coach hat Vorrang vor einem Hinweis, der auf seinen Knöpfen läge.
                guard isOver else { return notice = nil }
                // Danach geht es am Brett weiter.
                withAnimation(.page) { scroll.scrollTo("top", anchor: .top) }
            }
            .onChange(of: session.showsResult) { withAnimation(.page) { scroll.scrollTo("top", anchor: .top) } }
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
    private var isCoachTalking: Bool { session.talk != nil || session.remark != nil || session.offersSilence }
    /// Wo sonst der Coach spricht, steht etwas zum Gegner am anderen Gerät. An der gemessenen Höhe wäre es erst zu erkennen, wenn die
    /// letzte Zug schon verschoben ist, dann blitzte er noch einmal unter den Werkzeugen auf.
    private var isRemoteTalking: Bool {
        if let online = session.online { return OnlinePanel.hasNews(of: online) }
        if let nearby = session.nearby { return NearbyPanel.hasNews(of: nearby, in: session) }
        return false
    }
    /// Am echten Brett zeigt sie, was zu tun ist, nach dem Ende überall das Ergebnis.
    private var showsHeadline: Bool { model.isAtBoard || session.showsResult }
    private var headlineHeight: CGFloat { showsHeadline ? measuredHeadline : 0 }

    private var sizing: BoardSizing {
        if session.showsResult { return .over }
        if model.isAtBoard { return .atBoard }
        if isTalkOpen { return .talking }
        return isCoachTalking || isRemoteTalking ? .sharing : .playing
    }

    /// Höhe, die Überschrift, Spielerzeilen und das brauchen, was mit dem Brett zusammen zu sehen sein soll.
    private var takenHeight: CGFloat {
        // Der Coach nach der Partie schaut nur mit seinen ersten Zeilen hervor.
        if session.showsResult { return headlineHeight + nextStepsHeight + 32 + (hasAfterword ? 80 : 0) }
        // Am anderen Gerät kann der Gegner etwas vorschlagen, während der Coach spricht.
        let below = isCoachTalking ? coachHeight + (isRemoteTalking ? remoteHeight + 12 : 0) : model.isAtBoard ? belowHeight : max(64, remoteHeight)
        // 36 Punkte sind die Abstände zwischen Spielerzeilen, Brett und Coach, mit Überschrift darüber einer mehr.
        return headlineHeight + (showsFarTools ? farToolsHeight + 8 : 0) + (showsPlayers ? Side.allCases.reduce(0) { $0 + rowHeights[$1, default: 32] } : 0) + (model.isAtBoard && showsPlayers ? 44 : 36) + below
    }

    /// Was der Coach sagt, passt samt Knöpfen neben das Brett.
    private var isCoachInView: Bool { boardWidth.map { $0 <= viewport.height - takenHeight } ?? true }

    private var boardWidth: CGFloat? { viewport == .zero ? nil : sizing.width(in: viewport, beside: takenHeight) }

    /// Alles, wovon abhängt, was wo steht. Ändert sich etwas davon, bewegt sich der ganze Bildschirm in einem Zug.
    private struct Arrangement: Equatable {
        var game: UUID
        var boardWidth: CGFloat?
        var talk: CoachTalk?
        var talkPage: TalkPage
        var remark: CoachRemark?
        var reminder: Resolution?
        var isEnded, isRemoteTalking, isCoachReacting, offersSilence, showsPlayers, showsHeadline, hintFailed, isAcross: Bool
    }

    private var arrangement: Arrangement {
        Arrangement(game: session.id, boardWidth: boardWidth, talk: session.talk, talkPage: talkPage, remark: session.remark, reminder: reminder, isEnded: session.showsResult,
                    isRemoteTalking: isRemoteTalking, isCoachReacting: session.isCoachReacting, offersSilence: session.offersSilence, showsPlayers: showsPlayers, showsHeadline: showsHeadline, hintFailed: session.hintFailed, isAcross: isAcross)
    }

    private var content: some View {
        let title = shownTitle ?? session.statusText
        return ScrollView {
            VStack(spacing: 8) {
                VStack(spacing: 8) {
                    if showsHeadline {
                        // Titel und Satz gehören zusammen, darunter beginnt etwas Neues.
                        headline.padding(.bottom, 16).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measuredHeadline = $0 }
                            .modifier(Supporting(isShown: entrance >= .rest))
                            .transition(.rearranged)
                    }
                    if showsFarTools {
                        tools(for: bottom.opposite).rotationEffect(.degrees(180))
                            // Nicht zu dicht an „Beenden“ und „Mehr“, die Hand kommt von der anderen Seite.
                            .padding(.top, 8)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { farToolsHeight = $0 }
                            .modifier(Supporting(isShown: hasStage))
                            .transition(.rearranged)
                    }
                    if showsPlayers {
                        farRow
                            // Unter der Kopfleiste läge sonst der Name der einen Seite über „Weiß ist am Zug“.
                            .opacity(scrolled == .all ? 0 : 1)
                            .animation(.fade, value: scrolled)
                            .modifier(Supporting(isShown: hasStage))
                            .transition(.rearranged)
                    }
                }
                .padding(.horizontal, 16)
                turningBoard(maxTableWidth: maxTableWidth)
                    .frame(maxWidth: boardWidth ?? .infinity)
                    .modifier(BoardArrival(hasArrived: entrance >= .board, way: model.entrance.0.way, start: model.entrance.from, maxTableWidth: maxTableWidth))
                    .padding(.horizontal, 4)
                if showsPlayers { nearRow.padding(.horizontal, 16).modifier(Supporting(isShown: hasStage)).transition(.rearranged) }
                below.padding(.horizontal, 16).padding(.top, session.showsResult ? 8 : 4).modifier(Supporting(isShown: entrance >= .rest))
            }
            .padding(.vertical, 4)
            // Samt Abstand, sonst rollt die Überschrift ein Stück unter die Kopfleiste und wird unscharf.
            .id("top")
            // Beim Öffnen misst sich die Seite erst aus. Bewegte sich das mit, schrumpfte das Brett, während sie hereinfährt.
            .animation(reduceMotion || entrance != .all ? nil : .rearrange, value: arrangement)
        }
        .scrollBounceBehavior(.basedOnSize)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { viewport = $0 }
        .onScrollGeometryChange(for: Scrolled.self) { [height = headlineHeight] geometry in
            let offset = geometry.contentOffset.y + geometry.contentInsets.top - 12
            return offset <= 0 ? .none : offset <= height ? .headline : .all
        } action: { _, value in scrolled = value }
        .screen()
        .notice($notice, farLift: showsFarTools ? farToolsHeight + 4 : 0)
        .safeAreaBar(edge: .bottom) {
            // Für die Revanche so spät wie die Spielerzeilen, sonst schiene die Leiste durch das alte Ergebnis.
            actions.modifier(Supporting(isShown: hasStage, delay: liesOnTable ? 0.32 : 0))
        }
        .navigationBarTitleDisplayMode(.inline)
        // Nicht am Titel selbst: Nimmt iOS ihn aus der Leiste, erführe er dort nichts mehr.
        .onChange(of: showsTitle ? session.statusText : nil, initial: true) { old, new in
            guard let new else { return }
            // War keiner zu sehen, gibt es keinen, der erst gehen müsste. Dann bekommt dasselbe Feld nur einen neuen Text.
            withAnimation(old == nil ? nil : .fade) {
                shownTitle = new
                if old != nil { titleSwaps += 1 }
            }
        }
        .toolbar {
            if entrance == .all, !session.exits.isEmpty { ToolbarItem(placement: .topBarLeading) { exitMenu } }
            ToolbarItem(placement: .principal) {
                // Ganz leer nähme iOS das Feld aus der Leiste und spielte das Ausblenden erst nach, wenn wieder ein Titel kommt.
                ZStack {
                    // Hält den Platz des längsten Titels. Sonst spränge der alte beim Wechsel zur Seite, bevor er ausgeblendet ist. Nach dem Ende steht rechts ein Knopf mehr.
                    if !session.showsResult { Text(verbatim: "Gegner wartet auf dich").font(.headline).hidden() }
                    // Bis die Partie steht, ohne Text: In der Kopfleiste läsen ihn die Bedienungshilfen trotz `accessibilityHidden` schon vor.
                    Text(entrance == .all ? title : "").font(.headline).accessibilityIdentifier("status").id(titleSwaps).transition(.swap)
                }
                    // Neben „Beenden“ bleibt auf dem kleinsten iPhone für den längsten Titel gerade nicht genug.
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    // Nur die Deckkraft, sonst blendete der alte Text noch aus, während das Feld schon wieder erscheint.
                    .animation(.fade) { $0.opacity(showsTitle && entrance == .all ? 1 : 0) }
                    .accessibilityHidden(!showsTitle)
            }
            if entrance == .all {
                // Kommt erst mit dem Ergebnis.
                if !session.isEnded || session.showsResult { ShareToolbarItem(record: session.record, isSharing: $isSharing) }
                ToolbarItem(placement: .topBarTrailing) { moreMenu }
                if session.showsResult { CloseToolbarItem { dismiss() } }
            }
        }
    }

    /// Alle Wege aus der laufenden Partie. Der Pfeil sagt, dass die Wahl erst folgt, und jede Zeile, was aus der Partie wird.
    private var exitMenu: some View {
        Menu {
            ForEach(session.exits) { exit in
                Button(role: exit.kind == .resign ? .destructive : nil) { leave(by: exit.kind) } label: {
                    Text(exit.title)
                    Text(exit.detail)
                    Image(systemName: exit.kind.symbol)
                }
                .disabled(!exit.isEnabled)
                // Darunter ist die Partie vorbei.
                if exit.kind == .later { Divider() }
            }
        } label: {
            HStack(spacing: 4) {
                Text("Beenden")
                Image(systemName: "chevron.down").font(.caption.weight(.semibold)).accessibilityHidden(true)
            }
        }
        .tint(Color.ink)
        .accessibilityLabel("Beenden")
        .accessibilityHint("Zeigt, wie du die Partie unterbrechen oder beenden kannst")
    }

    /// Was man für diese Partie einstellt: womit Jess hilft und was zu hören ist, wie sie aussieht, wo und mit wem es weitergeht.
    private var moreMenu: some View {
        Menu {
            Section {
                if !session.isEnded, session.remote == nil || session.hasCoach { coachSwitch }
                if !session.isEnded, !session.readable.isEmpty { readAloud }
            }
            // Mit dem Schalterstil der App zeigt iOS im Menü leere Zeilen, in der Auswahl für zwei auch noch gesperrt.
            .toggleStyle(.automatic)
            Section { viewOptions }.toggleStyle(.automatic)
            Section {
                if !session.isEnded { deviceSwitch }
                if let remote = session.remote, session.nearby?.place != .there, canAskForTakeBack {
                    Button { session.takeBack() } label: {
                        Text("Zug zurücknehmen")
                        Text(session.nearby?.waitReason ?? "Dein Gegner muss zustimmen")
                        Image(systemName: "arrow.uturn.backward")
                    }
                    .disabled(remote.asked != nil || !remote.isConnected)
                }
                // Wer nur zusieht, führt am Brett nichts aus.
                if !session.isEnded, session.nearby?.place != .there { boardSwitch }
                if session.canHandOver { handover }
            }
        } label: { Image(systemName: "ellipsis") }
            .accessibilityLabel("Mehr")
            .tint(Color.ink)
    }

    @ViewBuilder private var viewOptions: some View {
        // Auch bei eingeschalteter Ausrichtungssperre erreichbar.
        if isLandscape {
            Button("Hochkant anzeigen", systemImage: "iphone") { ScreenOrientation.turn(to: .portrait) }
        } else if !session.isEnded {
            Button(servesAsClock ? "Große Schachuhr" : "Quer anzeigen", systemImage: servesAsClock ? "timer" : "iphone.landscape") { ScreenOrientation.turn(to: .landscapeRight) }
        }
        if sharesScreen, !session.isEnded { seatOptions }
        // Dreht es sich von selbst, läge es gleich wieder wie zuvor.
        if !followsTurn || session.isEnded {
            Button("Brett drehen", systemImage: "arrow.up.arrow.down") {
                if followsTurn { seat = bottom.opposite } else { flippedGame = isFlipped ? nil : session.id }
            }
        }
        if model.isAtBoard {
            let settings = model.settings
            Button(settings.showsBoardIn3D ? "Brett flach zeigen" : "Brett in 3D zeigen", systemImage: settings.showsBoardIn3D ? "view.2d" : "view.3d") {
                settings.showsBoardIn3D.toggle()
            }
        }
    }

    /// In einem eigenen Menü, sonst passte „Mehr“ nicht mehr ganz auf kleine iPhones.
    private var seatOptions: some View {
        Menu {
            Picker("Ihr sitzt", selection: Bindable(model.settings).seating) { ForEach(Seating.allCases, id: \.self) { Text($0.title).tag($0) } }
                .pickerStyle(.inline)
                .labelsVisibility(.hidden)
            if model.settings.seating == .beside { Toggle("Brett dreht sich mit", isOn: turnsBoard) }
        } label: { Label("Ihr sitzt", systemImage: "person.2") }
    }

    private var turnsBoard: Binding<Bool> {
        let settings = model.settings
        return Binding { settings.turnsBoard } set: {
            // Wer es abstellt, will, dass es so liegen bleibt, wie es gerade liegt.
            let side = bottom
            seat = side
            flippedGame = $0 || side == session.playerSide ? nil : session.id
            settings.turnsBoard = $0
            notice = .boardTurns($0)
        }
    }

    private func leave(by kind: GameExit.Kind) {
        switch kind {
        case .later: leave { dismiss() }
        case .draw: if let remote = session.remote { remote.ask(for: .draw) } else { isSettlingOnDraw = true }
        case .resign: isResigning = true
        case .abort: session.online?.abort()
        }
    }

    private func offerDraw() {
        let offered = Notice.drawOffered
        notice = offered
        Task {
            // Eine Antwort im selben Augenblick wirkte, als hätte er gar nicht überlegt.
            switch await session.offerDraw(pause: .seconds(1.5)) {
            case .declined: notice = .drawDeclined
            case .unanswered: notice = .drawUnanswered
            case .accepted, nil: if notice == offered { notice = nil }
            }
        }
    }

    @ViewBuilder private var coachSwitch: some View {
        if session.isTwoPlayer {
            Picker("Live-Coach", selection: coachForTwo) {
                ForEach(CoachAudience.allCases, id: \.self) { Text($0.title(ownSide: session.playerSide, name: session.name)).tag($0) }
            }
            .pickerStyle(.menu)
        } else {
            Toggle(isOn: liveCoach) {
                Text("Live-Coach")
                if let left = session.messagesLeft(for: session.playerSide) { Text(HelpText.messagesLeft(left)) }
            }
            .disabled(session.messagesLeft(for: session.playerSide) == 0)
        }
    }

    // Ein Menü schließt sich beim Wählen. Erst der Hinweis danach zeigt, dass die Wahl angekommen ist.

    private var liveCoach: Binding<Bool> {
        let settings = model.settings
        return Binding { settings.liveCoach } set: {
            settings.liveCoach = $0
            session.liveCoachChanged()
            notice = .liveCoach($0)
        }
    }

    private var coachForTwo: Binding<CoachAudience> {
        let settings = model.settings
        return Binding { settings.coachForTwo } set: {
            settings.coachForTwo = $0
            session.liveCoachChanged()
            notice = .liveCoach($0, ownSide: session.playerSide, name: session.name)
        }
    }

    // MARK: - Brett

    private func turningBoard(maxTableWidth: CGFloat) -> some View {
        // Nach dem Ende soll ein Wischen über das Brett die Seite rollen. Dreht es sich, träfe der Finger ein anderes Feld, als er sieht, auch einer, der schon darauf liegt.
        let onMove: ((Square, Square) -> Void)? = session.isEnded || isTurning ? nil : { move($0, $1) }
        return TurningBoard(board: BoardView(placement: shownPlacement, bottom: bottom, lastMove: lastMove,
                                             checkedKing: isEarlier ? nil : session.game.checkedKing, lit: looksBack ? [] : model.hub.litSquares, annotation: annotation, keepsPieces: true,
                                             legalMoves: legalMoves,
                                             onMove: onMove, onRefused: explain, facesBoth: isAcross, onTouch: { touch = $0 }),
                            isOnTable: isOnTable, maxTableWidth: maxTableWidth, fallen: fallenKing, risesSoon: liesOnTable && !session.isEnded)
            .allowsHitTesting(!isTurning)
    }

    private var isFlipped: Bool { flippedGame == session.id }
    private var bottom: Side {
        if followsTurn { return seat ?? session.sideToFace(from: session.playerSide) }
        return isFlipped ? session.playerSide.opposite : session.playerSide
    }
    private var opponentSide: Side { session.playerSide.opposite }

    // MARK: - Zu zweit an diesem Bildschirm

    private var sharesScreen: Bool { session.sharesScreen(isAtBoard: model.isAtBoard) }
    private var followsTurn: Bool { sharesScreen && model.settings.seating == .beside && model.settings.turnsBoard }
    private var isAcross: Bool { sharesScreen && model.settings.seating == .across }

    private struct TurnWish: Equatable {
        var game: UUID
        var side: Side?
        var touch: BoardTouch
    }

    private var turnWish: TurnWish { TurnWish(game: session.id, side: followsTurn ? session.sideToFace(from: bottom) : nil, touch: touch) }

    /// Dieselbe Ansicht, das Brett richtet sich danach, wer wie davor sitzt.
    private var seated: some View {
        turnable
            .task(id: turnWish) { await followTurn() }
            .onChange(of: bottom) { isTurning = true }
            .task(id: bottom) {
                // Der Rest der Drehung ist nur noch Ausklingen. Dreht es sich schon wieder zurück, gibt erst die neue Drehung das Brett frei.
                guard (try? await Task.sleep(for: .seconds(0.45))) != nil else { return }
                isTurning = false
            }
            .onChange(of: session.addressee, initial: true) { _, side in if let side { reader = side } }
            .onChange(of: session.id) { seat = nil }
            // Wie es beim Nebeneinander lag, sagt nichts darüber, wer gegenüber wo sitzt.
            .onChange(of: model.settings.seating) { flippedGame = nil }
            // Das Brett entsteht dabei neu, gewählt ist darauf nichts mehr.
            .onChange(of: isLandscape) { touch = .none }
    }

    /// Dreht das Brett zu dem, der zieht.
    private func followTurn() async {
        let wish = turnWish
        guard let side = wish.side else { return seat = nil }
        guard seat != nil else { return seat = side }
        // Wer schon zieht, kommt ohne aus. Hat er nur gewählt, überlegt er vielleicht noch.
        guard side != seat, wish.touch != .dragged else { return }
        if !isTalkOpen { guard (try? await Task.sleep(for: wish.touch == .chosen ? .seconds(3) : session.turnPause)) != nil else { return } }
        seat = side
    }

    /// Gegenüber könnte den Status in der Kopfleiste nur einer lesen. Da steht bei den Namen, wer am Zug ist.
    private var marksTurn: Bool { isAcross && session.phase == .playerToMove }

    /// Wer gegenüber sitzt, hat dieselben Werkzeuge vor sich. Quer liegen sie für beide gleich nah neben dem Brett.
    private var showsFarTools: Bool { isAcross && !session.showsResult && !isLandscape }

    /// Am echten Brett sieht es aus wie dort. Sonst liegt es wie auf der Startseite da, bis die Seite steht, und wird dann flach zum Ziehen.
    private var isOnTable: Bool { model.isAtBoard && model.settings.showsBoardIn3D || (entrance < .turn || liesOnTable) && !reduceMotion }
    private var maxTableWidth: CGFloat { viewport == .zero ? .infinity : viewport.width * TableBoard.share }

    private var fallenKing: FallenKing? {
        session.doomedKing.map { king in
            // Schon wenn sich das Brett hinlegt, treten die übrigen zurück. Erst im Fallen flackerte es gerade im wichtigsten Moment.
            let isStaged = session.ending.map { $0 >= .table } ?? false && !session.showsResult
            return FallenKing(square: king, isDown: session.fallenKing != nil, spotlight: isStaged ? [king, session.game.lastMove?.move.to ?? king] : nil)
        }
    }

    /// Was zum Spielen da ist, geht zum Sieg, sobald das Brett seinen Auftritt hat.
    private var hasStage: Bool { entrance >= .rest && !(session.isWonHere && session.ending.map { $0 >= .table } ?? false) }

    private var shownPlacement: Placement { session.coachBoard?.placement ?? session.game.placement }
    /// Der Zug, der zur gezeigten Stellung geführt hat.
    private var lastMove: ChessMove? {
        guard isEarlier else { return session.game.lastMove?.move }
        return session.lookedBackMove.flatMap { Placement(fen: $0.fenAfter) == shownPlacement ? $0.move : nil }
    }
    /// Der Coach zeigt gerade die Stellung vor dem letzten Zug.
    private var isEarlier: Bool { shownPlacement != session.game.placement }

    /// Zu sehen ist die Stellung vor dem Gegnerzug, gezogen wird erst danach wieder.
    private var looksBack: Bool { session.talk?.looksBack == true }

    private var annotation: BoardAnnotation {
        session.coachBoard?.annotation ?? .none
    }

    private func legalMoves(_ square: Square) -> [ChessMove] {
        guard session.phase == .playerToMove, !looksBack else { return [] }
        return session.game.legalMoves(from: square)
    }

    private func move(_ from: Square, _ to: Square) {
        let options = legalMoves(from).filter { $0.to == to }
        // Sonst stünde der Grund noch da, wenn der richtige Zug schon gespielt ist.
        notice = nil
        if options.count > 1 { promotions = options } else if let move = options.first { session.play(move) }
    }

    private func explain(_ from: Square, _ to: Square?) {
        if let nearby = session.nearby, nearby.place == .there, !session.isEnded { return notice = .movesElsewhere(nearby.deviceDative) }
        guard session.phase == .playerToMove, !isEarlier, !looksBack, let refusal = MoveRefusal(from: from, to: to, in: session.game) else { return }
        notice = .refusal(refusal, isForFarSide: isAcross && session.game.sideToMove != bottom)
    }

    // MARK: - Am echten Brett

    private var headline: some View {
        let task = session.boardTask
        return BoardHeadline(title: task?.title ?? session.statusText, detail: task?.detail ?? session.statusDetail, isTask: task != nil,
                             // Zieht der Gegner, während die Meldung des Coachs noch steht, darf sie nicht unter dem Finger wegrutschen.
                             reservesSpace: !isTalkOpen && !session.showsResult, isWin: session.isWonHere && session.showsResult, isBeside: isLandscape && !isTalkOpen)
    }

    /// Steht der Status schon groß darunter, bleibt die Kopfleiste leer, bis er aus dem Bild gerollt ist.
    private var showsTitle: Bool {
        if marksTurn { return false }
        guard showsHeadline else { return true }
        return scrolled == .all || scrolled == .none && session.boardTask != nil
    }

    /// Am echten Brett sieht man die geschlagenen Figuren und weiß, wer mitspielt. Nur die Uhr und der Gegner am anderen Gerät fehlen dort.
    /// Nach dem Ende sagt die Überschrift, wer gewonnen hat und wie. Erklärt der Coach etwas, gehört ihm der Platz.
    private var showsPlayers: Bool {
        !session.showsResult && (session.clock.control != nil || session.remote != nil || !model.isAtBoard && !isTalkOpen)
    }

    private var isSettingUp: Bool { session.phase == .settingUp || model.hub.state.isConnected && model.hub.isSettingUp }

    // MARK: - Spieler

    @ViewBuilder private var handover: some View {
        if session.isTwoPlayer {
            Button { upright { isHandingOver = true } } label: {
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

    /// Eine Partie zu zweit liegt mal an einem, mal an zwei Geräten.
    @ViewBuilder private var deviceSwitch: some View {
        if let nearby = session.nearby {
            // Schaut man nur zu und das andere Gerät fehlt, holt man sie besser her, als auf es zu warten.
            let offer: ContactNote.Offer = nearby.place == .apart || nearby.place == .there && !nearby.isConnected ? .together : .apart
            Button { if offer == .together { session.playHere() } else { session.playApart() } } label: {
                Text(offer.title)
                Text(offer == .together ? nearby.togetherNote : nearby.apartNote)
                Image(systemName: offer.symbol)
            }
        } else if session.record.canBeShared {
            Button { upright { model.share(session, as: stayingSide) } } label: {
                Text(ContactNote.Offer.apart.title)
                Text("Ein zweites Gerät kommt dazu")
                Image(systemName: ContactNote.Offer.apart.symbol)
            }
        }
    }

    /// Wer vermutlich an diesem Gerät bleibt: der, dem es gehört.
    private var stayingSide: Side { Side.allCases.first { session.record.names?[$0] != nil && session.record.names?[$0] == PlayerNames.tidy(model.settings.ownName) } ?? session.playerSide }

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
            Button { upright { isSearching.wrappedValue = true } } label: {
                Text("Zum Bluetooth-Schachbrett wechseln")
                Text("und dort weiterspielen")
                Image(.physicalBoard)
            }
        }
    }

    // Die Namen stehen bei ihren Figuren, auch wenn das Brett gedreht ist.
    private var farRow: some View { row(bottom.opposite).rotationEffect(.degrees(isAcross ? 180 : 0)) }
    private var nearRow: some View { row(bottom) }

    private func row(_ side: Side) -> some View {
        ZStack {
            playerRow(side, isThinking: side == opponentSide && session.phase == .opponentThinking && session.remote == nil).id(side).transition(.swap)
        }
        .animation(.page, value: side)
    }

    private func playerRow(_ side: Side, isThinking: Bool) -> some View {
        HStack(spacing: 8) {
            SideDot(side: side)
            VStack(alignment: .leading, spacing: 0) {
                Text(session.name(of: side)).font(.body.weight(.medium)).lineLimit(1)
                if side == opponentSide, let nearby = session.nearby {
                    // Immer da, denn dass alles gut ist, sähe man sonst nirgends.
                    Group {
                        // Spielt er am selben Gerät, ist keine Verbindung im Spiel und damit auch kein Punkt.
                        if nearby.place == .here { Text(nearby.contactTitle) } else { ConnectedLabel(nearby.contact) }
                    }
                    .font(.footnote).foregroundStyle(Color.inkMuted).fixedSize(horizontal: false, vertical: true)
                }
            }
            if side == opponentSide, let rating = session.record.online?.opponentRating {
                Text(verbatim: "\(rating)").foregroundStyle(Color.inkMuted).monospacedDigit().accessibilityLabel("Wertung \(rating)")
            }
            if marksTurn, side == session.game.sideToMove { TurnMark() }
            if isThinking { ProgressView().controlSize(.small).accessibilityLabel("denkt nach") }
            Spacer(minLength: 8).layoutPriority(-2)
            // Name und Uhr gehen vor.
            CapturedPieces(placement: session.game.placement, by: side).layoutPriority(-1)
            ClockLabel(clock: session.clock, side: side)
        }
        .frame(minHeight: 32)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { rowHeights[side] = $0 }
    }

    // MARK: - Unter dem Brett

    @ViewBuilder private var below: some View {
        VStack(alignment: .leading, spacing: 12) {
            boardMessage
            switch session.phase {
            case .settingUp: setup
            case .over where session.showsResult: result.transition(.rearranged)
            case .aborted: aborted.transition(.rearranged)
            case .opponentFailed(let reason):
                HStack {
                    Text(reason).foregroundStyle(Color.inkMuted)
                    Spacer()
                    Button("Noch einmal") { session.retryOpponent() }.buttonStyle(.compact)
                }
            default:
                if session.online != nil, isSettingUp {
                    note("Deine Uhr läuft beim Aufstellen weiter.")
                }
                // Eine leere Gruppe bekäme im Stapel trotzdem ihren Abstand.
                if session.online != nil || session.nearby != nil {
                    Group {
                        if let online = session.online { OnlinePanel(online: online, name: session.name(of: opponentSide)) }
                        if let nearby = session.nearby { NearbyPanel(session: session, nearby: nearby, name: session.name(of: opponentSide)) }
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { remoteHeight = $0 }
                    .modifier(Supporting(isShown: hasStage))
                    .transition(.rearranged)
                }
                CoachPanel(session: session, reminder: reminder, closeReminder: { closedReminder = session.id }, turnOffLiveCoach: { liveCoach.wrappedValue = false }, page: talkPage)
                    .rotationEffect(.degrees(isAcross && reader == bottom.opposite ? 180 : 0))
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { coachHeight = $0 }
                    .id("coach")
                    .modifier(Supporting(isShown: hasStage))
                    .transition(.rearranged)
            }
            // Beim Aufstellen hilft er nicht, nach dem Ende zählt das Ergebnis. Spricht der Coach gleich oder meldet sich
            // der Gegner, schaute er nur halb unter den Werkzeugen hervor.
            if !session.showsResult, !isSettingUp, !isCoachTalking, !session.isCoachReacting, !isRemoteTalking { lastMoveInWords.modifier(Supporting(isShown: hasStage)).transition(.rearranged) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { belowHeight = $0 }
    }

    /// Wer schon gezogen hat, ist in der Partie und braucht keine Erinnerung mehr.
    private var reminder: Resolution? {
        guard closedReminder != session.id, !session.isTwoPlayer, !session.record.startsFromPosition,
              session.nearby.flatMap({ NearbyPanel.helpNote(for: $0, in: session) }) == nil, !session.game.moves.contains(where: { $0.side == session.playerSide }) else { return nil }
        return model.progress.resolution()
    }

    /// Beim Fortsetzen und nach dem Verbinden: Erst wenn die Figuren stehen, geht es weiter.
    private var setup: some View { note("Die Partie geht weiter, sobald alles richtig steht.") }

    private func note(_ text: String) -> some View {
        Text(text).foregroundStyle(Color.inkMuted).fixedSize(horizontal: false, vertical: true)
    }

    /// Derselbe Weg wie unter „Mehr“. Steht statt der Werkzeuge, die vor dem ersten Zug nichts bewirken.
    private var skipSetup: some View {
        Button("Zum Bildschirm wechseln") { model.disconnectBoard() }
            .buttonStyle(.secondary)
            .inActionBar(isLandscape)
    }

    /// Alle Züge in Kürzeln stehen erst in der Analyse, in der Partie half die Zeile niemandem weiter.
    @ViewBuilder private var lastMoveInWords: some View {
        // Am echten Brett steht er schon groß darüber.
        if !model.isAtBoard, let last = session.game.lastMove { MoveLabel(MoveWording(last), detail: session.name(of: last.side)) }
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
                Text("Bluetooth-Schachbrett getrennt, wird neu verbunden").font(.subheadline)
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
            leave { model.path = [.review(session.id, closes: true)] }
        }
    }

    /// Erst die zwei Wege, die es jetzt gibt, dann der Coach: Ihn darf man übergehen.
    private var result: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(spacing: 8) {
                evaluate
                if session.remote != nil, let nearby = session.nearby {
                    // Einen Vorschlag des Gegners zeigt die Karte darunter.
                    if nearby.place == .apart, nearby.isConnected, nearby.offer == nil, nearby.asked == nil {
                        Button(rematchTitle) { nearby.ask(for: .rematch) }.buttonStyle(.secondary)
                    }
                    NearbyPanel(session: session, nearby: nearby, name: session.name(of: opponentSide))
                } else if session.record.online?.isGuest != true {
                    Button(rematchTitle) { model.rematch(of: session.record, against: nextOpponent) }.buttonStyle(.secondary)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { nextStepsHeight = $0 }
            if GameFilm.isWorthShowing(session.record) { FilmTile(record: session.record, delay: session.isWonHere ? .seconds(Confetti.duration + 0.5) : .seconds(0.5)) { upright { isSharing = true } } }
            if hasAfterword { VStack(alignment: .leading, spacing: 16) { afterword } }
        }
    }

    private var rematchTitle: String {
        if let name = session.record.remoteName { return "Revanche gegen \(name)" }
        if session.record.startsFromPosition { return "Noch einmal ab dieser Stellung" }
        return session.isTwoPlayer ? "Revanche mit getauschten Farben" : "Revanche mit \(session.playerSide.opposite == .white ? "Weiß" : "Schwarz")"
    }

    private var aborted: some View {
        MainBar(piece: Piece(.white, .knight), title: "Neue Partie") { leave { model.path = [.newGame(.online)] } }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { nextStepsHeight = $0 }
    }

    // MARK: - Werkzeuge

    @ViewBuilder private var actions: some View {
        if session.phase == .settingUp {
            skipSetup
        } else if !session.showsResult, session.remote == nil || session.hasCoach {
            tools(for: showsFarTools ? bottom : nil).inActionBar(isLandscape)
        }
    }

    /// Nur, was beim Überlegen des nächsten Zugs hilft. Was man einmal einstellt, steht unter „Mehr“, was die Partie beendet, oben links.
    /// `side`: für wen, wenn ihr euch gegenübersitzt und jeder eigene hat.
    private func tools(for side: Side?) -> some View {
        HStack(spacing: 8) {
            // Am anderen Gerät ist es nur eine Bitte und steht unter „Mehr“.
            if session.remote == nil {
                // Sein Platz bleibt frei, sonst schiebt sich der Tipp darüber.
                ZStack {
                    Color.clear.frame(maxWidth: .infinity).frame(height: 1)
                    if !coachOffersTakeBack {
                        tool("Zurücknehmen", "arrow.uturn.backward", isEnabled: session.canTakeBack) { session.takeBack() }.transition(.opacity)
                    }
                }
            }
            if session.hasCoach {
                tool(hintTitle(for: side), "lightbulb", isEnabled: canRequestHint(for: side)) { session.requestHint() }
            }
        }
        .animation(.fade, value: coachOffersTakeBack)
        // Wie in den Leisten von iOS: Die Schrift wächst nur, solange alle Beschriftungen gleich groß bleiben.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    /// Mit Höchstzahl steht da, was noch übrig ist. Ist alles verbraucht, lässt sich nur der letzte Tipp noch einmal ansehen.
    private func hintTitle(for side: Side?) -> String {
        let left = if let side { session.hintsLeft(for: side) } else { session.hintsLeft }
        guard let left, left > 0 || !canRequestHint(for: side) else { return "Tipp" }
        return HelpText.hints(left)
    }

    private func canRequestHint(for side: Side?) -> Bool { session.canRequestHint && (side == nil || side == session.game.sideToMove) }

    private var readAloud: some View {
        let settings = model.settings, offered = session.readable
        let selection = Binding { settings.readAloud.intersection(offered) } set: {
            settings.readAloud = settings.readAloud.choosing($0, of: offered)
            notice = .readAloud($0, of: offered)
        }
        return Picker("Ansagen", systemImage: selection.wrappedValue.isEmpty ? "speaker.slash" : "speaker.wave.2", selection: selection) {
            ForEach(offered.choices, id: \.self) { Text($0.title(of: offered)).tag($0) }
        }
        .pickerStyle(.menu)
    }

    /// Vor dem eigenen ersten Zug gibt es nichts zurückzunehmen.
    private var canAskForTakeBack: Bool { !session.isEnded && session.game.moves.count >= 2 }

    private var coachOffersTakeBack: Bool { isTalkOpen && session.talk?.kind == .mistake }

    private func tool(_ title: String, _ symbol: String, isEnabled: Bool, action: @escaping () -> Void) -> some View {
        ToolButton(title: title, symbol: symbol, isEnabled: isEnabled, action: action)
    }
}

/// Steht gegenüber bei dem, der am Zug ist, so grün wie die laufende Seite der Schachuhr.
private struct TurnMark: View {
    var body: some View {
        Text("am Zug").font(.footnote.weight(.semibold)).foregroundStyle(.white).fixedSize()
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Color.active, in: .capsule)
    }
}

private extension View {
    /// Hochkant die Leiste am unteren Rand, quer das Ende der Spalte neben dem Brett.
    @ViewBuilder func inActionBar(_ isBeside: Bool) -> some View {
        if isBeside { self } else { padding(.horizontal, 16).padding(.vertical, 8).bottomBar() }
    }
}

/// Geschlagene Figuren einer Seite und ihr Materialvorsprung, in derselben Zeichnung wie auf dem Brett.
struct CapturedPieces: View {
    var placement: Placement
    var by: Side

    private static let initial: [(PieceKind, count: Int, value: Int)] = [(.queen, 1, 9), (.rook, 2, 5), (.bishop, 2, 3), (.knight, 2, 3), (.pawn, 8, 1)]
    private static let size: CGFloat = 24, inset: CGFloat = 4
    /// In der Zeichnung ist ringsum Luft, deshalb rücken sie zusammen.
    private static let gap: CGFloat = -4

    var body: some View {
        let captured = Self.initial.map { kind, count, _ in (kind: kind, count: max(0, count - self.count(kind, by.opposite))) }.filter { $0.count > 0 }
        let lead = material(by) - material(by.opposite)
        HStack(spacing: 8) {
            if !captured.isEmpty {
                let width = Self.width(of: captured)
                // Neben langen Namen und der Uhr reicht der Platz nicht immer, dann lässt sich die Reihe wischen.
                ScrollView(.horizontal) { pieces(captured) }
                    .scrollIndicators(.hidden)
                    .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                    .frame(minWidth: min(width, 96), maxWidth: width)
                    .fixedSize(horizontal: false, vertical: true)
                    .background(FieldPiece.field(under: by.opposite))
                    .clipShape(.rect(cornerRadius: 8, style: .continuous))
            }
            if lead > 0 { Text("+\(lead)").font(.subheadline).monospacedDigit().foregroundStyle(Color.inkMuted).fixedSize() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(lead > 0 ? "\(lead) Bauerneinheiten Vorsprung" : "")
        .accessibilityHidden(lead <= 0)
    }

    /// Gleiche stehen dicht hintereinander, verschiedene mit Abstand.
    private static func step(_ kind: PieceKind) -> CGFloat { size * (kind == .pawn ? 0.5 : 0.64) }

    private static func width(of captured: [(kind: PieceKind, count: Int)]) -> CGFloat {
        captured.reduce(2 * inset + gap * CGFloat(captured.count - 1)) { $0 + size + step($1.kind) * CGFloat($1.count - 1) }
    }

    private func pieces(_ captured: [(kind: PieceKind, count: Int)]) -> some View {
        HStack(spacing: Self.gap) {
            ForEach(captured, id: \.kind) { kind, count in
                HStack(spacing: Self.step(kind) - Self.size) {
                    ForEach(0..<count, id: \.self) { _ in
                        Image(Piece(by.opposite, kind).imageName).resizable().frame(width: Self.size, height: Self.size)
                    }
                }
            }
        }
        .padding(.horizontal, Self.inset)
        .padding(.vertical, 2)
    }

    private func count(_ kind: PieceKind, _ side: Side) -> Int { placement.pieces.count { $0.piece == Piece(side, kind) } }
    private func material(_ side: Side) -> Int { Self.initial.reduce(0) { $0 + count($1.0, side) * $1.value } }
}
