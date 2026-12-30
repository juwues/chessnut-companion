import ChessDomain
import EngineKit
import PlaySession
import SwiftUI

// Wahl eines Computergegners, für eine neue Partie und wenn der Computer mitten in einer Partie übernimmt.

/// Stärke in Worten, als Zahl und als Regler.
struct StrengthPicker: View {
    @Binding var choice: OpponentChoice
    /// Es geht um dich, nicht um den Gegner.
    var isOwn = false
    @State private var isTyping = false
    @State private var typed = ""
    /// Erklärt, warum eine eingegebene Zahl oder nach einem Wechsel der Engine die Stärke angepasst wurde.
    @State private var correction: String?

    private var scale: StrengthScale { choice.scale }
    private var elo: Int? { choice.elo }
    private var level: StrengthLevel { StrengthLevel(elo: elo) }

    var body: some View {
        VStack(spacing: 8) {
            Text(level.title)
                .font(.largeTitle.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .accessibilityAddTraits(.isHeader)
            ZStack(alignment: .top) {
                // Platz für den längsten Satz, damit der Regler beim Ziehen nicht springt, egal wie groß die Schrift ist.
                ForEach(StrengthLevel.allCases, id: \.self) { Text(text($0)).hidden() }
                Text(correction ?? text(level))
            }
            .font(.subheadline)
            .foregroundStyle(Color.inkMuted)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            Button(eloText) {
                typed = elo.map(String.init) ?? ""
                isTyping = true
            }
            .buttonStyle(.compact)
            .monospacedDigit()
            .accessibilityHint("Zahl genau eingeben")
            slider.padding(.top, 8)
        }
        .onChange(of: choice.engine) { correction = choice.adjustmentText }
        .alert("Elo eingeben", isPresented: $isTyping) {
            TextField("Elo", text: $typed).keyboardType(.numberPad)
            Button("Abbrechen", role: .cancel) {}
            Button("Übernehmen", action: applyTyped)
        } message: {
            Text(verbatim: "Möglich sind \(scale.elo.lowerBound) bis \(scale.elo.upperBound).")
        }
    }

    private func text(_ level: StrengthLevel) -> String { isOwn ? level.ownPlay : level.effect }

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
        choice.wish = value
        correction = nil
    }

    private func applyTyped() {
        guard let number = Int(typed.trimmingCharacters(in: .whitespaces)) else { return }
        choice.wish = scale.clamped(number)
        correction = if isOwn {
            scale.elo.contains(number) ? nil : "Möglich sind \(scale.elo.lowerBound) bis \(scale.elo.upperBound)."
        } else if number < scale.elo.lowerBound {
            choice.engine == .maia ? "Schwächer als \(scale.elo.lowerBound) geht es nicht."
                : "Unter \(scale.elo.lowerBound) geht es nur mit \(OpponentChoice.Engine.maia.title)."
        } else if number > scale.elo.upperBound {
            choice.engine == .maia ? "Über \(scale.elo.upperBound) geht es nur mit \(OpponentChoice.Engine.stockfish.title)."
                : "Mehr als \(scale.elo.upperBound) gibt es nur als volle Stärke, ganz rechts am Regler."
        } else {
            nil
        }
    }
}

/// Engine für diese eine Partie. Vorgewählt ist die aus den Einstellungen.
struct EngineRow: View {
    @Binding var choice: OpponentChoice

    var body: some View {
        ChoiceRow(title: "Engine", options: OpponentChoice.Engine.allCases, selection: $choice.engine, menuNote: "Nur für diese Partie") {
            $0.title
        } menuTitle: {
            $0.menuTitle
        }
    }
}

/// Farbe zur Wahl, gezeigt an den Königen.
struct SideTile: View {
    var side: Side
    var title: String
    var isSelected: Bool
    var action: () -> Void

    var body: some View {
        ChoiceTile(isSelected: isSelected, action: action) {
            VStack(spacing: 4) {
                Image(Piece(side, .king).imageName).resizable().scaledToFit()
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
