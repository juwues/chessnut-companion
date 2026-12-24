import BoardLink
import ChessDomain
import PlaySession
import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 16) {
                    BoardView(placement: placement, bottom: isLive ? .white : shown?.playerSide ?? .white, lastMove: isLive ? nil : shown?.moves.last,
                              lit: model.hub.litSquares)
                        .padding(10)
                        .background { woodenFrame }
                        .containerRelativeFrame(.horizontal) { width, _ in min(width * 0.8, 440) }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(isLive ? "Stellung auf deinem Brett" : "Letzte Stellung")
                    BoardStatusRow(alignment: .center)
                }
                VStack(spacing: 8) {
                    if let game = model.currentGame {
                        MainBar(piece: Piece(game.playerSide, .king), title: "Weiterspielen",
                                subtitle: "\(game.opponent.displayName), Zug \(game.moves.count / 2 + 1)") { model.resumeGame() }
                        Button("Neue Partie") { model.path.append(.newGame) }.buttonStyle(.secondary)
                    } else {
                        MainBar(piece: Piece(.white, .knight), title: "Neue Partie",
                                subtitle: "Zuletzt \(model.settings.opponent.displayName)") { model.path.append(.newGame) }
                    }
                }
                if !model.finishedGames.isEmpty { recentGames }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .screen()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: Route.settings) { Image(systemName: "gearshape") }
                    .accessibilityLabel("Einstellungen")
                    .tint(Color.ink)
            }
        }
    }

    private var shown: GameRecord? { model.currentGame ?? model.finishedGames.first }
    private var isLive: Bool { model.hub.state.isConnected && model.hub.livePlacement != nil }

    private var placement: Placement {
        if isLive, let live = model.hub.livePlacement { return live }
        return (try? shown?.game().placement) ?? .start
    }

    private var woodenFrame: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(LinearGradient(colors: [Color(red: 0.36, green: 0.25, blue: 0.17), Color(red: 0.21, green: 0.14, blue: 0.10)], startPoint: .top, endPoint: .bottom))
            .strokeBorder(LinearGradient(colors: [.white.opacity(0.28), .clear], startPoint: .top, endPoint: .center), lineWidth: 1)
            .shadow(color: .black.opacity(0.22), radius: 12, y: 6)
    }

    private var recentGames: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Letzte Partien").font(.headline)
                Spacer()
                NavigationLink("Alle", value: Route.games)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.action)
                    .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
            }
            VStack(spacing: 0) {
                ForEach(model.finishedGames.prefix(3)) { record in
                    NavigationLink(value: Route.review(record.id)) { GameRow(record: record) }
                        .buttonStyle(PressStyle())
                    if record.id != model.finishedGames.prefix(3).last?.id { Divider().overlay(Color.hairline).padding(.leading, 16) }
                }
            }
            .panel()
        }
    }
}

/// Verbindung zum Brett. Ohne Brett nur der Knopf, ein Name steht hier erst, wenn die App weiß, welches es ist.
struct BoardStatusRow: View {
    /// Mittig unter dem Brett, linksbündig in einer Liste.
    var alignment = Alignment.leading

    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        Group {
            if case .disconnected = model.hub.state {
                ConnectBoardButton().buttonStyle(.compact).frame(maxWidth: .infinity, alignment: alignment)
            } else {
                status
            }
        }
        .animation(.smooth(duration: 0.3), value: model.hub.state)
    }

    private var status: some View {
        HStack(spacing: 12) {
            VStack(alignment: alignment.horizontal, spacing: 2) {
                Text(name ?? model.hub.state.text).font(.headline)
                if name != nil { Text(detail).font(.subheadline).foregroundStyle(Color.inkMuted) }
                if model.hub.state.isConnected, model.hub.isRotated {
                    Text("Brett steht gedreht. Die LEDs stimmen, die Koordinaten am Rand nicht.")
                        .font(.subheadline).foregroundStyle(Color.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .multilineTextAlignment(alignment == .center ? .center : .leading)
            .accessibilityElement(children: .combine)
            if alignment != .center { Spacer() }
            if model.hub.state.isBusy { ProgressView() }
            if let button { button.buttonStyle(.compact) }
        }
        .frame(maxWidth: .infinity, alignment: alignment)
    }

    private var name: String? {
        switch model.hub.state {
        case .connected(let name), .connecting(let name), .reconnecting(let name): name
        case .disconnected, .scanning, .bluetoothOff, .unauthorized: nil
        }
    }

    private var detail: String {
        guard model.hub.state.isConnected, let battery = model.hub.battery else { return model.hub.state.text }
        return "Verbunden, Akku \(battery.percent) %" + (battery.isCharging ? ", lädt" : "")
    }

    private var button: Button<Text>? {
        switch model.hub.state {
        case .scanning, .connecting:
            Button("Abbrechen") {
                model.settings.remembersBoard = false
                model.hub.disconnect()
            }
        case .unauthorized:
            Button("Erlauben") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
        case .disconnected, .bluetoothOff, .connected, .reconnecting: nil
        }
    }
}

/// Nennt bewusst kein Modell: Welches Brett es ist, zeigt sich erst beim Verbinden.
struct ConnectBoardButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button("Brett verbinden") {
            model.settings.remembersBoard = true
            model.hub.connect()
        }
    }
}

struct GameRow: View {
    var record: GameRecord

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(record.opponent.displayName).font(.body.weight(.medium))
                Text(detail).font(.subheadline).foregroundStyle(Color.inkMuted)
            }
            Spacer()
            Text(record.outcome?.title(for: record.playerSide) ?? "Läuft")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(record.outcome?.winner == record.playerSide ? Color.good : Color.inkMuted)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        let date = record.startedAt.formatted(.dateTime.day().month(.abbreviated))
        let count = (record.moves.count + 1) / 2
        return "\(date), \(count) \(count == 1 ? "Zug" : "Züge")"
    }
}
