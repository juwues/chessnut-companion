import Analysis
import ChessDomain
import Coach
import EngineKit
import PlaySession
import SwiftUI

/// Vollständige Analyse: zum Nachschlagen und Ausprobieren. Alles zu einem Zug passt ohne Rollen auf den Bildschirm, das Brett bleibt immer gleich groß.
/// Was mehr Platz braucht oder von der Partie wegführt, legt sich unter das Brett: Zugliste, Gespräch mit Jess, ein ausprobierter Zug.
struct AnalysisView: View {
    private enum Panel { case moves, coach, trial }

    var session: ReviewSession
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var explorer: MoveExplorer
    @State private var filter = MoveFilter()
    @State private var panel: Panel?
    /// Die Fläche ist ganz aufgegangen.
    @State private var hasOpened = false
    @State private var pull = Pull()
    /// Wie weit die Seite gerollt ist, und wie weit sie es war, bevor sich eine Fläche öffnete. Nur bei großer Schrift nicht 0.
    @State private var scrolled: CGFloat = 0
    @State private var scrolledBefore: CGFloat = 0
    /// Kachel, aus der ein ausprobierter Zug aufgegangen ist. `nil`: Er wurde auf dem Brett gezogen.
    @State private var origin: ChessMove?
    /// Lage der Kacheln auf der Seite.
    @State private var tiles: [ChessMove: CGRect] = [:]
    @State private var position = ScrollPosition(edge: .top)
    @State private var explainsNumbers = false
    @State private var isContinuing = false
    @State private var notice: Notice?
    /// Wovon Jess zuletzt gesprochen hat.
    @State private var topic: ReviewQuestion?
    @State private var hasStarted = false
    /// Was unter dem Brett steht, vom Status bis zu den Kacheln, mit drei Zeilen von Jess. Wächst mit der Schrift.
    @ScaledMetric(relativeTo: .subheadline) private var below: CGFloat = 352

    init(session: ReviewSession) {
        self.session = session
        _explorer = State(initialValue: MoveExplorer(session: session))
    }

    /// Neben der Partie gilt nichts von dem, was sonst zur Analyse gehört. Hinaus führt nur das Schließen.
    private var isTrying: Bool { panel == .trial }

    var body: some View {
        GeometryReader { proxy in
            // Das Brett nimmt, was der Rest nicht braucht. Reicht das bei großer Schrift nicht mehr, rollt die Seite.
            let share = typeSize.isAccessibilitySize ? 0.34 : 0.4
            let side = max(0, min(proxy.size.width - 32, max(proxy.size.height - below, proxy.size.height * share), 460))
            ScrollView {
                VStack(spacing: 8) {
                    board(side: side)
                    details.accessibilityHidden(panel != nil)
                }
                .frame(maxWidth: .infinity)
            }
            .scrollPosition($position)
            .scrollBounceBehavior(.basedOnSize)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { scrolled = $1 }
            // Das Brett darüber bleibt frei und bedienbar: Dort sieht man, was man in der Liste antippt.
            .scrollDisabled(panel != nil)
            .overlay(alignment: .top) {
                if let panel {
                    covering(panel)
                        .frame(height: max(0, proxy.size.height - side - 8))
                        .padding(.top, side + 8)
                        .id(panel)
                        .transition(entrance(of: panel, page: CGRect(x: 0, y: side + 8, width: proxy.size.width, height: proxy.size.height - side - 8), bottom: proxy.safeAreaInsets.bottom))
                }
            }
        }
        .coordinateSpace(.analysisPage)
        // Beim Ausprobieren wird es ringsum dunkler, das Brett und die Karte treten hervor.
        .background { Color.stage.opacity(isTrying ? 1 : 0).ignoresSafeArea() }
        .screen()
        // Die Hauptaktion auf der Karte bleibt frei. Bei sehr großer Schrift rollt sie mit.
        .notice($notice, lift: isTrying && !typeSize.isAccessibilitySize ? 56 : 0)
        // Erst wenn die Karte steht: Solange die Knöpfe der Kopfleiste noch gehen, wäre der längere Titel abgeschnitten.
        // Leer bleiben darf er nicht, sonst verschwindet die Leiste, und das Brett springt nach oben.
        .navigationTitle(isTrying && hasOpened ? "Was wäre, wenn?" : "Analyse")
        .navigationBarTitleDisplayMode(.inline)
        // Der Pfeil verließe die ganze Analyse, gemeint wäre aber der Weg zurück zur Partie.
        .navigationBarBackButtonHidden(isTrying)
        .toolbar { if !isTrying { tools } }
        .onAppear {
            // Wer aus einer hier begonnenen Partie zurückkommt, ist noch an derselben Stelle.
            guard !hasStarted else { return }
            hasStarted = true
            // Beide Wege teilen sich den Rundgang, jeder beginnt vorn.
            session.tour.restart()
            aimArrows()
            #if DEBUG
            if let ply = Demo.analysis?.ply { session.tour.show(ply: ply) }
            #endif
        }
        #if DEBUG
        .task { await openForPicture(Demo.analysis?.card) }
        #endif
        .onChange(of: filter) { aimArrows() }
        .sensoryFeedback(.selection, trigger: explorer.path)
        .task(id: explorer.path) { await explorer.look() }
        // Nimmt iOS den Finger weg, etwa für einen Anruf, meldet die Geste kein Ende.
        .onChange(of: scenePhase) { if panel != nil { pull.distance = 0 } }
        .task {
            guard !model.settings.explained.contains(.analysis), (try? await Task.sleep(for: .milliseconds(600))) != nil else { return }
            model.explainer = .analysis
        }
    }

    #if DEBUG
    private func openForPicture(_ card: Demo.AnalysisCard?) async {
        guard let card, panel == nil else { return }
        if card == .jess { return open(.coach) }
        while explorer.isLooking, (try? await Task.sleep(for: .milliseconds(200))) != nil {}
        guard let choice = explorer.choices.first else { return }
        choose(choice)
        guard card == .blaettern else { return }
        while explorer.trial?.isLooking == true, (try? await Task.sleep(for: .milliseconds(200))) != nil {}
        explorer.follow(to: 2)
    }
    #endif

    @ToolbarContentBuilder private var tools: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button { open(panel == .moves ? nil : .moves) } label: {
                // Von sich aus zeigte die Kopfleiste nur das Symbol.
                HStack(spacing: 6) {
                    Image(systemName: "list.bullet").accessibilityHidden(true)
                    Text("Züge")
                }
                .padding(.horizontal, 6)
            }
            .tint(Color.ink)
        }
        // Auf einer gemeinsamen Fläche läsen sich Text und Symbol wie ein einziger Knopf.
        ToolbarSpacer(.fixed, placement: .topBarTrailing)
        ToolbarItem(placement: .topBarTrailing) { FilterMenu(session: session, filter: $filter) }
    }

    // MARK: - Brett

    private func board(side: CGFloat) -> some View {
        let field = max(0, side - 2 * BoardFrame.rim)
        return ReviewBoard(session: session, scene: BoardScene(stand: shownStand, annotation: drawing),
                           legalMoves: { explorer.position.legalMoves(from: $0) }, onMove: play, notice: $notice)
            .environment(\.isBoardOnPage, true)
            .frame(width: field, height: field)
            .boardFrame()
    }

    /// Was auf dem Brett zu sehen ist, auch neben der Partie.
    private var shownStand: BoardScene.Stand { .init(ply: explorer.place.ply, showing: explorer.place.showing) }
    /// Spricht Jess vom nächsten Zug, steht er als Pfeil da. Am besseren Zug, der selbst zu sehen ist, gibt es nichts einzuzeichnen.
    private var drawing: BoardAnnotation { panel == .coach && !explorer.isOffGame ? session.drawing(for: topic, at: session.ply) : .none }

    /// Der Zug aus der Partie führt einfach weiter, jeder andere von ihr weg.
    private func play(_ move: ChessMove) {
        explorer.play(move)
        guard explorer.isOffGame, !isTrying else { return }
        origin = nil
        open(.trial)
    }

    /// Die Pfeile führen durch die eigenen Züge. Die Grundstellung gehört dazu, solange der Filter keine Art auswählt.
    private func aimArrows() {
        session.tour.selection = session.steps(through: filter)
        session.tour.includesStart = filter.kind == .all
    }

    // MARK: - Darunter

    private var details: some View {
        VStack(alignment: .leading, spacing: 0) {
            status
            if let review = session.record.review {
                HStack(spacing: 8) {
                    StepArrow(symbol: "chevron.left", label: filter.kind.previous, isPossible: explorer.canStepBack) { explorer.stepBack() }
                    WinGraph(review: review, marks: marks(review), player: session.side, title: chanceTitle, ply: session.ply, select: { session.tour.show(ply: $0) }).frame(height: 52)
                    StepArrow(symbol: "chevron.right", label: filter.kind.next, isPossible: explorer.canAdvance, isMain: true) { explorer.advance() }
                }
                .padding(.top, 4)
            }
            headline.padding(.top, 10)
            JessRow(text: note, action: hasTalk ? { open(.coach) } : nil).padding(.top, 8)
            alternatives.padding(.top, 16)
            choices.padding(.top, 6)
        }
        // Genau die Breite der Seite: Verkleinerter Text wird manchmal einen Bruchteil breiter und schöbe alle Zeilen mit.
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .continueSheet(isPresented: $isContinuing, session: session, stand: shownStand)
        .padding(.horizontal, 16)
        .padding(.bottom, 4)
    }

    /// Zu zweit spricht niemand mit „du“.
    private var viewpoint: String? { session.record.isTwoPlayer ? session.record.name(of: session.side) : nil }
    private var opponent: String? { session.record.isTwoPlayer ? session.record.name(of: session.side.opposite) : nil }
    private var chanceTitle: String { viewpoint.map { "Gewinnchance für \($0)" } ?? "Deine Gewinnchance" }
    /// Nebeneinander, bei sehr großer Schrift untereinander.
    private func sideBySide(_ spacing: CGFloat, @ViewBuilder content: () -> some View) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: spacing)) : AnyLayout(HStackLayout(spacing: spacing))
        return layout { content() }
    }

    private var status: some View {
        sideBySide(4) {
            HStack(spacing: 4) {
                Text(chanceTitle).foregroundStyle(Color.inkMuted)
                Text(explorer.gameWinChance.map { "\(Int($0.rounded())) %" } ?? "…").fontWeight(.semibold)
            }
            .accessibilityElement()
            .accessibilityLabel(chanceTitle)
            .accessibilityValue(explorer.gameWinChance.map { "\(Int($0.rounded())) Prozent" } ?? "wird berechnet")
            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
            Text(place).foregroundStyle(Color.inkMuted)
        }
        .font(.footnote)
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    /// Wo in der Partie man steht, gezählt wird, was der Filter zeigt.
    private var place: String {
        let moves = session.game.moves, ply = session.ply
        guard filter.kind != .all else { return ply == 0 ? "Vor dem ersten Zug" : "Zug \(moves[ply - 1].number) von \(moves.last?.number ?? 0)" }
        let steps = session.steps(through: filter), noun = filter.kind.noun
        // Zeigt die Liste auch welche des Gegners, zählt sie mehr als die Pfeile. Dann steht dabei, um wessen es geht.
        let isOwn = steps != session.plies(matching: filter)
        if let index = steps.firstIndex(of: ply - 1) {
            let title = isOwn ? "Dein \(noun.one)" : noun.one.prefix(1).uppercased() + noun.one.dropFirst()
            return "\(title) \(index + 1) von \(steps.count)"
        }
        let count = steps.isEmpty ? "Kein \(noun.one)" : steps.count == 1 ? "1 \(noun.one)" : "\(steps.count) \(noun.many)"
        return isOwn ? "\(count) von dir" : count
    }

    /// Stellen, die sich lohnen: die Highlights und jeder weitere Fehler des Nutzers. Wer filtert, sieht genau das Gefilterte.
    private func marks(_ review: GameReview) -> [(ply: Int, color: Color)] {
        let kinds = Dictionary(session.highlights.map { ($0.ply, $0.kind.color) }) { first, _ in first }
        let plies = filter.kind == .all ? nil : Set(session.plies(matching: filter))
        return review.moves.compactMap { move in
            let isMistake = move.side == session.side && [.mistake, .blunder].contains(move.judgement)
            guard plies?.contains(move.ply) ?? (kinds[move.ply] != nil || isMistake) else { return nil }
            // Ein Fehler hat dieselbe Farbe wie sein Zeichen in der Liste.
            return (move.ply, move.judgement.color ?? kinds[move.ply] ?? .good)
        }
    }

    // MARK: - Der gezeigte Zug

    private var startTitle: String { session.record.startsFromPosition ? "Ausgangsstellung" : "Grundstellung" }

    private var headline: some View {
        let wording = session.ply > 0 ? MoveWording(session.game.moves[session.ply - 1]) : nil, played = explorer.played
        return MoveHeadline(title: wording?.text ?? startTitle, detail: detail(wording),
                            // Nur das Wort: Mit den Schachzeichen läse sich „Fehler ?“ wie eine Frage.
                            judgement: session.shownMove.map(title),
                            color: isStrength ? .good : session.shownMove?.judgement.color ?? .inkMuted,
                            score: played.map { $0.score?.text ?? "…" }, share: played.flatMap { $0.share(isKnown: !explorer.isLooking) }.map { "\($0) spielen so" })
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken(wording))
            .accessibilityIdentifier("gezeigter-zug")
    }

    private var isStrength: Bool { session.shownMove.flatMap { session.record.review?.isStrength($0) } == true }
    private func title(of move: ReviewedMove) -> String { isStrength ? Highlight.Kind.strength.title : move.judgement.title }

    private func spoken(_ wording: MoveWording?) -> String {
        var parts: [String] = [wording?.text ?? startTitle, detail(wording)]
        if let move = session.shownMove { parts.append(title(of: move)) }
        if let played = explorer.played { parts += played.spokenValues(for: viewpoint) }
        return parts.joined(separator: ", ")
    }

    private func detail(_ wording: MoveWording?) -> String {
        guard let wording else { return session.record.isTwoPlayer ? "Vor dem ersten Zug" : "Du spielst \(session.side == .white ? "Weiß" : "Schwarz")" }
        // Das Wort statt des Kürzels: Beides passt neben der Einstufung nicht in die Zeile.
        let move = wording.isCheckmate ? "Schachmatt" : wording.isCheck ? "Schach" : wording.notation
        return "\(session.record.name(of: wording.piece.side)), \(move)"
    }

    /// Vor dem ersten Zug geht es um die ganze Partie.
    private var note: String { session.shownNote ?? session.verdict?.course ?? "" }

    /// Ob Jess mehr zu sagen hat, als schon dasteht.
    private var hasTalk: Bool {
        let ply = session.ply
        guard ply > 0 else { return session.summary.map { $0 != note } ?? false }
        return !session.openQuestions(at: ply).isEmpty || session.shownMoment?.message.text != note
    }

    // MARK: - Alternativen

    /// Wovon die Kacheln handeln, rechts daneben alles Seltene.
    private var alternatives: some View {
        let isAlone = explorer.choices.isEmpty && !explorer.isLooking
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(session.ply == 0 ? "Andere erste Züge" : "Alternative Züge").font(.headline).accessibilityAddTraits(.isHeader)
                Text(isAlone ? "Hier war kein anderer Zug möglich." : "Tipp einen an, um ihn auszuprobieren.").font(.footnote).foregroundStyle(Color.inkMuted)
            }
            .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
            .minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity, alignment: .leading)
            more
        }
    }

    private var more: some View {
        Menu {
            if session.positionToContinue(from: .init(ply: session.ply)) != nil {
                Button("Ab hier weiterspielen", systemImage: "play") { isContinuing = true }
            }
            Button("Was die Zahlen bedeuten", systemImage: "info.circle") { explainsNumbers = true }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44).tinted(in: .circle)
        }
        .tint(Color.ink)
        .accessibilityLabel("Mehr")
        // Nach oben, sonst verdeckt die Erklärung unter iOS 27 die Zahlen, um die es geht. Bei großer Schrift ist dort zu wenig Platz.
        .popover(isPresented: $explainsNumbers, arrowEdge: typeSize.isAccessibilitySize ? nil : .bottom) { numbers }
    }

    private var choices: some View {
        let choices = explorer.choices
        return sideBySide(8) {
            ForEach(choices) { choice in
                card(choice)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .analysisPage) } action: { tiles[choice.id] = $0 }
            }
            // Der Platz steht von Anfang an fest, sonst rückten die Kacheln, sobald der zweite Zug gefunden ist.
            if !typeSize.isAccessibilitySize {
                ForEach(choices.count..<max(MoveExplorer.choiceCount, choices.count), id: \.self) { _ in
                    ChoiceCard.Frame(isLooking: explorer.isLooking)
                }
            }
        }
    }

    private func card(_ choice: MoveExplorer.Choice, isBare: Bool = false) -> ChoiceCard {
        ChoiceCard(choice: choice, isKnown: !explorer.isLooking, name: viewpoint, isBare: isBare) { choose(choice) }
    }

    private func choose(_ choice: MoveExplorer.Choice) {
        explorer.show(choice.candidate.move)
        origin = choice.id
        open(.trial)
    }

    private var numbers: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Eine Zahl wie +1,5 bewertet die Stellung nach dem Zug, gezählt in Bauern. Plus ist gut für \(viewpoint ?? "dich"), Minus für \(opponent ?? "deinen Gegner"). Ein M steht für Matt in so vielen Zügen.")
            Text("Bei Zügen \(opponent.map { "von \($0)" } ?? "deines Gegners") ist deshalb die kleinste Zahl die beste.")
            Text("Die Prozente sagen, wie oft Spieler mit Elo \(String(session.record.referenceElo)) hier so ziehen.")
        }
        .font(.subheadline)
        .fixedSize(horizontal: false, vertical: true)
        .padding(16)
        .frame(width: 300)
        .presentationCompactAdaptation(.popover)
    }

    // MARK: - Unter dem Brett

    private func open(_ panel: Panel?) {
        // Bei großer Schrift ist die Seite vielleicht gerollt. Die Fläche beginnt aber genau unter dem Brett. Danach geht es dort weiter, wo man war.
        if self.panel == nil { scrolledBefore = max(0, scrolled.rounded()) }
        if scrolledBefore > 0 {
            withAnimation(reduceMotion ? nil : .page) {
                if panel == nil { position.scrollTo(y: scrolledBefore) } else { position.scrollTo(edge: .top) }
            }
        }
        hasOpened = false
        // Beim Schließen bleibt der Weg stehen: Von dort aus geht die Fläche weiter.
        if panel != nil { pull.distance = 0 }
        withAnimation(reduceMotion ? .fade : .page) { self.panel = panel } completion: { hasOpened = self.panel != nil }
        // Alles außer dem Ausprobieren handelt von der Partie, also steht die auch auf dem Brett.
        if panel != .trial { explorer.returnToGame() }
    }

    /// Ein angetippter Zug geht zur Karte auf und kehrt an seinen Platz zurück, wie eine App vom Home-Bildschirm. Alles andere kommt von unten.
    private func entrance(of panel: Panel, page: CGRect, bottom: CGFloat) -> AnyTransition {
        if reduceMotion { return .opacity }
        // Rollt die Seite beim Öffnen, stünde die Kachel schon woanders.
        guard panel == .trial, !typeSize.isAccessibilitySize, scrolledBefore == 0, let origin, let tile = tiles[origin],
              let choice = explorer.choices.first(where: { $0.id == origin }) else { return .pulled(pull, travel: page.height + bottom) }
        return .unfold(card(choice, isBare: true), from: tile, to: page, bottom: bottom).combined(with: .pulled(pull, travel: 0))
    }

    /// Kein Sheet: Das zeichnet iOS etwas kleiner, und unter dem Brett schaute ein Streifen der Seite hervor.
    @ViewBuilder private func covering(_ panel: Panel) -> some View {
        switch panel {
        case .moves:
            UnderBoard(title: filter.kind.title, pull: pull, close: { open(nil) }) {
                MoveList(session: session, filter: filter, ply: session.ply, select: { session.tour.show(ply: $0) }).fades(at: .top)
            }
        case .coach:
            UnderBoard(title: session.ply == 0 ? "Die ganze Partie" : MoveWording(session.game.moves[session.ply - 1]).text,
                       subtitle: session.shownMove.map { "\(session.record.name(of: $0.side)): \(title(of: $0))" }, pull: pull, close: { open(nil) }) {
                MoveTalk(session: session, explorer: explorer, ply: session.ply, isOffGame: explorer.isOffGame, topic: $topic).id(session.ply).fades(at: .top)
            }
        case .trial:
            Lasting(value: explorer.trial) { trial in
                if let first = trial.moves.first {
                    let instead = trial.instead.map { "Gespielt: \(MoveWording($0).text)" } ?? "Nach dem Ende der Partie"
                    // Bei sehr großer Schrift rollt die zweite Zeile mit, sonst füllte der Kopf die halbe Karte.
                    UnderBoard(title: MoveWording(first).text, subtitle: typeSize.isAccessibilitySize ? nil : instead, pull: pull, close: { open(nil) }) {
                        TrialPanel(trial: trial, instead: instead, record: session.record, viewpoint: viewpoint, follow: { explorer.follow(to: $0) },
                                   resume: session.positionToContinue(from: shownStand) == nil ? nil : { isContinuing = true })
                    }
                }
            }
        }
    }
}

extension View {
    /// Was rollt, läuft am Rand ein kurzes Stück weich aus. Liefe es hinter dem durch, was daneben steht, wäre das nicht zu lesen.
    func fades(at edge: VerticalEdge) -> some View {
        overlay(alignment: edge == .top ? .top : .bottom) {
            LinearGradient(colors: [.ground, .ground.opacity(0)], startPoint: edge == .top ? .top : .bottom, endPoint: edge == .top ? .bottom : .top)
                .frame(height: 16)
                .allowsHitTesting(false)
        }
    }
}

/// Zeigt den letzten Wert weiter, wenn es keinen mehr gibt. Schließt sich die Karte, ist `MoveExplorer` schon wieder bei der Partie, und ohne das wäre sie sofort leer.
private struct Lasting<Value: Equatable, Content: View>: View {
    var value: Value?
    @ViewBuilder var content: (Value) -> Content
    @State private var last: Value?

    var body: some View {
        // Der Rahmen bleibt auch ohne Inhalt da, sonst hinge `onChange` an nichts.
        ZStack { if let shown = value ?? last { content(shown) } }
            .onChange(of: value, initial: true) { if let value { last = value } }
    }
}

/// Wie weit der Finger die Fläche heruntergezogen hat.
@MainActor @Observable private final class Pull {
    var distance: CGFloat = 0
}

private extension AnyTransition {
    /// Die Fläche folgt dem Finger und geht von dort, wo er sie loslässt, `travel` weit nach unten hinaus. `move(edge:)` schöbe sie um die Höhe
    /// der ganzen Seite, dann wäre sie nach zwei Bildern fort. Der Weg gehört in den Übergang: Ein `offset` außen herum erreicht eine Fläche nicht mehr, die schon geht.
    @MainActor static func pulled(_ pull: Pull, travel: CGFloat) -> AnyTransition {
        .modifier(active: Pulled(progress: 0, pull: pull, travel: travel), identity: Pulled(progress: 1, pull: pull, travel: travel))
    }
}

private struct Pulled: ViewModifier, Animatable {
    var progress: CGFloat
    let pull: Pull
    let travel: CGFloat

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View { content.offset(y: pull.distance * progress + travel * (1 - progress)) }
}

/// Fläche, die sich genau unter das Brett legt. Schließen mit dem X oder nach unten ziehen.
private struct UnderBoard<Content: View>: View {
    var title: String
    var subtitle: String?
    var pull: Pull
    var close: () -> Void
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 22, topTrailingRadius: 22, style: .continuous)
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).frame(width: 44, height: 44).background(Color.ink.opacity(0.09), in: .circle)
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("Schließen")
                VStack(spacing: 2) {
                    Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                    if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(Color.inkMuted) }
                }
                .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                .minimumScaleFactor(0.75)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                // Hält den Titel in der Mitte.
                Color.clear.frame(width: 44, height: 44)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
            // Global, denn in ihren eigenen Koordinaten wandert die Fläche mit und bliebe hinter dem Finger zurück.
            .gesture(DragGesture(coordinateSpace: .global)
                .onChanged { if !reduceMotion { pull.distance = max(0, $0.translation.height) } }
                .onEnded {
                    if $0.translation.height > 60 || $0.predictedEndTranslation.height > 200 { close() } else { withAnimation(.page) { pull.distance = 0 } }
                })
            content
        }
        // Mit festem Maß bis unter den Bildschirmrand. Beim Aufgehen ist die Fläche kleiner, dort wüsste iOS von keinem Rand.
        .background { shape.fill(Color.ground).overlay { shape.stroke(Color.hairline, lineWidth: 1) }.padding(.horizontal, -1).padding(.bottom, -80) }
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape, close)
    }
}

/// Zug in Worten, wer ihn machte und wie gut er war. Rechts dieselben Werte wie auf den Kacheln, so lässt er sich mit ihnen vergleichen.
private struct MoveHeadline: View {
    var title: String
    var detail: String
    var judgement: String?
    var color: Color
    var score: String?
    var share: String?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let isLarge = typeSize.isAccessibilitySize
        let line = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        VStack(alignment: .leading, spacing: 2) {
            line {
                Text(title).font(.headline)
                if !isLarge { Spacer(minLength: 0) }
                if let score { Text(score).font(.callout.weight(.semibold)) }
            }
            line {
                Text(detail).foregroundStyle(Color.inkMuted)
                if let judgement { Text(judgement).fontWeight(.semibold).foregroundStyle(color) }
                if !isLarge { Spacer(minLength: 0) }
                if let share { Text(share).foregroundStyle(Color.inkMuted) }
            }
            .font(.subheadline)
        }
        .monospacedDigit()
        .lineLimit(isLarge ? nil : 1)
        .minimumScaleFactor(0.75)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }
}

private extension MoveExplorer.Candidate {
    /// Wie viele Spieler so ziehen. `isKnown`: Nichts wird mehr gerechnet, was dann fehlt, kommt nicht mehr.
    func share(isKnown: Bool) -> String? {
        likelihood.map { $0 < 0.01 ? "< 1 %" : "\(Int(($0 * 100).rounded())) %" } ?? (isKnown ? nil : "…")
    }

    /// Zu zweit wird vorgelesen, aus wessen Sicht bewertet wird.
    func spokenValues(for name: String?) -> [String] {
        var values: [String] = []
        if let score { values.append("Bewertung \(score.spokenText(for: name ?? "dich"))") }
        if let share = share(isKnown: true) { values.append("ziehen \(share.replacing("<", with: "unter")) der Spieler") }
        return values
    }
}

/// Figur und was sie tut. Das Kürzel müsste man kennen.
struct MoveStep: View {
    var wording: MoveWording
    /// Leiser, was nicht gerade dran ist.
    var isStrong = true

    var body: some View {
        HStack(spacing: 6) {
            FieldPiece(piece: wording.piece, size: 24)
            Text(wording.step).font(.callout.weight(isStrong ? .semibold : .regular)).foregroundStyle(isStrong ? Color.ink : .inkMuted)
        }
    }
}

/// Ein Zug, der auch möglich war. Antippen probiert ihn aus.
private struct ChoiceCard: View {
    private static let height: CGFloat = 64

    var choice: MoveExplorer.Choice
    /// Nichts wird mehr gerechnet. Was dann fehlt, kommt nicht mehr.
    var isKnown: Bool
    /// Zu zweit wird vorgelesen, aus wessen Sicht bewertet wird.
    var name: String?
    /// Ohne eigene Fläche, solange sie beim Aufgehen in einer anderen steht.
    var isBare: Bool
    var action: () -> Void

    /// Leerer Platz, solange noch gerechnet wird.
    struct Frame: View {
        var isLooking: Bool

        var body: some View {
            Text("…")
                .foregroundStyle(Color.inkMuted)
                .frame(maxWidth: .infinity, minHeight: ChoiceCard.height)
                .outlined(14)
                .opacity(isLooking ? 1 : 0)
                .accessibilityHidden(true)
        }
    }

    private var candidate: MoveExplorer.Candidate { choice.candidate }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    MoveStep(wording: candidate.wording)
                    Spacer(minLength: 0)
                    Text(candidate.score?.text ?? "…").font(.footnote)
                }
                HStack(spacing: 4) {
                    Text(role)
                    Spacer(minLength: 0)
                    Text(candidate.share(isKnown: isKnown) ?? "")
                }
                .font(.footnote)
                .foregroundStyle(Color.inkMuted)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .monospacedDigit()
            .foregroundStyle(Color.ink)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: Self.height, alignment: .leading)
            .background { if !isBare { Color.clear.outlined(14) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(([candidate.wording.text, role] + candidate.spokenValues(for: name)).joined(separator: ", "))
    }

    private var role: String {
        switch choice.role {
        case .best: "Beste Wahl"
        case .popular: "Am häufigsten"
        case .other: "Auch möglich"
        }
    }
}

extension View {
    /// Der Zug, der gerade auf dem Brett zu sehen ist.
    func marked(_ isShown: Bool, radius: CGFloat = 12) -> some View {
        background(isShown ? Color.action.opacity(0.14) : .clear, in: .rect(cornerRadius: radius, style: .continuous))
            .overlay { if isShown { RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.action, lineWidth: 1.5) } }
            .contentShape(Rectangle())
    }
}

private extension CoordinateSpaceProtocol where Self == NamedCoordinateSpace {
    static var analysisPage: NamedCoordinateSpace { .named("analysisPage") }
}
