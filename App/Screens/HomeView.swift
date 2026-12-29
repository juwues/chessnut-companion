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
                    HomeBoard(game: model.currentGame, live: model.hub.state.isConnected ? model.hub.livePlacement : nil)
                    VStack(spacing: 8) {
                        BoardStatusRow(alignment: .center, connectTitle: "Physisches Brett verbinden")
                        StoredGamesButton()
                    }
                }
                VStack(spacing: 8) {
                    if let game = model.currentGame {
                        MainBar(piece: Piece(game.playerSide, .king), title: "Weiterspielen",
                                subtitle: game.progress) { model.resume(game) }
                        NewGameButtons(kinds: [.computer, .twoPlayer, .online])
                    } else {
                        MainBar(piece: Piece(.white, .knight), title: "Neue Partie",
                                subtitle: "Computer-Gegner") { model.path.append(.newGame(.computer)) }
                        NewGameButtons(kinds: [.twoPlayer, .online])
                    }
                }
                if !model.games.isEmpty {
                    recentGames
                } else {
                    // Sonst führt der Weg dorthin über die Partieliste, die es hier noch nicht gibt.
                    ForEach(ChessPlatform.allCases.filter { model.accountName($0) != nil }) { platform in
                        Button("Partien von \(platform.title) importieren") { model.showGames(from: platform) }.buttonStyle(.quiet)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            // Kommt oder geht mit dem Brett eine Zeile, rückt der Rest ruhig nach.
            .animation(.page, value: model.hub.state.isConnected)
            .animation(.page, value: model.hub.newGames > 0)
        }
        .safeAreaBar(edge: .top, spacing: 0) { header }
        .deletionNotice()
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
                .background { GlassLookCircle() }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Einstellungen")
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .accessibilityHidden(model.isShowingIntro)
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
                        .contextMenu { Button("Löschen", systemImage: "trash", role: .destructive) { model.trash(record.id) } }
                    if record.id != recent.last?.id { GameDivider() }
                }
            }
            .panel()
        }
    }
}

/// Womit es bei der Hauptaktion losgeht: die Stellung der Partie zum Weiterspielen, sonst die Grundstellung.
/// Mit physischem Brett stattdessen das Brett auf dem Tisch, wie es gerade dasteht.
private struct HomeBoard: View {
    var game: GameRecord?
    /// Kommt erst kurz nach dem Verbinden. Bis dahin bleibt das flache Brett, sonst spränge die Stellung.
    var live: Placement?

    /// Reißt die Verbindung ab, ist die Stellung sofort weg, das Bild braucht sie aber noch, bis es gewechselt hat.
    @State private var lastLive: Placement?

    var body: some View {
        let placement = (try? game?.game().placement) ?? .start
        // Beide Bretter nehmen gleich viel Höhe ein. Das physische kann jederzeit kommen und gehen, da darf die Hauptaktion nicht unter
        // dem Finger wegrutschen.
        TurningBoard(progress: live == nil ? 0 : 1, flat: placement, onTable: live ?? lastLive ?? placement, bottom: game?.playerSide ?? .white,
                     lastMove: game?.moves.last)
            .animation(.turn, value: live == nil)
            .containerRelativeFrame(.horizontal) { width, _ in min(width * 0.8, 440) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(live != nil ? "Stellung auf deinem Brett" : game == nil ? "Grundstellung" : "Letzte Stellung")
            .onChange(of: live, initial: true) { _, new in if let new { lastLive = new } }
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

    var symbol: String {
        switch self {
        case .computer: "cpu"
        case .twoPlayer: "person.2"
        case .online: "globe"
        }
    }
}

/// Verbindung zum Brett. Ohne Brett nur der Knopf, alles Weitere zeigt das Fenster, das er öffnet.
struct BoardStatusRow: View {
    /// Mittig unter dem Brett, linksbündig in einer Liste.
    var alignment = Alignment.leading
    /// Der volle Name nur, wo nicht schon eine Überschrift sagt, welches Brett gemeint ist.
    var connectTitle = "Brett verbinden"
    /// Aus, wo „Trennen“ schon als eigener Knopf danebensteht.
    var hasMenu = true

    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if case .connected(let name) = model.hub.state {
                VStack(alignment: alignment.horizontal, spacing: 2) {
                    if hasMenu {
                        ConnectedBoardMenu(name: name) { status(name) }.accessibilityLabel("\(name), \(detail)")
                    } else {
                        status(name).accessibilityElement(children: .combine)
                    }
                    if model.hub.isRotated {
                        Text("Brett steht gedreht. Die LEDs stimmen, die Koordinaten am Rand nicht.")
                            .font(.subheadline).foregroundStyle(Color.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .multilineTextAlignment(alignment == .center ? .center : .leading)
                .transition(.swap)
            } else {
                ConnectBoardButton(title: connectTitle).buttonStyle(.compact).transition(.swap)
            }
        }
        // So hoch wie der Knopf, damit beim Trennen nichts verrutscht.
        .frame(maxWidth: .infinity, minHeight: 44, alignment: alignment)
        .animation(.page, value: model.hub.state)
    }

    private func status(_ name: String) -> some View {
        VStack(alignment: alignment.horizontal, spacing: 2) {
            Text(name).font(.headline).foregroundStyle(Color.ink)
            HStack(spacing: 6) {
                ConnectedLabel(detail)
                if hasMenu { MenuChevron() }
            }
            .font(.subheadline)
            .foregroundStyle(hasMenu ? Color.action : Color.inkMuted)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    private var detail: String {
        guard let battery = model.hub.battery else { return "Verbunden" }
        return "Verbunden, Akku \(battery.percent) %" + (battery.isCharging ? ", lädt" : "")
    }
}

struct GameRow: View {
    var record: GameRecord
    /// Aus, wo alle Partien denselben Ursprung haben und der Titel des Fensters ihn nennt.
    var showsMark = true

    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let isStacked = typeSize.isAccessibilitySize
        let row = isStacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        row {
            if showsMark { GameMark(record: record) }
            VStack(alignment: .leading, spacing: 2) {
                // Das Ergebnis steht neben dem Titel, damit die Zeilen darunter die ganze Breite haben.
                // „Gelegenheitsspieler“ passt auf kleinen iPhones nur etwas kleiner und enger neben „Unterbrochen“. Reicht auch das nicht,
                // rückt das Ergebnis darunter, sonst bräche ein Wort mitten durch.
                ViewThatFits(in: .horizontal) {
                    if !isStacked {
                        HStack(alignment: .firstTextBaseline, spacing: 8) { heading(.body) }
                        HStack(alignment: .firstTextBaseline, spacing: 4) { heading(.callout, tracking: -0.2) }
                    }
                    VStack(alignment: .leading, spacing: 2) { heading(.body) }
                }
                if let recognition { Text(recognition).font(.subheadline).fixedSize(horizontal: false, vertical: true) }
                // Umbrochen wird nur zwischen den Angaben, nicht zwischen „Elo“ und der Zahl.
                Text(details.map { $0.replacing(" ", with: "\u{00A0}") }.joined(separator: ", ")).font(.subheadline).foregroundStyle(Color.inkMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(([record.title, record.spokenMark, result ?? "Ergebnis offen", recognition].compactMap(\.self) + details).joined(separator: ", "))
    }

    @ViewBuilder private func heading(_ font: Font, tracking: CGFloat = 0) -> some View {
        Text(record.title).font(font.weight(.medium)).tracking(tracking).frame(maxWidth: .infinity, alignment: .leading)
        if let result { Text(result).font(.subheadline.weight(.medium)).foregroundStyle(isWon ? Color.good : .inkMuted) }
    }

    private var recognition: String? { model.progress[record.id]?.recognition(in: record) }

    private var result: String? {
        if record.isInterrupted { return "Unterbrochen" }
        return record.isTwoPlayer ? record.neutralResult : record.outcome?.title(for: record.playerSide)
    }
    private var isWon: Bool { !record.isTwoPlayer && record.outcome?.winner == record.playerSide }

    private var details: [String] {
        let date = record.lastPlayedAt.formatted(.dateTime.day().month(.abbreviated))
        let count = (record.moves.count + 1) / 2
        let moves = "\(count) \(count == 1 ? "Zug" : "Züge")"
        // Den Gegner nennt der Titel in Worten, die Zahl steht nur leise dabei.
        return [date, moves, record.opponent?.elo.map { "Elo \($0)" }].compactMap(\.self)
    }
}

/// Sieht aus wie der runde Glasknopf der Kopfleiste. Echtes Glas (`glassEffect`, `.glass`) stürzt an dieser Stelle in iOS 27 gelegentlich ab,
/// wenn man von den Partien zurückkommt und die Einstellungen öffnet (#138).
private struct GlassLookCircle: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark
        let light = Color.white.opacity(isDark ? 0.24 : 1)
        Circle()
            .fill(.regularMaterial)
            .fill(.white.opacity(isDark ? 0.07 : 0.4))
            .strokeBorder(LinearGradient(colors: [light, .white.opacity(0), light], startPoint: .top, endPoint: .bottom), lineWidth: 1)
            .background { Circle().inset(by: -0.5).fill(.black.opacity(isDark ? 0.7 : 0.25)) }
    }
}
