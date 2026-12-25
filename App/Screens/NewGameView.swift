import ChessDomain
import PlaySession
import SwiftUI

struct NewGameView: View {
    @Environment(AppModel.self) private var model
    @State private var draft: OpponentDraft
    @State private var isTwoPlayer: Bool

    init(settings: AppSettings) {
        _draft = State(initialValue: OpponentDraft(settings.opponent))
        _isTwoPlayer = State(initialValue: settings.playsTwoPlayer)
    }

    var body: some View {
        @Bindable var settings = model.settings
        ScrollView {
            VStack(spacing: 24) {
                kind
                if !isTwoPlayer { OpponentPicker(draft: $draft) }
                sideChoice
                TimeControlRow(selection: $settings.timeControl)
                if isTwoPlayer { liveCoach } else { OpponentDetails(draft: $draft) }
            }
            .padding(16)
        }
        .screen()
        .safeAreaBar(edge: .bottom) { mainBar.padding(16) }
        // Die Tastatur gehört zum Eingabefenster. Sonst schöbe sie die Hauptaktion direkt darunter.
        .ignoresSafeArea(.keyboard)
        .navigationTitle("Neue Partie")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Gegen wen

    private var kind: some View {
        HStack(spacing: 8) {
            kindTile("Gegen Computer", "desktopcomputer", isTwo: false)
            kindTile("Zu zweit", "person.2", isTwo: true)
        }
        // Beide gleich hoch, auch wenn eine Beschriftung umbricht.
        .fixedSize(horizontal: false, vertical: true)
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

    // MARK: - Farbe

    private var sideChoice: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Deine Farbe").font(.headline)
            HStack(spacing: 8) {
                ForEach(SideChoice.allCases, id: \.self) { choice in
                    SideTile(sides: choice.sides, title: choice.title, isSelected: model.settings.side == choice) { model.settings.side = choice }
                }
            }
        }
    }

    // MARK: - Hauptaktion

    @ViewBuilder private var mainBar: some View {
        if isTwoPlayer {
            MainBar(piece: Piece(.white, .knight), title: "Partie starten", subtitle: startHint, action: start)
        } else {
            OpponentStartBar(draft: draft, title: "Partie starten", subtitle: startHint, action: start)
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
        model.settings.playsTwoPlayer = isTwoPlayer
        if !isTwoPlayer { model.settings.opponent = draft.config }
        model.startGame(isTwoPlayer ? nil : draft.config, side: model.settings.side.resolve(), timeControl: model.settings.timeControl)
    }
}
