import BoardLink
import ChessDomain
import LichessKit
import PlaySession
import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var notice: Notice?

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 8) {
                    VStack(spacing: -HomeBackdrop.overlap) {
                        Text(Bundle.main.appName).font(.largeTitle.bold()).lineLimit(1).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
                        HomeBoard(game: model.currentGame, live: model.hub.state.isConnected ? model.hub.livePlacement : nil)
                    }
                    .background(alignment: .bottom) { HomeBackdrop() }
                    BoardStatusRow(alignment: .center)
                }
                // Der Knopf gehört zum Brett, darunter genügt deshalb wenig mehr Abstand als darüber.
                .padding(.bottom, -8)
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
                    // Erst wenn das Banner fort ist, sonst stünde es zweimal da.
                    if let waiting = model.lobby?.waiting {
                        Button("Einladung von \(waiting.name) ansehen") { model.showInvitations() }.buttonStyle(.quiet)
                    }
                }
                if let news = model.news { NewsRow(release: news, notice: $notice) }
                if !model.games.isEmpty {
                    recentGames
                } else {
                    // Sonst führt der Weg dorthin über die Partieliste, die es hier noch nicht gibt.
                    VStack(spacing: 8) {
                        StoredGamesButton().buttonStyle(.quiet)
                        ForEach(ChessPlatform.allCases.filter { model.accountName($0) != nil }) { platform in
                            Button("Partien von \(platform.title) importieren") { model.showGames(from: platform) }.buttonStyle(.quiet)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
            // Kommt oder geht mit dem Brett eine Zeile, rückt der Rest ruhig nach.
            .animation(.page, value: model.hub.state.isConnected)
            .animation(.page, value: model.hub.newGames > 0)
            .animation(.page, value: model.lobby?.waiting?.id)
        }
        .notice($notice)
        .deletionNotice()
        .screen()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // Sonst schauen die Knöpfe über die obere Kante der Einführung.
            if !model.isShowingIntro {
                ToolbarItem(placement: .topBarLeading) { ProfileButton() }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Einstellungen", systemImage: "gearshape") { model.path.append(.settings) }.tint(Color.ink)
                }
            }
        }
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
/// Mit Bluetooth-Schachbrett stattdessen, was gerade darauf steht.
private struct HomeBoard: View {
    var game: GameRecord?
    /// Kommt erst kurz nach dem Verbinden.
    var live: Placement?

    var body: some View {
        let placement = (try? game?.game().placement) ?? .start
        // Ohne den leeren Streifen unter dem Brett, damit nah darunter steht, was zu ihm gehört.
        Color.clear
            .aspectRatio(CGSize(width: TableBoard.extent.width, height: TableBoard.extent.height - TableBoard.spareBelow), contentMode: .fit)
            .overlay(alignment: .top) {
                TableBoard(placement: live ?? placement, bottom: game?.playerSide ?? .white, lastMove: live == nil ? game?.moves.last : nil)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .containerRelativeFrame(.horizontal) { width, _ in min(width * TableBoard.share, 500) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(live != nil ? "Stellung auf deinem Brett" : game == nil ? "Grundstellung" : "Letzte Stellung")
    }
}

/// Hinter Titel und Brett: dessen Felder gehen groß und blass auf dem Tisch weiter und laufen aus, bevor die Hauptaktion kommt.
/// Nur Grund, deshalb so zart, dass man das Brett zuerst sieht.
private struct HomeBackdrop: View {
    /// So weit reicht der Titel in den leeren Streifen über dem Brett. Ist oben links eine hohe Figur, steht sie davor.
    static let overlap: CGFloat = 20

    /// Wie weit der Grund über das Brett hinausreicht. Oben auch, wenn man den Bildschirm herunterzieht.
    private static let above: CGFloat = 800, below: CGFloat = 76
    /// Ein Feld des Grunds ist so breit wie ein halbes Brett samt Rahmen, seine Ecken liegen also genau unter denen des Bretts.
    private static let field = 4.5

    var body: some View {
        Canvas { context, size in
            let cell = min(size.width * TableBoard.share, 500) / TableBoard.extent.width
            let bottom = size.height - Self.below
            let centre = CGPoint(x: size.width / 2, y: bottom - (TableBoard.extent.height / 2 - TableBoard.spareBelow) * cell)
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color("Backdrop")))
            var fields = Path()
            for row in -9..<9 {
                for column in -9..<9 where (row + column).isMultiple(of: 2) {
                    fields.addRect(CGRect(x: Double(column) * Self.field, y: Double(row) * Self.field, width: Self.field, height: Self.field))
                }
            }
            let onTable = CGAffineTransform(translationX: centre.x, y: centre.y).scaledBy(x: cell, y: cell * TableGeometry.flatness).rotated(by: TableGeometry.turn)
            context.fill(fields.applying(onTable), with: .color(Color("BackdropField")))
        }
        .mask {
            VStack(spacing: 0) {
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 330)
            }
        }
        .containerRelativeFrame(.horizontal)
        .frame(height: Self.above)
        .offset(y: Self.below)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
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
                        Text("Brett steht gedreht. Seine LEDs stimmen, die Koordinaten auf seinem Rand nicht.")
                            .font(.subheadline).foregroundStyle(Color.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .multilineTextAlignment(alignment == .center ? .center : .leading)
                .transition(.swap)
            } else {
                ConnectBoardButton().buttonStyle(.compact).transition(.swap)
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
            .foregroundStyle(Color.inkMuted)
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
        if let result { Text(result).font(.subheadline.weight(.medium)).foregroundStyle(isWon ? Color.ink : .inkMuted) }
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
