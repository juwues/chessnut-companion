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
                        .boardFrame()
                        .containerRelativeFrame(.horizontal) { width, _ in min(width * 0.8, 440) }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(isLive ? "Stellung auf deinem Brett" : "Letzte Stellung")
                    VStack(spacing: 8) {
                        BoardStatusRow(alignment: .center)
                        StoredGamesButton()
                        BoardPositionButton()
                    }
                }
                VStack(spacing: 8) {
                    if let game = model.currentGame {
                        MainBar(piece: Piece(game.playerSide, .king), title: "Weiterspielen",
                                subtitle: game.progress) { model.resume(game) }
                        NewGameButtons(kinds: [.computer, .twoPlayer, .online])
                    } else {
                        MainBar(piece: Piece(.white, .knight), title: "Neue Partie",
                                subtitle: "Gegen \(model.settings.opponent.elo == nil ? "volle Stärke" : model.settings.opponent.title)") { model.path.append(.newGame(.computer)) }
                        NewGameButtons(kinds: [.twoPlayer, .online])
                    }
                }
                if !model.games.isEmpty {
                    recentGames
                } else if model.lichess.name != nil {
                    // Sonst führt der Weg dorthin über die Partieliste, die es hier noch nicht gibt.
                    Button("Partien von Lichess laden") { model.showLichessGames() }.buttonStyle(.quiet)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .safeAreaBar(edge: .top, spacing: 0) { header }
        .screen()
        .toolbarVisibility(.hidden, for: .navigationBar)
    }

    /// Gehört zur Seite statt zur Kopfleiste: Die Leiste formt ihre Knöpfe beim Seitenwechsel ineinander um,
    /// und aus den Einstellungen der App würde „Lichess“ für eine einzelne Partie.
    private var header: some View {
        NavigationLink(value: Route.settings) {
            Image(systemName: "gearshape")
                .font(.system(size: 19, weight: .medium))
                .frame(width: 44, height: 44)
                .glassEffect(.regular.interactive(), in: .circle)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Einstellungen")
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .accessibilityHidden(model.isShowingIntro)
    }

    private var shown: GameRecord? { model.games.first }
    private var isLive: Bool { model.hub.state.isConnected && model.hub.livePlacement != nil }

    private var placement: Placement {
        if isLive, let live = model.hub.livePlacement { return live }
        return (try? shown?.game().placement) ?? .start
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
                let recent = model.games.prefix(3)
                ForEach(recent) { record in
                    GameLink(record: record)
                        .contextMenu { Button("Löschen", systemImage: "trash", role: .destructive) { model.delete(record.id) } }
                    if record.id != recent.last?.id { Divider().overlay(Color.hairline).padding(.leading, 16) }
                }
            }
            .panel()
        }
    }
}

/// Wege zu einer neuen Partie, nebeneinander und leiser als die Hauptaktion.
private struct NewGameButtons: View {
    var kinds: [GameKind]

    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Zu dritt ist neben dem Symbol kein Platz mehr für das Wort.
        let isTight = kinds.count > 2 && !typeSize.isAccessibilitySize
        let row = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        let label = isTight ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 8))
        row {
            ForEach(kinds, id: \.self) { kind in
                Button { model.path.append(.newGame(kind)) } label: {
                    label {
                        Image(systemName: kind.symbol).frame(minHeight: 22).accessibilityHidden(true)
                        Text(kind.title).font(isTight ? .subheadline.weight(.semibold) : .headline).lineLimit(1).minimumScaleFactor(0.7)
                    }
                }
                .buttonStyle(.secondary)
                .accessibilityHint("Neue Partie")
            }
        }
    }
}

extension GameKind {
    fileprivate var title: String {
        switch self {
        case .computer: "Computer"
        case .twoPlayer: "Zu zweit"
        case .online: "Online"
        }
    }

    fileprivate var symbol: String {
        switch self {
        case .computer: "desktopcomputer"
        case .twoPlayer: "person.2"
        case .online: "globe"
        }
    }
}

/// Verbindung zum Brett. Ohne Brett nur der Knopf, ein Name steht hier erst, wenn die App weiß, welches es ist.
struct BoardStatusRow: View {
    /// Mittig unter dem Brett, linksbündig in einer Liste.
    var alignment = Alignment.leading

    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if case .disconnected = model.hub.state {
                ConnectBoardButton().buttonStyle(.compact).frame(maxWidth: .infinity, alignment: alignment)
            } else {
                status
            }
        }
        .animation(.page, value: model.hub.state)
    }

    private var status: some View {
        let isStacked = typeSize.isAccessibilitySize
        let layout = isStacked ? AnyLayout(VStackLayout(alignment: alignment.horizontal, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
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
            if alignment != .center, !isStacked { Spacer() }
            if model.hub.state.isBusy || button != nil {
                HStack(spacing: 12) {
                    if model.hub.state.isBusy { ProgressView() }
                    if let button { button.buttonStyle(.compact) }
                }
            }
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
        case .scanning, .connecting, .reconnecting, .bluetoothOff: Button("Abbrechen") { model.disconnectBoard() }
        case .unauthorized:
            Button("Erlauben") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
        case .disconnected, .connected: nil
        }
    }
}

/// Nennt bewusst kein Modell: Welches Brett es ist, zeigt sich erst beim Verbinden.
struct ConnectBoardButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button("Brett verbinden") { model.connectBoard() }
    }
}

struct GameRow: View {
    var record: GameRecord

    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(record.title).font(.body.weight(.medium))
                if let recognition = model.progress[record.id]?.recognition(in: record) {
                    Text(recognition).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                }
                Text(detail).font(.subheadline).foregroundStyle(Color.inkMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Group {
                if let outcome = record.outcome {
                    if record.isTwoPlayer {
                        Text(record.neutralResult ?? "").foregroundStyle(Color.inkMuted)
                    } else {
                        Text(outcome.title(for: record.playerSide))
                            .foregroundStyle(outcome.winner == record.playerSide ? Color.good : Color.inkMuted)
                    }
                } else if record.isImported {
                    Text("Ergebnis offen").foregroundStyle(Color.inkMuted)
                } else {
                    // Online ging sie vielleicht ohne die App weiter.
                    Text(record.online == nil ? "Unterbrochen" : "Offen")
                }
            }
            .font(.subheadline.weight(.medium))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        let date = record.lastPlayedAt.formatted(.dateTime.day().month(.abbreviated))
        let count = (record.moves.count + 1) / 2
        let moves = "\(count) \(count == 1 ? "Zug" : "Züge")"
        // Den Gegner nennt der Titel in Worten, die Zahl steht nur leise dabei.
        return [date, moves, record.opponent?.elo.map { "Elo \($0)" }].compactMap(\.self).joined(separator: ", ")
    }
}
