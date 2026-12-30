import Analysis
import ChessDomain
import EngineKit
import PlaySession
import SwiftUI

/// Vollständige Analyse: zum Nachschlagen und Ausprobieren. Alles zu einem Zug passt ohne Rollen auf den Bildschirm, das Brett bleibt immer gleich groß.
/// Was mehr Platz braucht, die Zugliste und das Gespräch mit Jess, legt sich unter das Brett.
struct AnalysisView: View {
    private enum Panel { case moves, coach }

    var session: ReviewSession
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var explorer: MoveExplorer
    @State private var filter = MoveFilter()
    @State private var panel: Panel?
    @State private var position = ScrollPosition(edge: .top)
    @State private var explainsNumbers = false
    @State private var isContinuing = false
    @State private var notice: Notice?
    /// Höhe der Seite und darin die Oberkante der Knöpfe ganz unten.
    @State private var page: CGFloat = 0
    @State private var actionsTop: CGFloat = 0
    @State private var hasStarted = false
    /// Was unter dem Brett steht, vom Status bis zu den Knöpfen. Wächst mit der Schrift.
    @ScaledMetric(relativeTo: .subheadline) private var below: CGFloat = 378

    init(session: ReviewSession) {
        self.session = session
        _explorer = State(initialValue: MoveExplorer(session: session))
    }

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
            // Das Brett darüber bleibt frei und bedienbar: Dort sieht man, was man in der Liste antippt.
            .scrollDisabled(panel != nil)
            .overlay(alignment: .top) {
                if let panel {
                    covering(panel)
                        .frame(height: max(0, proxy.size.height - side - 8))
                        .padding(.top, side + 8)
                        .id(panel)
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom))
                }
            }
        }
        .coordinateSpace(.analysisPage)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { page = $0 }
        .screen()
        // Liegt eine Fläche über den Knöpfen, gibt es dort nichts freizuhalten.
        .notice($notice, lift: panel == nil ? max(0, page - actionsTop) : 0)
        .navigationTitle("Analyse")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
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
        .onAppear {
            // Wer aus einer hier begonnenen Partie zurückkommt, ist noch an derselben Stelle.
            guard !hasStarted else { return }
            hasStarted = true
            // Beide Wege teilen sich den Rundgang, jeder beginnt vorn.
            session.tour.restart()
            aimArrows()
        }
        .onChange(of: filter) { aimArrows() }
        .sensoryFeedback(.selection, trigger: explorer.path)
        .task(id: explorer.path) { await explorer.look() }
        .task {
            guard !model.settings.explained.contains(.analysis), (try? await Task.sleep(for: .milliseconds(600))) != nil else { return }
            model.explainer = .analysis
        }
    }

    // MARK: - Brett

    private func board(side: CGFloat) -> some View {
        let place = explorer.place, field = max(0, side - 2 * BoardFrame.rim)
        return ReviewBoard(session: session, scene: BoardScene(stand: .init(ply: place.ply, showing: place.showing)),
                           legalMoves: { explorer.position.legalMoves(from: $0) }, onMove: { explorer.play($0) }, notice: $notice)
            .environment(\.isBoardOnPage, true)
            .frame(width: field, height: field)
            .boardFrame()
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
                    arrow("chevron.left", explorer.isOffGame ? "Vorheriger Zug" : filter.kind.previous, isPossible: explorer.canStepBack) { explorer.stepBack() }
                    WinGraph(review: review, marks: marks(review), player: session.side, title: chanceTitle, ply: session.ply, select: browse).frame(height: 52)
                    arrow("chevron.right", explorer.isOffGame ? "Nächster Zug" : filter.kind.next, isPossible: explorer.canAdvance) { explorer.advance() }
                }
                .padding(.top, 4)
            }
            layers.padding(.top, 10)
            choices
                // Über den Kacheln, sonst verdeckte die Erklärung genau die Zahlen, um die es geht.
                .popover(isPresented: showsNumbers(!typeSize.isAccessibilitySize), attachmentAnchor: .point(.top)) { numbers }
                .padding(.top, 6)
            actions
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .analysisPage).minY } action: { actionsTop = $0 }
                .padding(.top, 12)
        }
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
                Text(explorer.winChance.map { "\(Int($0.rounded())) %" } ?? "…").fontWeight(.semibold)
            }
            .accessibilityElement()
            .accessibilityLabel(chanceTitle)
            .accessibilityValue(explorer.winChance.map { "\(Int($0.rounded())) Prozent" } ?? "wird berechnet")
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
        if explorer.isOffGame { return "Ausprobiert" }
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

    /// Wohin es nicht weitergeht, dorthin zeigt auch kein Pfeil. Sein Platz bleibt frei, damit der Verlauf nicht breiter wird.
    private func arrow(_ symbol: String, _ label: String, isPossible: Bool, action: @escaping () -> Void) -> some View {
        ZStack {
            if isPossible {
                Button(action: action) {
                    Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44).tinted(in: .circle)
                }
                .buttonStyle(PressStyle())
                // Gedrückt gehalten geht es weiter, wie bei den Pfeiltasten einer Tastatur.
                .buttonRepeatBehavior(.enabled)
                .accessibilityLabel(label)
            }
        }
        .frame(width: 44, height: 44)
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

    /// Der Zug der Partie. Ein ausprobierter legt sich als Karte darüber, genau auf denselben Platz: Darunter verrutscht nichts.
    @ViewBuilder private var layers: some View {
        let isOffGame = explorer.isOffGame
        if typeSize.isAccessibilitySize {
            // Hier rollt die Seite ohnehin, und die Karte wird höher als ihr Platz.
            if isOffGame { trial } else { played }
        } else {
            // Hält den Platz, und zwar für beide denselben.
            played.hidden()
                .overlay(alignment: .top) {
                    ZStack(alignment: .top) {
                        if isOffGame {
                            trial.fixedSize(horizontal: false, vertical: true).offset(y: -4).transition(.trial(isCalm: reduceMotion))
                        } else {
                            // Erst geht das eine, dann kommt das andere. Sonst stünden zwei Züge durchscheinend übereinander.
                            played.transition(.swap)
                        }
                    }
                    .animation(.page, value: isOffGame)
                }
        }
    }

    private var played: some View {
        VStack(alignment: .leading, spacing: 0) {
            headline
            note
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
                .padding(.top, 4)
            Text("Züge zur Wahl")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .frame(height: typeSize.isAccessibilitySize ? nil : 36)
                .padding(.top, typeSize.isAccessibilitySize ? 16 : 6)
        }
    }

    private var trial: some View {
        TrialCard(move: explorer.position.lastMove, line: explorer.line, replacesOrigin: explorer.returnPly == explorer.place.ply,
                  winChance: explorer.winChance, playedWinChance: explorer.playedWinChance,
                  continuation: explorer.choices.first(where: \.candidate.isPlayed)?.candidate.wording,
                  origin: session.ply > 0 ? MoveWording(session.game.moves[session.ply - 1]) : nil, start: startTitle, name: viewpoint,
                  follow: { explorer.follow(to: $0) }, goBack: { explorer.returnToGame() })
    }

    private var startTitle: String { session.record.startsFromPosition ? "Ausgangsstellung" : "Grundstellung" }

    private var headline: some View {
        let wording = session.ply > 0 ? MoveWording(session.game.moves[session.ply - 1]) : nil
        return MoveHeadline(piece: wording?.piece ?? Piece(session.side, .king), title: wording?.text ?? startTitle, detail: detail(wording)) {
            // Nur das Wort: Mit den Schachzeichen läse sich „Fehler ?“ wie eine Frage.
            if let move = session.shownMove {
                let isStrength = session.record.review?.isStrength(move) == true
                Text(isStrength ? Highlight.Kind.strength.title : move.judgement.title)
                    .fontWeight(.semibold)
                    .foregroundStyle(isStrength ? Color.good : move.judgement.color ?? .inkMuted)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("gezeigter-zug")
    }

    private func detail(_ wording: MoveWording?) -> String {
        guard let wording else { return session.record.isTwoPlayer ? "Vor dem ersten Zug" : "Du spielst \(session.side == .white ? "Weiß" : "Schwarz")" }
        return "\(session.record.name(of: wording.piece.side)), \(wording.notationWithCheck)"
    }

    private var note: some View {
        Text(session.shownNote ?? "Der Pfeil rechts zeigt \(session.record.isTwoPlayer ? "den" : "deinen") ersten Zug. Tipp in den Verlauf, um an eine Stelle zu springen.")
            .font(.subheadline)
            .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
            .minimumScaleFactor(0.8)
            .fixedSize(horizontal: false, vertical: typeSize.isAccessibilitySize)
    }

    // MARK: - Züge zur Wahl

    private var choices: some View {
        let choices = explorer.choices
        return sideBySide(8) {
            ForEach(choices) { choice in
                ChoiceCard(choice: choice, isOnBoard: choice.candidate.isShown && (explorer.line.current ?? 0) == 0, isKnown: !explorer.isLooking, name: viewpoint) { choose(choice) }
            }
            // Der Platz steht von Anfang an fest, sonst rückten die Kacheln, sobald der dritte Zug gefunden ist.
            if !typeSize.isAccessibilitySize {
                ForEach(choices.count..<max(MoveExplorer.choiceCount, choices.count), id: \.self) { _ in
                    ChoiceCard.Frame(isLooking: explorer.isLooking)
                }
            }
        }
    }

    private func choose(_ choice: MoveExplorer.Choice) {
        // Schon zu sehen, dann bliebe nur, was schon da ist.
        if choice.candidate.isPlayed, choice.candidate.isShown, !explorer.isOffGame { return }
        explorer.show(choice)
        // Bei großer Schrift ist das Brett vielleicht weggerollt, und um das geht es.
        withAnimation(reduceMotion ? nil : .page) { position.scrollTo(edge: .top) }
    }

    /// Bei sehr großer Schrift stehen die Kacheln untereinander und sind vielleicht weggerollt. Dann hängt die Erklärung am Knopf.
    private func showsNumbers(_ isHere: Bool) -> Binding<Bool> {
        Binding { explainsNumbers && isHere } set: { explainsNumbers = $0 }
    }

    private var numbers: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Die Zahl links bewertet die Stellung nach dem Zug, gezählt in Bauern. Plus ist gut für \(viewpoint ?? "dich"), Minus für \(opponent ?? "deinen Gegner"). Ein M steht für Matt in so vielen Zügen.")
            Text("Bei Zügen \(opponent.map { "von \($0)" } ?? "deines Gegners") ist deshalb die kleinste Zahl die beste.")
            Text("Die Prozente sagen, wie oft Spieler mit Elo \(String(session.record.referenceElo)) hier so ziehen.")
        }
        .font(.subheadline)
        .fixedSize(horizontal: false, vertical: true)
        .padding(16)
        .frame(width: 300)
        .presentationCompactAdaptation(.popover)
    }

    // MARK: - Wie es weitergeht

    /// Immer genau eine Hauptaktion: zum Zug der Partie Jess, beim Ausprobieren das Weiterspielen. Alles andere steht unter „Mehr“.
    private var actions: some View {
        let stand = BoardScene.Stand(ply: explorer.place.ply, showing: explorer.place.showing)
        let position = session.positionToContinue(from: stand), isTrying = explorer.isOffGame && position != nil
        return HStack(spacing: 8) {
            Group {
                if isTrying { Button("Ab hier weiterspielen") { isContinuing = true } } else { Button { ask() } label: { JessLabel("Jess fragen") } }
            }
            .buttonStyle(.primary)
            // Etwas niedriger als sonst, das Brett darüber braucht den Platz.
            .controlSize(.small)
            Menu {
                if isTrying {
                    // Im Menü ist kein Platz für das Gesicht, dort stehen überall einfarbige Zeichen.
                    Button("Jess zum gespielten Zug fragen", systemImage: "bubble.left", action: ask)
                } else if position != nil {
                    Button("Ab hier weiterspielen", systemImage: "play") { isContinuing = true }
                }
                Button("Was die Zahlen bedeuten", systemImage: "info.circle") { explainsNumbers = true }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.ink).frame(width: 48, height: 48).outlined(24)
            }
            .tint(Color.ink)
            .accessibilityLabel("Mehr")
            .popover(isPresented: showsNumbers(typeSize.isAccessibilitySize)) { numbers }
        }
        .continueSheet(isPresented: $isContinuing, session: session, stand: stand)
    }

    /// Jess spricht über den Zug der Partie. Also steht der auch auf dem Brett.
    private func ask() {
        explorer.returnToGame()
        open(.coach)
    }

    private func browse(to ply: Int) {
        explorer.returnToGame()
        session.tour.show(ply: ply)
    }

    // MARK: - Unter dem Brett

    private func open(_ panel: Panel?) {
        // Bei großer Schrift ist die Seite vielleicht gerollt. Die Fläche beginnt aber genau unter dem Brett.
        if panel != nil { withAnimation(reduceMotion ? nil : .page) { position.scrollTo(edge: .top) } }
        withAnimation(reduceMotion ? .fade : .page) { self.panel = panel }
    }

    /// Kein Sheet: Das zeichnet iOS etwas kleiner, und unter dem Brett schaute ein Streifen der Seite hervor.
    @ViewBuilder private func covering(_ panel: Panel) -> some View {
        switch panel {
        case .moves:
            UnderBoard(title: filter.kind.title, close: { open(nil) }) {
                MoveList(session: session, filter: filter, ply: explorer.isOffGame ? nil : session.ply, select: browse)
            }
        case .coach:
            UnderBoard(title: session.ply == 0 ? "Die ganze Partie" : MoveWording(session.game.moves[session.ply - 1]).text, close: { open(nil) }) {
                MoveTalk(session: session, explorer: explorer, ply: session.ply).id(session.ply)
            }
        }
    }
}

/// Fläche, die sich genau unter das Brett legt. Schließen mit dem X oder nach unten ziehen.
private struct UnderBoard<Content: View>: View {
    var title: String
    var close: () -> Void
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState(resetTransaction: Transaction(animation: .page)) private var pull: CGFloat = 0

    var body: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 22, topTrailingRadius: 22, style: .continuous)
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).frame(width: 44, height: 44).background(Color.ink.opacity(0.09), in: .circle)
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("Schließen")
                Text(title)
                    .font(.headline)
                    .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                    .minimumScaleFactor(0.75)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .accessibilityAddTraits(.isHeader)
                // Hält den Titel in der Mitte.
                Color.clear.frame(width: 44, height: 44)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
            .gesture(DragGesture().updating($pull) { value, pull, _ in pull = max(0, value.translation.height) }
                .onEnded { if $0.translation.height > 60 || $0.predictedEndTranslation.height > 200 { close() } })
            content
                // Weich nur ein kurzes Stück unter dem Kopf. Liefe die Liste hinter dem Titel durch, wäre er nicht zu lesen.
                .overlay(alignment: .top) {
                    LinearGradient(colors: [.ground, .ground.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 16).allowsHitTesting(false)
                }
        }
        .background { shape.fill(Color.ground).overlay { shape.stroke(Color.hairline, lineWidth: 1) }.padding(.horizontal, -1).ignoresSafeArea(edges: .bottom) }
        .offset(y: reduceMotion ? 0 : pull)
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape, close)
    }
}

/// Einer der Züge zur Wahl. Antippen zeigt ihn auf dem Brett.
private struct ChoiceCard: View {
    var choice: MoveExplorer.Choice
    /// Weiter in der Variante steht schon ein anderer Zug auf dem Brett.
    var isOnBoard: Bool
    /// Nichts wird mehr gerechnet. Was dann fehlt, kommt nicht mehr.
    var isKnown: Bool
    /// Zu zweit wird vorgelesen, aus wessen Sicht bewertet wird.
    var name: String?
    var action: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Leerer Platz, solange noch gerechnet wird.
    struct Frame: View {
        var isLooking: Bool

        var body: some View {
            Text("…")
                .foregroundStyle(Color.inkMuted)
                .frame(maxWidth: .infinity, minHeight: 84)
                .outlined(14)
                .opacity(isLooking ? 1 : 0)
                .accessibilityHidden(true)
        }
    }

    private var candidate: MoveExplorer.Candidate { choice.candidate }
    private var score: String { candidate.score?.text ?? "…" }
    private var share: String { candidate.likelihood.map { $0 < 0.01 ? "< 1 %" : "\(Int(($0 * 100).rounded())) %" } ?? (isKnown ? "" : "…") }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                Text(role).font(.caption).foregroundStyle(Color.inkMuted)
                HStack(spacing: 6) {
                    PieceTile(piece: candidate.wording.piece, size: 24)
                    Text(candidate.wording.notation).font(.callout.weight(.semibold))
                }
                HStack(spacing: 4) {
                    Text(score)
                    Spacer(minLength: 0)
                    Text(share).foregroundStyle(Color.inkMuted)
                }
                .font(.footnote)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .monospacedDigit()
            .foregroundStyle(Color.ink)
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: 84, alignment: .leading)
            .outlined(14)
            .marked(isOnBoard, radius: 14)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(isOnBoard ? .isSelected : [])
    }

    private var role: String {
        switch choice.role {
        case .played: "Gespielt"
        case .best: "Beste Wahl"
        case .popular: "Am häufigsten"
        case .other: "Auch möglich"
        }
    }

    private var spoken: String {
        var parts = [candidate.wording.text, role]
        if let score = candidate.score { parts.append("Bewertung \(score.spokenText(for: name ?? "dich"))") }
        if candidate.likelihood != nil { parts.append("ziehen \(share.replacing("<", with: "unter")) der Spieler") }
        return parts.joined(separator: ", ")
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
