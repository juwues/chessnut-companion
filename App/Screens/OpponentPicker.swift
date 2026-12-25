import ChessDomain
import EngineKit
import PlaySession
import SwiftUI

// Wahl eines Computergegners, für eine neue Partie und wenn der Computer mitten in einer Partie übernimmt.

/// Noch nicht bestätigte Auswahl.
struct OpponentDraft {
    enum Engine: String, CaseIterable { case maia = "Spielt menschlicher", stockfish = "Spielt exakter" }

    var engine: Engine
    /// Gilt für beide Spielweisen; `nil` heißt volle Stärke. Was ein Gegner nicht kann, begrenzt erst `elo`.
    var wish: Int?
    var maiaModel: MaiaModel

    init(_ opponent: OpponentConfig) {
        switch opponent {
        case .maia(let model, let elo): (engine, maiaModel, wish) = (.maia, model, elo)
        case .stockfish(let elo): (engine, maiaModel, wish) = (.stockfish, .small, elo)
        }
    }

    var scale: StrengthScale { engine == .maia ? .maia : .stockfish }
    var elo: Int? { scale.clamped(wish) }

    var config: OpponentConfig {
        switch engine {
        case .maia: .maia(maiaModel, elo: elo ?? scale.elo.upperBound)
        case .stockfish: .stockfish(elo: elo)
        }
    }
}

/// Spielweise und Stärke.
struct OpponentPicker: View {
    @Binding var draft: OpponentDraft
    @State private var isTyping = false
    @State private var typed = ""
    /// Erklärt, warum eine eingegebene Zahl angepasst wurde.
    @State private var correction: String?

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 12) {
                SegmentedChoice(options: OpponentDraft.Engine.allCases, selection: $draft.engine) { $0.rawValue }
                Text(explanation)
                    .font(.subheadline)
                    .foregroundStyle(Color.inkMuted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            strength
        }
    }

    private var scale: StrengthScale { draft.scale }
    private var elo: Int? { draft.elo }
    private var level: StrengthLevel { StrengthLevel(elo: elo) }

    private var strength: some View {
        VStack(spacing: 8) {
            Text(level.title)
                .font(.largeTitle.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .accessibilityAddTraits(.isHeader)
            Text(correction ?? level.effect)
                .font(.subheadline)
                .foregroundStyle(Color.inkMuted)
                .multilineTextAlignment(.center)
                // Platz für zwei Zeilen, damit der Regler beim Ziehen nicht springt.
                .lineLimit(2, reservesSpace: true)
            Button(eloText) {
                typed = elo.map(String.init) ?? ""
                isTyping = true
            }
            .buttonStyle(.compact)
            .monospacedDigit()
            .accessibilityHint("Zahl genau eingeben")
            slider.padding(.top, 8)
        }
        .onChange(of: draft.engine) { correction = nil }
        .alert("Elo eingeben", isPresented: $isTyping) {
            TextField("Elo", text: $typed).keyboardType(.numberPad)
            Button("Abbrechen", role: .cancel) {}
            Button("Übernehmen", action: applyTyped)
        } message: {
            Text(verbatim: "Möglich sind \(scale.elo.lowerBound) bis \(scale.elo.upperBound).")
        }
    }

    private var eloText: String { elo.map { "Elo \($0)" } ?? "Elo über \(scale.elo.upperBound)" }

    private var slider: some View {
        VStack(spacing: 4) {
            Slider(value: Binding { scale.position(of: elo) } set: { choose(scale.value(at: $0)) }, in: scale.positions)
                .tint(Color.active)
                .accessibilityLabel("Stärke")
                .accessibilityValue("\(level.title), \(eloText)")
                .accessibilityAdjustableAction { direction in
                    choose(direction == .increment ? scale.stronger(than: elo) : scale.weaker(than: elo))
                }
                .sensoryFeedback(.selection, trigger: elo)
            HStack {
                Text(StrengthLevel(elo: scale.value(at: scale.positions.lowerBound)).title)
                Spacer()
                Text(StrengthLevel(elo: scale.value(at: scale.positions.upperBound)).title)
            }
            .font(.footnote)
            .foregroundStyle(Color.inkMuted)
            .accessibilityHidden(true)
        }
    }

    private func choose(_ value: Int?) {
        guard value != elo else { return }
        draft.wish = value
        correction = nil
    }

    private func applyTyped() {
        guard let number = Int(typed.trimmingCharacters(in: .whitespaces)) else { return }
        draft.wish = scale.clamped(number)
        correction = if number < scale.elo.lowerBound {
            draft.engine == .maia ? "Schwächer als \(scale.elo.lowerBound) geht es nicht."
                : "Unter \(scale.elo.lowerBound) geht es nur mit „\(OpponentDraft.Engine.maia.rawValue)“."
        } else if number > scale.elo.upperBound {
            draft.engine == .maia ? "Über \(scale.elo.upperBound) geht es nur mit „\(OpponentDraft.Engine.stockfish.rawValue)“."
                : "Mehr als \(scale.elo.upperBound) gibt es nur als volle Stärke, ganz rechts am Regler."
        } else {
            nil
        }
    }

    private var explanation: String {
        switch draft.engine {
        case .maia: "Macht Fehler, wie sie Menschen dieser Stärke machen."
        case .stockfish where elo == nil: "Rechnet genau und ohne Bremse."
        case .stockfish: "Rechnet genau und streut je nach Stärke absichtlich Fehler ein."
        }
    }
}

/// Engine und Modell. Steht am Ende des Bildschirms.
struct OpponentDetails: View {
    @Binding var draft: OpponentDraft

    @ViewBuilder var body: some View {
        switch draft.engine {
        case .maia: DetailSection(rows: [("Engine", "Maia 3"), ("Elo", "wie die Wertung auf Lichess")]) { modelChoice }
        case .stockfish: DetailSection(rows: [("Engine", "Stockfish")])
        }
    }

    private var modelChoice: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Modell").font(.subheadline.weight(.medium)).padding(.top, 8)
            HStack(spacing: 8) {
                ForEach(MaiaModel.allCases, id: \.self) { item in
                    ChoiceTile(isSelected: draft.maiaModel == item) { draft.maiaModel = item } content: {
                        Text(item.title).font(.subheadline.weight(.medium)).frame(maxWidth: .infinity, minHeight: 48)
                    }
                }
            }
            Text(draft.maiaModel.detail).font(.subheadline).foregroundStyle(Color.inkMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Hauptaktion mit einem Computergegner. Fehlt dessen Modell noch, lädt sie es zuerst.
struct OpponentStartBar: View {
    var draft: OpponentDraft
    var title: String
    var subtitle: String
    var action: () -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        let maiaModel = draft.maiaModel
        let state = draft.engine == .maia ? model.library.state(maiaModel) : .ready
        switch state {
        case .ready:
            MainBar(piece: Piece(.black, .knight), title: title, subtitle: subtitle, action: action)
        case .loading(let progress):
            MainBar(title: "Modell lädt, \(Int(progress * 100)) %", subtitle: "Zum Abbrechen tippen", symbol: "xmark") { model.library.cancel(maiaModel) }
                .monospacedDigit()
        case .missing, .failed:
            MainBar(title: "Modell „\(maiaModel.title)“ laden",
                    subtitle: state == .failed ? "Hat nicht geklappt, noch einmal versuchen" : maiaModel.sizeText, symbol: "arrow.down") {
                model.library.download(maiaModel)
            }
        }
    }
}

/// Farbe zur Wahl, gezeigt an den Königen.
struct SideTile: View {
    var sides: [Side]
    var title: String
    var isSelected: Bool
    var action: () -> Void

    var body: some View {
        ChoiceTile(isSelected: isSelected, action: action) {
            VStack(spacing: 4) {
                HStack(spacing: -14) {
                    ForEach(sides, id: \.self) { Image(Piece($0, .king).imageName).resizable().scaledToFit() }
                }
                .frame(height: 48)
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .boardSquare()
                // Ein Wort je Kachel: lieber etwas kleiner als mittendrin umbrochen.
                Text(title).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 6)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
        }
    }
}

extension MaiaModel {
    var sizeText: String {
        EngineAssets.maia(self).byteSize.map { "Einmalig " + Int64($0).formatted(.byteCount(style: .file)) } ?? "Einmaliger Download"
    }
}
