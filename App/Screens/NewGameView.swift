import ChessDomain
import EngineKit
import PlaySession
import SwiftUI

// Je Art der Partie ein Bildschirm: eine große Frage, darunter eine Liste mit allem, was meist so bleiben kann.

/// Gerüst aller drei Bildschirme, unten die Hauptaktion.
struct NewGameScreen<Content: View, Bar: View>: View {
    var title: String
    @ViewBuilder var content: Content
    @ViewBuilder var bar: Bar

    var body: some View {
        ScrollView { VStack(spacing: 24) { content }.padding(16) }
            .screen()
            .safeAreaBar(edge: .bottom) { VStack { bar }.padding(16).bottomBar() }
            // Die Tastatur gehört zum Eingabefeld. Sonst schöbe sie die Hauptaktion direkt darunter.
            .ignoresSafeArea(.keyboard)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
    }
}

/// Die eine Frage, um die es auf dem Bildschirm geht.
struct NewGameQuestion<Content: View>: View {
    var text: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(text).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Gegen Computer

struct ComputerGameView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var choice: OpponentChoice
    /// Stellung vom Brett, mit der die Partie beginnt.
    private let start: ChessGame?
    /// Deine Farbe in dieser Stellung. Vorgewählt ist, wer am Zug ist.
    @State private var positionSide: Side

    init(settings: AppSettings, start: ChessGame? = nil) {
        _choice = State(initialValue: settings.opponentChoice)
        _positionSide = State(initialValue: start?.sideToMove ?? .white)
        self.start = start
    }

    var body: some View {
        @Bindable var settings = model.settings
        NewGameScreen(title: "Gegen Computer") {
            VStack(spacing: 12) {
                // Bei sehr großer Schrift zählt der Platz für die Wörter.
                if !typeSize.isAccessibilitySize { PieceTile(piece: Piece((side ?? .white).opposite, .knight), size: 64) }
                StrengthPicker(choice: $choice)
            }
            OptionList {
                if start != nil {
                    ChoiceRow(title: "Deine Farbe", options: Side.allCases, selection: $positionSide) { $0.title }
                } else {
                    ChoiceRow(title: "Deine Farbe", options: SideChoice.allCases, selection: $settings.side) { $0.title } menuTitle: {
                        $0 == .alternating ? "\($0.title), diesmal \(model.nextSide.title)" : $0.title
                    }
                }
                TimeControlRow(selection: $settings.timeControl)
                EngineRow(choice: $choice)
                ToggleRow(title: "Live-Coach", isOn: $settings.liveCoach)
            }
        } bar: {
            MainBar(piece: Piece(side ?? .white, .knight), title: start == nil ? "Partie starten" : "Ab hier starten", subtitle: startHint, action: play)
        }
    }

    /// `nil`, wenn die Farbe erst beim Start gelost wird.
    private var side: Side? { start == nil ? model.settings.side.fixed(next: model.nextSide) : positionSide }

    private var startHint: String {
        side.map { $0 == start?.sideToMove ?? .white ? "Du beginnst mit \($0.title)" : "Dein Gegner beginnt" } ?? "Farbe wird gelost"
    }

    private func play() {
        // Die Engine gilt nur für diese Partie, die Stärke auch für die nächste.
        model.settings.opponentChoice.wish = choice.wish
        model.startGame(choice.config, side: side ?? (Bool.random() ? .white : .black), timeControl: model.settings.timeControl, from: start)
    }
}

// MARK: - Zu zweit

struct TwoPlayerGameView: View {
    /// Stellung vom Brett, mit der die Partie beginnt.
    var start: ChessGame?

    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var settings = model.settings
        NewGameScreen(title: "Zu zweit") {
            NewGameQuestion(text: "Wer spielt?") { players }
            OptionList {
                TimeControlRow(selection: $settings.timeControl)
                ChoiceRow(title: "Live-Coach", options: CoachAudience.allCases, selection: $settings.coachForTwo,
                          menuNote: "Meldungen sind für euch beide zu sehen") {
                    $0.title(ownSide: settings.sideForTwo) { names?[$0] ?? $0.title }
                }
            }
        } bar: {
            MainBar(piece: Piece(first, .knight), title: start == nil ? "Partie starten" : "Ab hier starten", subtitle: "\(names?[first] ?? first.title) beginnt") {
                model.startGame(nil, side: model.settings.sideForTwo, names: names, timeControl: model.settings.timeControl, from: start)
            }
        }
    }

    private var first: Side { start?.sideToMove ?? .white }

    private var names: PlayerNames? {
        let settings = model.settings
        return settings.sideForTwo == .white ? PlayerNames(white: settings.ownName, black: settings.partnerName)
            : PlayerNames(white: settings.partnerName, black: settings.ownName)
    }

    /// Weiß steht immer oben, getauscht werden die Namen.
    private var players: some View {
        VStack(spacing: 8) { ForEach(Side.allCases, id: \.self, content: field) }
            .overlay(alignment: .trailing) {
                Button { model.settings.sideForTwo = model.settings.sideForTwo.opposite } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .tinted(in: .circle)
                        // Der Knopf liegt auf der Kante beider Felder, durchscheinen soll sie nicht.
                        .background(Color.ground, in: .circle)
                }
                .buttonStyle(PressStyle())
                .padding(.trailing, 16)
                .accessibilityLabel("Farben tauschen")
                .sensoryFeedback(.selection, trigger: model.settings.sideForTwo)
            }
    }

    private func field(_ side: Side) -> some View {
        @Bindable var settings = model.settings
        let isOwn = side == settings.sideForTwo
        let prompt = isOwn ? "Dein Name" : "Mitspieler"
        return HStack(spacing: 12) {
            PieceTile(piece: Piece(side, .king), size: 44)
            TextField(prompt, text: isOwn ? $settings.ownName : $settings.partnerName, prompt: Text(prompt).foregroundStyle(Color.inkMuted))
                .textContentType(isOwn ? .givenName : nil)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .frame(minHeight: 44)
                .accessibilityLabel("\(prompt), \(side == .white ? "Weiß" : "Schwarz")")
        }
        .padding(.leading, 12)
        // Rechts liegt der Knopf zum Tauschen.
        .padding(.trailing, 72)
        .padding(.vertical, 10)
        .outlined()
    }
}
