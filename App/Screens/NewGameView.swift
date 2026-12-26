import ChessDomain
import EngineKit
import PlaySession
import SwiftUI

struct NewGameView: View {
    @Environment(AppModel.self) private var model
    @State private var choice: OpponentChoice
    @State private var isTwoPlayer: Bool

    init(settings: AppSettings) {
        _choice = State(initialValue: settings.opponentChoice)
        _isTwoPlayer = State(initialValue: settings.playsTwoPlayer)
    }

    var body: some View {
        @Bindable var settings = model.settings
        ScrollView {
            VStack(spacing: 24) {
                kind
                if isTwoPlayer {
                    SegmentedChoice(options: [false, true], selection: $settings.playsOnline) { $0 ? "Online" : "Am selben Brett" }
                        .disabled(isWaiting)
                        .opacity(isWaiting ? 0.4 : 1)
                }
                if isOnline {
                    OnlineSetup()
                } else {
                    if !isTwoPlayer { StrengthPicker(choice: $choice) }
                    SideRow()
                    TimeControlRow(selection: $settings.timeControl)
                    if isTwoPlayer { liveCoach } else { EngineRow(choice: $choice) }
                }
            }
            .padding(16)
        }
        .screen()
        .safeAreaBar(edge: .bottom) {
            Group { if isOnline { OnlineStart() } else { mainBar } }.padding(16)
        }
        .animation(.page, value: isWaiting)
        // Die Tastatur gehört zum Eingabefenster. Sonst schöbe sie die Hauptaktion direkt darunter.
        .ignoresSafeArea(.keyboard)
        .navigationTitle("Neue Partie")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var isOnline: Bool { isTwoPlayer && model.settings.playsOnline }
    private var isWaiting: Bool { isOnline && model.lobby?.wait != nil }

    // MARK: - Gegen wen

    private var kind: some View {
        HStack(spacing: 8) {
            kindTile("Gegen Computer", "desktopcomputer", isTwo: false)
            kindTile("Zu zweit", "person.2", isTwo: true)
        }
        // Beide gleich hoch, auch wenn eine Beschriftung umbricht.
        .fixedSize(horizontal: false, vertical: true)
        .disabled(isWaiting)
        .opacity(isWaiting ? 0.4 : 1)
    }

    private func kindTile(_ title: String, _ symbol: String, isTwo: Bool) -> some View {
        ChoiceTile(isSelected: isTwoPlayer == isTwo) { isTwoPlayer = isTwo } content: {
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.title3.weight(.medium)).frame(minHeight: 24).accessibilityHidden(true)
                Text(title).font(.subheadline.weight(.medium)).multilineTextAlignment(.center)
            }
            .foregroundStyle(Color.ink)
            .padding(.horizontal, 8)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Zu zweit

    private var liveCoach: some View {
        @Bindable var settings = model.settings
        return VStack(alignment: .leading, spacing: 8) {
            Toggle("Live-Coach", isOn: $settings.liveCoachForTwo)
                .padding(.horizontal, 16)
                .frame(minHeight: 52)
                .panel()
            Text("Meldet sich nach schwachen Zügen, für euch beide sichtbar. Einen Tipp könnt ihr auch ohne ihn jederzeit holen.")
                .font(.subheadline)
                .foregroundStyle(Color.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Hauptaktion

    private var mainBar: some View {
        MainBar(piece: Piece(isTwoPlayer ? .white : .black, .knight), title: "Partie starten", subtitle: startHint, action: start)
    }

    private var startHint: String {
        switch model.settings.side {
        case .white: "Du beginnst"
        case .black: "Dein Gegner beginnt"
        case .random: "Farbe wird gelost"
        }
    }

    private func start() {
        model.settings.playsTwoPlayer = isTwoPlayer
        // Die Engine gilt nur für diese Partie, die Stärke auch für die nächste.
        if !isTwoPlayer { model.settings.opponentChoice.wish = choice.wish }
        model.startGame(isTwoPlayer ? nil : choice.config, side: model.settings.side.resolve(), timeControl: model.settings.timeControl)
    }
}

/// Wahl der eigenen Farbe.
struct SideRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Deine Farbe").font(.headline)
            HStack(spacing: 8) {
                ForEach(SideChoice.allCases, id: \.self) { item in
                    SideTile(sides: item.sides, title: item.title, isSelected: model.settings.side == item) { model.settings.side = item }
                }
            }
        }
    }
}
