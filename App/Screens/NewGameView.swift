import ChessDomain
import EngineKit
import PlaySession
import SwiftUI

struct NewGameView: View {
    private enum Engine: String, CaseIterable { case maia = "Maia", stockfish = "Stockfish" }

    @Environment(AppModel.self) private var model
    @State private var engine: Engine
    @State private var maiaElo: Double
    @State private var maiaModel: MaiaModel
    @State private var stockfishElo: Double
    @State private var isConfirmingReplace = false

    private static let maiaRange = 600.0...2600.0
    /// Ein Schritt über dem Höchstwert steht für volle Stärke.
    private static let stockfishRange = 1320.0...3200.0

    init(settings: AppSettings) {
        var maia = (MaiaModel.small, 1500), stockfish = 1600
        switch settings.opponent {
        case .maia(let model, let elo): maia = (model, elo); _engine = State(initialValue: .maia)
        case .stockfish(let elo): stockfish = elo ?? 3200; _engine = State(initialValue: .stockfish)
        }
        _maiaModel = State(initialValue: maia.0)
        _maiaElo = State(initialValue: Double(maia.1))
        _stockfishElo = State(initialValue: Double(stockfish))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                strength
                if engine == .maia { modelChoice }
                sideChoice
            }
            .padding(16)
        }
        .screen()
        .safeAreaInset(edge: .bottom) { mainBar.padding(16).background(Color.ground) }
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Engine", selection: $engine) {
                    ForEach(Engine.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 220)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Die laufende Partie wird verworfen.", isPresented: $isConfirmingReplace, titleVisibility: .visible) {
            Button("Verwerfen und neu beginnen", role: .destructive, action: start)
        }
    }

    // MARK: - Stärke

    private var elo: Binding<Double> { engine == .maia ? $maiaElo : $stockfishElo }
    private var isFullStrength: Bool { engine == .stockfish && stockfishElo > 3190 }

    private var strength: some View {
        VStack(spacing: 8) {
            Text(verbatim: isFullStrength ? "Voll" : "\(Int(elo.wrappedValue))")
                .font(.system(size: 72, weight: .semibold))
                .monospacedDigit()
                .contentTransition(.numericText(value: elo.wrappedValue))
                .animation(.snappy(duration: 0.15), value: elo.wrappedValue)
                .minimumScaleFactor(0.6)
            Text(explanation)
                .font(.subheadline)
                .foregroundStyle(Color.inkMuted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                step(-1)
                Slider(value: elo, in: engine == .maia ? Self.maiaRange : Self.stockfishRange, step: stepSize)
                    .accessibilityLabel("Stärke")
                    .accessibilityValue(Text(verbatim: isFullStrength ? "Volle Stärke" : "\(Int(elo.wrappedValue))"))
                    .sensoryFeedback(.selection, trigger: elo.wrappedValue)
                step(1)
            }
            .padding(.top, 8)
        }
        .padding(.top, 8)
    }

    private var stepSize: Double { engine == .maia ? 50 : 40 }

    private func step(_ direction: Double) -> some View {
        Button {
            let range = engine == .maia ? Self.maiaRange : Self.stockfishRange
            elo.wrappedValue = min(max(elo.wrappedValue + direction * stepSize, range.lowerBound), range.upperBound)
        } label: {
            Image(systemName: direction < 0 ? "minus" : "plus")
                .font(.body.weight(.semibold))
                .frame(width: 44, height: 44)
                .panel(8)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(direction < 0 ? "Schwächer" : "Stärker")
    }

    private var explanation: String {
        switch engine {
        case .maia: "Zieht wie ein Mensch mit dieser Wertung auf Lichess, samt typischer Fehler."
        case .stockfish where isFullStrength: "Ohne Bremse. Gewinnt gegen jeden Menschen."
        case .stockfish: "Rechnet genau und greift ab und zu absichtlich daneben."
        }
    }

    // MARK: - Modell

    private var modelChoice: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Modell").font(.headline)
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
                            .background(Color.darkSquare, in: .rect(cornerRadius: 8))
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
        case .maia: .maia(maiaModel, elo: Int(maiaElo))
        case .stockfish: .stockfish(elo: isFullStrength ? nil : Int(stockfishElo))
        }
    }

    @ViewBuilder private var mainBar: some View {
        let state = engine == .maia ? model.library.state(maiaModel) : .ready
        switch state {
        case .ready:
            MainBar(piece: Piece(.black, .knight), title: "Gegen \(opponent.displayName)", subtitle: startHint) {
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

/// Auswahlkachel; die gewählte trägt einen hellen Rand.
struct ChoiceTile<Content: View>: View {
    var isSelected: Bool
    var action: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        Button(action: action) {
            content
                .panel()
                .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(isSelected ? Color.ink : .clear, lineWidth: 2) }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
