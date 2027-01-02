import Analysis
import ChessDomain
import Coach
import PlaySession
import SwiftUI

/// Einstieg in die Auswertung: welche Partie das ist, was der Coach dazu sagt, Vergleich mit dem Gegner. Wo es genauer wird, geht es von dort weiter.
struct ReviewOverviewView: View {
    var session: ReviewSession
    /// Die Partie davor ist vorbei: Von hier geht es nicht zurück, sondern zur Startseite.
    var closes = false
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    /// Der Coach hat hier eben noch gerechnet und geht aus dem Überlegen in sein Fazit über.
    @State private var hasSeenAnalysis = false
    @Environment(\.dynamicTypeSize) private var typeSize

    private var record: GameRecord { session.record }
    /// Wer die Einführung übersprungen und in der Partie nichts von Jess gehört hat, erfährt es hier.
    private var introducesJess: Bool { !model.settings.knowsJess }
    /// Wem der Coach etwas zu sagen hätte. Zu zweit sucht man sich aus, mit wem er spricht.
    private var talks: [(side: Side, agenda: String)] {
        (record.isTwoPlayer ? Side.allCases : [record.playerSide]).compactMap { side in session.agenda(for: side).map { (side, $0) } }
    }
    private var hasTalk: Bool { !talks.isEmpty }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                statement
                if let review = record.review {
                    // Zu zweit steht Weiß links, egal mit wem der Coach zuletzt gesprochen hat.
                    let first = record.isTwoPlayer ? .white : record.playerSide
                    // Was die Zahlen vertieft, gehört zu ihnen, das Gespräch zum Coach.
                    VStack(alignment: .leading, spacing: 16) {
                        ComparisonTable(own: review.stats(for: first), other: review.stats(for: first.opposite),
                                        ownName: record.name(of: first), otherName: record.name(of: first.opposite),
                                        usual: record.isTwoPlayer ? nil : model.progress.usualPlay(before: record))
                        if session.state == .done, hasTalk { analysisLink.buttonStyle(.secondary).transition(.page) }
                    }
                    GameDetails(record: record)
                }
            }
            .padding([.horizontal, .bottom], 16)
            .padding(.top, 8)
            .animation(.page, value: session.state == .done)
        }
        .screen()
        // Die Überschrift der Seite ist das Ergebnis. Klein in der Kopfleiste steht, was dort fehlt: wann gespielt wurde.
        .navigationTitle(record.pageTitle(isShort: typeSize.isAccessibilitySize))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(closes)
        .gameMenu(for: record, onClose: closes ? { model.path = [] } : nil)
        .accessibilityAction(.escape) { if closes { model.path = [] } else { dismiss() } }
        .onAppear { session.startReview() }
        .onDisappear { if session.verdict != nil { model.settings.knowsJess = true } }
    }

    private var analysisLink: some View { NavigationLink("Vollständige Analyse", value: Route.analysis(record.id)) }

    /// Steht vom ersten Moment an da, auch solange der Coach noch rechnet.
    private var header: some View {
        // Nebeneinander, damit Fazit und Hauptaktion darunter ohne Rollen zu sehen bleiben.
        let isStacked = typeSize.isAccessibilitySize
        let layout = isStacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16)) : AnyLayout(HStackLayout(spacing: 16))
        return VStack(alignment: .leading, spacing: 16) {
            layout {
                finalPosition(rim: isStacked ? BoardFrame.rim : 6)
                    .frame(maxWidth: isStacked ? 440 : nil)
                    .frame(width: isStacked ? nil : 156)
                    .frame(maxWidth: isStacked ? .infinity : nil)
                GameTitle(record: record, detail: record.endingText)
            }
            if record.isImported { boardNote }
        }
    }

    private func finalPosition(rim: CGFloat) -> some View {
        BoardView(placement: session.game.placement, bottom: record.playerSide, lastMove: record.moves.last, checkedKing: session.game.checkedKing)
            .boardFrame(rim: rim)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Schlussstellung")
    }

    /// Führt ins Gespräch. Jess spricht dort mit „du“, zu zweit fragt der Knopf deshalb erst, mit wem.
    @ViewBuilder private var talk: some View {
        if record.isTwoPlayer {
            Menu {
                Section("Der Coach spricht mit") {
                    ForEach(Side.allCases, id: \.self) { side in
                        let agenda = session.agenda(for: side)
                        Button {
                            session.look(from: side)
                            model.path.append(.guidedReview(record.id))
                        } label: {
                            Text(record.name(of: side))
                            Text(agenda ?? "Kein Zug aufgefallen")
                        }
                        .disabled(agenda == nil)
                    }
                }
            } label: { JessLabel("Mit dem Coach besprechen") }
                // Weiß zuerst, wie in der Tabelle, auch wenn das Menü nach oben aufgeht.
                .menuOrder(.fixed)
                .menuStyle(.button)
                .buttonStyle(.primary)
                .accessibilityHint("Fragt erst, mit wem der Coach spricht")
        } else {
            NavigationLink(value: Route.guidedReview(record.id)) { JessLabel("Mit dem Coach besprechen") }
                .buttonStyle(.primary)
                .accessibilityValue(talks.first?.agenda ?? "")
        }
    }

    @ViewBuilder private var statement: some View {
        switch session.state {
        case .idle, .running:
            let progress = if case .running(let value) = session.state { value } else { 0.0 }
            CoachBubble(style: .summary, mood: .thinking, title: "Ich sehe mir jeden Zug an") {
                Text("Das dauert nur einen Moment.").fixedSize(horizontal: false, vertical: true)
                ProgressView(value: progress).tint(Color.active).accessibilityLabel("Fortschritt")
            }
            .transition(.page)
            .onAppear { hasSeenAnalysis = true }
        case .failed:
            CoachBubble(style: .summary, mood: .concerned, former: .thinking, title: "Das hat nicht geklappt") {
                Text("Die Auswertung ist abgebrochen.")
                Button("Noch einmal") { session.startReview() }.buttonStyle(.compact)
            }
        case .done:
            if let verdict = session.verdict {
                VStack(spacing: 16) {
                    CoachBubble(style: .summary, mood: isCheerful ? .pleased : .calm, former: hasSeenAnalysis ? .thinking : .calm, title: verdict.title) {
                        CoachParagraphs((introducesJess ? "Hi, ich bin dein Coach.\n\n" : "") + verdict.text
                            + (!hasTalk ? "\n\nMir ist kein Zug aufgefallen, über den wir sprechen müssten." : ""))
                    }
                    if hasTalk {
                        VStack(spacing: 8) {
                            talk
                            Text(record.isTwoPlayer ? "Ihr wählt, mit wem der Coach die Partie durchgeht" : talks[0].agenda)
                                .font(.footnote)
                                .foregroundStyle(Color.inkMuted)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 16)
                                // VoiceOver liest das schon beim Knopf.
                                .accessibilityHidden(true)
                        }
                    } else {
                        // Die Hauptaktion steht immer hier, zu sehen ohne Rollen.
                        analysisLink.buttonStyle(.primary)
                    }
                }
                .background(Color.ground)
                .compositingGroup()
                .zIndex(1)
                .transition(.page)
            }
        }
    }

    /// Zu zweit freut sich Jess mit dem, der gewonnen hat.
    private var isCheerful: Bool { record.outcome?.winner.map { record.isTwoPlayer || $0 == record.playerSide } ?? false }

    /// Was die Aufzeichnung des Bretts offenlässt.
    @ViewBuilder private var boardNote: some View {
        // Auf der Plattform lässt sich das Ergebnis nicht mehr ändern.
        let asksForOutcome = session.canEnterOutcome && model.webPage(of: record) == nil
        if asksForOutcome || record.origin?.isCutShort == true {
            VStack(alignment: .leading, spacing: 12) {
                if record.origin?.isCutShort == true {
                    let last = (record.moves.count + 1) / 2
                    Text("Nach Zug \(last) passt die Aufzeichnung zu keinem erlaubten Zug mehr. Die Auswertung reicht bis dahin.")
                        .foregroundStyle(Color.inkMuted)
                }
                if asksForOutcome {
                    Menu(record.outcome == nil ? "Ergebnis eintragen" : "Ergebnis ändern") {
                        ForEach([GameOutcome.win(.white, .unknown), .draw(.agreement), .win(.black, .unknown)], id: \.self) { outcome in
                            Button(outcome.neutralTitle) { session.enter(outcome) }
                        }
                    }
                    .menuStyle(.button)
                    .buttonStyle(.compact)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Spieler und Gegner nebeneinander. Der bessere Wert steht fett.
private struct ComparisonTable: View {
    var own: SideStats
    var other: SideStats
    var ownName: String
    var otherName: String
    /// Eigener Schnitt der Partien davor. Fehlt zu zweit und solange es zu wenige sind.
    var usual: UsualPlay?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Züge im Vergleich").font(.headline).accessibilityAddTraits(.isHeader)
            Group {
                // Bei sehr großer Schrift bliebe neben zwei Wertspalten kein Platz für die Bezeichnung.
                if typeSize.isAccessibilitySize { stacked } else { table }
            }
            .padding(16)
            .panel()
            Text(explanation)
                .padding(.top, 4)
                .font(.footnote)
                .foregroundStyle(Color.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private struct Row { var title: String; var own: String; var other: String; var lead: Double; var usual: String? }

    private var explanation: String {
        ["Genauigkeit zeigt, wie nah die Züge an den besten Zügen lagen.", hasChances ? "Chancen sind Fehler der anderen Seite." : nil,
         usual.map { "„Sonst“ ist dein Schnitt aus den \($0.games) Partien davor." }].compactMap(\.self).joined(separator: " ")
    }

    private var hasChances: Bool { own.chances + other.chances > 0 }

    private var rows: [Row] {
        var rows = [
            Row(title: "Genauigkeit", own: percent(own.accuracy), other: percent(other.accuracy), lead: own.accuracy.rounded() - other.accuracy.rounded(),
                usual: usual.map { percent($0.accuracy) }),
            Row(title: "Besten Zug gefunden", own: percent(share(own)), other: percent(share(other)), lead: share(own).rounded() - share(other).rounded(),
                usual: usual.map { percent($0.bestMoveShare) }),
            Row(title: "Fehler", own: "\(own.errors)", other: "\(other.errors)", lead: Double(other.errors - own.errors),
                usual: usual.map { $0.errors.formatted(.number.precision(.fractionLength(0...1))) }),
        ]
        if hasChances { rows.append(Row(title: "Chancen genutzt", own: chances(own), other: chances(other), lead: 0)) }
        return rows
    }

    private var table: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 0) {
            GridRow {
                Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                Text(ownName).gridColumnAlignment(.trailing)
                Text(otherName).gridColumnAlignment(.trailing)
            }
            .font(.subheadline.weight(.semibold))
            .padding(.bottom, 8)
            ForEach(rows, id: \.title) { row in
                Divider().overlay(Color.hairline)
                GridRow {
                    Text(row.title)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(minHeight: 44)
                        // Einmal vollständig vorgelesen statt drei loser Zellen.
                        .accessibilityLabel(spoken(row))
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(row.own).fontWeight(row.lead > 0 ? .bold : .regular)
                        if let usual = row.usual { Text("sonst \(usual)").font(.footnote).foregroundStyle(Color.inkMuted) }
                    }
                    .monospacedDigit()
                    .padding(.vertical, row.usual == nil ? 0 : 8)
                    .accessibilityHidden(true)
                    Text(row.other).fontWeight(row.lead < 0 ? .bold : .regular).monospacedDigit().accessibilityHidden(true)
                }
            }
        }
    }

    private var stacked: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(rows, id: \.title) { row in
                VStack(alignment: .leading, spacing: 4) {
                    Text(row.title).font(.headline)
                    value(ownName, row.own, isBold: row.lead > 0)
                    if let usual = row.usual { value("\(ownName) sonst", usual, isBold: false).foregroundStyle(Color.inkMuted) }
                    value(otherName, row.other, isBold: row.lead < 0)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken(row))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func value(_ name: String, _ text: String, isBold: Bool) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name).foregroundStyle(Color.inkMuted)
            Spacer()
            Text(text).fontWeight(isBold ? .bold : .regular).monospacedDigit()
        }
    }

    private func spoken(_ row: Row) -> String { "\(row.title): \(ownName) \(row.own)\(row.usual.map { ", sonst \($0)" } ?? ""), \(otherName) \(row.other)" }
    private func percent(_ value: Double) -> String { "\(Int(value.rounded())) %" }
    private func share(_ stats: SideStats) -> Double { stats.moves == 0 ? 0 : 100 * Double(stats.bestMoves) / Double(stats.moves) }
    private func chances(_ stats: SideStats) -> String { stats.chances == 0 ? "keine" : "\(stats.chancesUsed) von \(stats.chances)" }
}
