import ChessDomain
import EngineKit
import PlaySession
import SwiftUI

struct NewGameView: View {
    private enum Engine: String, CaseIterable { case maia = "Spielt menschlicher", stockfish = "Spielt exakter" }

    @Environment(AppModel.self) private var model
    @State private var engine: Engine
    /// Gilt für beide Spielweisen; `nil` heißt volle Stärke. Was ein Gegner nicht kann, begrenzt erst `elo`.
    @State private var wish: Int?
    @State private var maiaModel: MaiaModel
    @State private var isConfirmingReplace = false
    @State private var isTyping = false
    @State private var typed = ""
    /// Erklärt, warum eine eingegebene Zahl angepasst wurde.
    @State private var correction: String?

    init(settings: AppSettings) {
        switch settings.opponent {
        case .maia(let model, let elo):
            _engine = State(initialValue: .maia)
            _maiaModel = State(initialValue: model)
            _wish = State(initialValue: elo)
        case .stockfish(let elo):
            _engine = State(initialValue: .stockfish)
            _maiaModel = State(initialValue: .small)
            _wish = State(initialValue: elo)
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 12) {
                    SegmentedChoice(options: Engine.allCases, selection: $engine) { $0.rawValue }
                    Text(explanation)
                        .font(.subheadline)
                        .foregroundStyle(Color.inkMuted)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                strength
                sideChoice
                details
            }
            .padding(16)
        }
        .screen()
        .safeAreaBar(edge: .bottom) { mainBar.padding(16) }
        .navigationTitle("Neue Partie")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Die laufende Partie wird verworfen.", isPresented: $isConfirmingReplace, titleVisibility: .visible) {
            Button("Verwerfen und neu beginnen", role: .destructive, action: start)
        }
    }

    // MARK: - Stärke

    private var scale: StrengthScale { engine == .maia ? .maia : .stockfish }
    private var elo: Int? { scale.clamped(wish) }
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
        .onChange(of: engine) { correction = nil }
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
        wish = value
        correction = nil
    }

    private func applyTyped() {
        guard let number = Int(typed.trimmingCharacters(in: .whitespaces)) else { return }
        wish = scale.clamped(number)
        correction = if number < scale.elo.lowerBound {
            engine == .maia ? "Schwächer als \(scale.elo.lowerBound) geht es nicht."
                : "Unter \(scale.elo.lowerBound) geht es nur mit „\(Engine.maia.rawValue)“."
        } else if number > scale.elo.upperBound {
            engine == .maia ? "Über \(scale.elo.upperBound) geht es nur mit „\(Engine.stockfish.rawValue)“."
                : "Mehr als \(scale.elo.upperBound) gibt es nur als volle Stärke, ganz rechts am Regler."
        } else {
            nil
        }
    }

    private var explanation: String {
        switch engine {
        case .maia: "Macht Fehler, wie sie Menschen dieser Stärke machen."
        case .stockfish where elo == nil: "Rechnet genau und ohne Bremse."
        case .stockfish: "Rechnet genau und streut je nach Stärke absichtlich Fehler ein."
        }
    }

    // MARK: - Details

    @ViewBuilder private var details: some View {
        switch engine {
        case .maia: DetailSection(rows: [("Engine", "Maia 3"), ("Elo", "wie die Wertung auf Lichess")]) { modelChoice }
        case .stockfish: DetailSection(rows: [("Engine", "Stockfish")])
        }
    }

    private var modelChoice: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Modell").font(.subheadline.weight(.medium)).padding(.top, 8)
            HStack(spacing: 8) {
                ForEach(MaiaModel.allCases, id: \.self) { item in
                    ChoiceTile(isSelected: maiaModel == item) { maiaModel = item } content: {
                        Text(item.title).font(.subheadline.weight(.medium)).frame(maxWidth: .infinity, minHeight: 48)
                    }
                }
            }
            Text(maiaModel.detail).font(.subheadline).foregroundStyle(Color.inkMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Farbe

    private var sideChoice: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Deine Farbe").font(.headline)
            HStack(spacing: 8) {
                ForEach(SideChoice.allCases, id: \.self) { choice in
                    ChoiceTile(isSelected: model.settings.side == choice) { model.settings.side = choice } content: {
                        VStack(spacing: 4) {
                            HStack(spacing: -14) {
                                if choice != .black { Image("wK").resizable().scaledToFit() }
                                if choice != .white { Image("bK").resizable().scaledToFit() }
                            }
                            .frame(height: 48)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                            .boardSquare()
                            Text(choice.title).font(.subheadline.weight(.medium))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                    }
                }
            }
        }
    }

    // MARK: - Hauptaktion

    private var opponent: OpponentConfig {
        switch engine {
        case .maia: .maia(maiaModel, elo: elo ?? scale.elo.upperBound)
        case .stockfish: .stockfish(elo: elo)
        }
    }

    @ViewBuilder private var mainBar: some View {
        let state = engine == .maia ? model.library.state(maiaModel) : .ready
        switch state {
        case .ready:
            MainBar(piece: Piece(.black, .knight), title: "Partie starten", subtitle: startHint) {
                if model.currentGame == nil { start() } else { isConfirmingReplace = true }
            }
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

    private var startHint: String {
        switch model.settings.side {
        case .white: "Du beginnst"
        case .black: "Dein Gegner beginnt"
        case .random: "Farbe wird gelost"
        }
    }

    private func start() {
        model.settings.opponent = opponent
        model.startGame(opponent, side: model.settings.side.resolve())
    }
}

extension MaiaModel {
    var sizeText: String {
        EngineAssets.maia(self).byteSize.map { "Einmalig " + Int64($0).formatted(.byteCount(style: .file)) } ?? "Einmaliger Download"
    }
}
