import ChessDomain
import PlaySession
import SwiftUI

// Eine laufende Partie, die sich wieder auf zwei iPhones verteilen soll.

extension View {
    /// Was am zweiten iPhone geschieht: kurze Hinweise, das Fenster zum Dazuholen und die Wahl zwischen zwei Ständen. Beide Fenster gehen
    /// von selbst, sobald es sich erledigt hat.
    func followsNearby(_ session: GameSession, notice: Binding<Notice?>) -> some View { modifier(NearbyFollower(session: session, notice: notice)) }
}

private struct NearbyFollower: ViewModifier {
    let session: GameSession
    @Binding var notice: Notice?

    private enum Sheet: Identifiable {
        case gathering, conflict
        var id: Self { self }
    }

    private var sheet: Binding<Sheet?> {
        Binding {
            guard let nearby = session.nearby else { return nil }
            return nearby.conflict != nil ? .conflict : nearby.isGathering ? .gathering : nil
        } set: { if $0 == nil { session.stopGathering() } }
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: session.nearby?.isMissing) { old, _ in
                // Spielen beide hier, fehlt niemand.
                if old == true, let nearby = session.nearby, nearby.isConnected, nearby.place != .here, !session.isEnded { notice = .partnerReturned(nearby.returnNote) }
            }
            .onChange(of: session.nearby?.place) { old, new in
                // Den Umzug auf ein Gerät erklärt an beiden eine Karte.
                if old != nil, new == .apart { notice = .playsApart }
            }
            .sheet(item: sheet) { sheet in
                switch sheet {
                case .gathering: NearbyGatherView(session: session)
                case .conflict: NearbyConflictView(session: session)
                }
            }
    }
}

/// Sucht das andere Gerät und zeigt zugleich den Code, falls es die Partie nicht mehr hat.
private struct NearbyGatherView: View {
    let session: GameSession

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if let nearby = session.nearby {
                        if session.isInviting { stay(nearby) }
                        CodeImage(text: nearby.code.absoluteString)
                        if let problem = nearby.problem {
                            NearbyProblem(problem: problem)
                        } else if session.isInviting {
                            message("Lass diesen Code scannen", "Dafür auf dem anderen Gerät „Zu zweit“ öffnen, „Jeder am eigenen Gerät“ wählen und auf „Code scannen“ tippen. Ihr macht genau hier weiter.")
                            ConnectionNote(text: "Eure Geräte verbinden sich über WLAN. Schaltet es auf beiden ein, Internet braucht ihr nicht.")
                            ConnectionHelpButton()
                        } else {
                            message(nearby.gatheringTitle, nearby.gatheringTask)
                            ConnectionNote(text: nearby.gatheringNote, isSearching: true)
                            ConnectionHelpButton()
                        }
                    }
                }
                .frame(maxWidth: 560, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(16)
            }
            .scrollBounceBehavior(.basedOnSize)
            .screen()
            .navigationTitle("Jeder am eigenen Gerät")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
        }
    }

    private func message(_ title: String, _ text: String) -> some View {
        WindowMessage(title, text).fixedSize(horizontal: false, vertical: true)
    }

    /// Hat die Partie an diesem Gerät begonnen, weiß die App nicht, wer damit weggeht.
    private func stay(_ nearby: NearbyPlay) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Wer bleibt an diesem Gerät?").font(.headline).accessibilityAddTraits(.isHeader)
            HStack(spacing: 8) {
                ForEach(Side.allCases, id: \.self) { side in
                    SideTile(side: side, title: session.name(of: side), isSelected: nearby.nearbyGame.side == side) {
                        if nearby.nearbyGame.side != side { model.share(session, as: side) }
                    }
                }
            }
        }
    }
}

/// Ohne Verbindung hat jeder für sich weitergespielt. Es genügt, wenn einer wählt.
private struct NearbyConflictView: View {
    let session: GameSession

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    WindowMessage("Ihr habt beide weitergespielt", "Welcher Stand gilt? Einer wählt für beide, danach spielt jeder am eigenen Gerät weiter. Der andere Stand bleibt unter „Partien“.")
                        .fixedSize(horizontal: false, vertical: true)
                    if let nearby = session.nearby, let conflict = nearby.conflict {
                        VStack(spacing: 12) {
                            version("Dieses Gerät", conflict.own) { nearby.choose(own: true) }
                            version(nearby.deviceTitle, conflict.other) { nearby.choose(own: false) }
                        }
                    }
                }
                .frame(maxWidth: 560, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(16)
            }
            .scrollBounceBehavior(.basedOnSize)
            .screen()
        }
        // Bis dahin geht es an keinem der beiden Geräte weiter.
        .interactiveDismissDisabled()
    }

    private func version(_ title: String, _ game: ChessGame, choose: @escaping () -> Void) -> some View {
        Button(action: choose) { VersionLabel(title: title, game: game, bottom: session.playerSide) }
            .buttonStyle(PressStyle())
            .accessibilityHint("Diesen Stand nehmen")
    }
}

private struct VersionLabel: View {
    var title: String
    var game: ChessGame
    var bottom: Side

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 16))
        layout {
            BoardView(placement: game.placement, bottom: bottom, lastMove: game.lastMove?.move)
                .boardFrame(rim: 4)
                .frame(width: 128, height: 128)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline).foregroundStyle(Color.ink)
                Text("Zug \(game.moves.count / 2 + 1)").foregroundStyle(Color.inkMuted)
                if let last = game.lastMove { Text("Zuletzt: \(MoveWording(last).text.replacing(" nach ", with: " nach\u{A0}"))").foregroundStyle(Color.inkMuted) }
                Text("Diesen Stand nehmen").fontWeight(.semibold).foregroundStyle(Color.action).padding(.top, 4).accessibilityHidden(true)
            }
            .font(.subheadline)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .panel()
        .contentShape(Rectangle())
    }
}
