import BoardLink
import ChessDomain
import LichessKit
import PlaySession
import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var notice: Notice?
    @State private var screen = CGSize(width: 375, height: 812)
    /// Bis unter die Kopfleiste.
    @State private var top: CGFloat = 94
    /// Eigener Zustand, weil die Kopfleiste nur mit `withAnimation` einblendet.
    @State private var hasButtons = false

    var body: some View {
        let isHere = model.arrival.step >= .introducing
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: typeSize > .xLarge ? 8 : -HomeBoard.freeCorner) {
                    HomeBoard(game: model.currentGame, live: model.hub.state.isConnected ? model.hub.livePlacement : nil)
                    BoardStatusRow().modifier(Arriving(rises: false))
                }
                .background(alignment: .bottom) { HomeBackdrop() }
                // Der Brettstatus gehört zum Brett, nicht zu den Wegen in die Partie.
                .padding(.bottom, 8)
                VStack(spacing: 8) {
                    if let game = model.currentGame {
                        MainBar(piece: Piece(game.playerSide, .king), title: "Weiterspielen",
                                subtitle: game.progress) { model.resume(game) }
                        NewGameButtons(offersComputer: true)
                    } else {
                        MainBar(piece: Piece(.white, .knight), title: "Neue Partie",
                                subtitle: "Computer-Gegner") { model.path.append(.newGame(.computer)) }
                        NewGameButtons()
                    }
                    // Erst wenn das Banner fort ist, sonst stünde es zweimal da.
                    if let waiting = model.lobby?.waiting {
                        Button("Einladung von \(waiting.name) ansehen") { model.showInvitations() }.buttonStyle(.quiet)
                    }
                }
                .modifier(Arriving())
                if let news = model.news { NewsRow(release: news, notice: $notice).modifier(Arriving()) }
                if !model.games.isEmpty {
                    recentGames.modifier(Arriving())
                } else {
                    // Sonst führt der Weg dorthin über die Partieliste, die es hier noch nicht gibt.
                    VStack(spacing: 8) {
                        StoredGamesButton().buttonStyle(.quiet)
                        ForEach(ChessPlatform.allCases.filter { model.accountName($0) != nil }) { platform in
                            Button("Partien von \(platform.title) importieren") { model.showGames(from: platform) }.buttonStyle(.quiet)
                        }
                    }
                    .modifier(Arriving())
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
            // Kommt oder geht mit dem Brett eine Zeile, rückt der Rest ruhig nach.
            .animation(.page, value: model.hub.state.isConnected)
            .animation(.page, value: model.hub.newGames > 0)
            .animation(.page, value: model.lobby?.waiting?.id)
        }
        .environment(\.passingLight, PassingLight(arrival: model.arrival, screen: screen))
        .onGeometryChange(for: CGSize.self) {
            CGSize(width: $0.size.width, height: $0.size.height + $0.safeAreaInsets.top + $0.safeAreaInsets.bottom)
        } action: { screen = $0 }
        .onChange(of: isHere, initial: true) { before, now in
            withAnimation(before == now || model.arrival.isCutShort ? nil : .page) { hasButtons = now }
        }
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { top = $0 }
        .notice($notice)
        .deletionNotice()
        .screen()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // Sonst schauen die Knöpfe über die obere Kante der Einführung.
            if !model.isShowingIntro {
                if hasButtons { ToolbarItem(placement: .topBarLeading) { ProfileButton() } }
                ToolbarItem(placement: .principal) {
                    // Richtet sich nach dem Gerät statt nach der Schriftgröße, denn die Kopfleiste wächst nicht mit.
                    AppName(size: min(34 * screen.width / 375, 40), light: PassingLight(arrival: model.arrival, screen: screen), top: top - 44)
                        .frame(height: 44)
                        .accessibilityAddTraits(.isHeader)
                }
                if hasButtons {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Einstellungen", systemImage: "gearshape") { model.path.append(.settings) }.tint(Color.ink)
                    }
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

/// Was nach dem Start der App erst kommt, wenn Brett und Name dastehen. Überall gleich, damit es als eine Einheit erscheint.
private struct Arriving: ViewModifier {
    var rises = true

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let isHere = model.arrival.step >= .introducing
        content
            // Nicht 0: Sonst zeichnet SwiftUI es erst beim Auftauchen, und das stockt.
            .opacity(isHere ? 1 : 0.002)
            .offset(y: isHere || !rises || reduceMotion ? 0 : 8)
            .animation(model.arrival.isCutShort ? nil : .page, value: isHere)
    }
}

/// Der Name der App. Beim Start läuft das Licht einmal darüber.
private struct AppName: View {
    var size: CGFloat
    var light: PassingLight
    /// Oberkante der Kopfleiste. Gemessen sähe die Schrift dort nur ihre eigene kleine Welt.
    var top: CGFloat

    @State private var width: CGFloat = 160
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: light.arrival.step != .light)) { context in
            Text(Bundle.main.appName).font(.brand(size: size)).foregroundStyle(style(at: context.date)).lineLimit(1).fixedSize()
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        }
        // Erst mit dem Licht, sonst schaut der Name über die Einführung, während sie noch ausblendet.
        .opacity(isBehindIntro ? 0 : 1)
        .animation(.page, value: isBehindIntro)
    }

    private var isBehindIntro: Bool { light.arrival.hasBoard && light.arrival.step == .waiting }

    private func style(at date: Date) -> AnyShapeStyle {
        let progress = light.arrival.light(at: date)
        guard progress < 1, !reduceMotion else { return AnyShapeStyle(Color.ink) }
        return AnyShapeStyle(light.onText(progress, in: CGRect(x: (light.screen.width - width) / 2, y: top, width: width, height: 44), isDark: colorScheme == .dark))
    }
}

/// Womit es bei der Hauptaktion losgeht: die Stellung der Partie zum Weiterspielen, sonst die Grundstellung.
/// Mit Bluetooth-Schachbrett stattdessen, was gerade darauf steht.
private struct HomeBoard: View {
    /// So hoch ist neben der vorderen Ecke links Platz für den Brettstatus.
    static let freeCorner: CGFloat = 22

    var game: GameRecord?
    /// Kommt erst kurz nach dem Verbinden.
    var live: Placement?

    @Environment(AppModel.self) private var model

    var body: some View {
        let placement = (try? game?.game().placement) ?? .start
        // Ohne den leeren Streifen unter dem Brett, damit nah darunter steht, was zu ihm gehört.
        Color.clear
            .aspectRatio(CGSize(width: TableBoard.extent.width, height: TableBoard.extent.height - TableBoard.spareBelow), contentMode: .fit)
            .overlay(alignment: .top) {
                TableBoard(placement: live ?? placement, bottom: game?.playerSide ?? .white, lastMove: live == nil ? game?.moves.last : nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.homeBoard = $0 }
            }
            .containerRelativeFrame(.horizontal) { width, _ in min(width * TableBoard.share, 500) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(live != nil ? "Stellung auf deinem Brett" : game == nil ? "Grundstellung" : "Letzte Stellung")
    }
}

/// Grüner Schimmer hinter Name und Brett, der vor der Hauptaktion ausläuft. Ohne Muster, das Brett ist schon eins.
private struct HomeBackdrop: View {
    /// Oben weiter als der Bildschirm, falls man ihn herunterzieht.
    private static let above: CGFloat = 800

    var body: some View {
        VStack(spacing: 0) {
            Color("Backdrop")
            LinearGradient(colors: [Color("Backdrop"), Color("Backdrop").opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 360)
        }
        .containerRelativeFrame(.horizontal)
        .frame(height: Self.above)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Wege zu einer neuen Partie, leiser als die Hauptaktion. Gegen den Computer nur, solange die „Weiterspielen“ heißt.
private struct NewGameButtons: View {
    var offersComputer = false

    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize > .xLarge ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            if offersComputer { button("Computer", "Neue Partie", .computer, .newGame(.computer)) }
            button("Zu zweit", "Vor Ort oder online", .twoPlayer, .playTogether).accessibilityHint("Neue Partie")
        }
    }

    private func button(_ title: String, _ detail: String, _ kind: GameKind, _ route: Route) -> some View {
        Button { model.path.append(route) } label: {
            VStack(spacing: 2) {
                HStack(spacing: 8) {
                    Image(systemName: kind.symbol).accessibilityHidden(true)
                    Text(title)
                }
                Text(detail).font(.footnote).foregroundStyle(Color.inkMuted)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
        .buttonStyle(.secondary)
    }
}

extension GameKind {
    var symbol: String {
        switch self {
        case .computer: "cpu"
        case .twoPlayer, .twoDevices: "person.2"
        case .online: "globe"
        }
    }
}

/// Verbindung zum Brett. Ohne Brett nur der Knopf, alles Weitere zeigt das Fenster, das er öffnet. Bricht sie ab, bleibt der Name
/// stehen, denn die App verbindet es von selbst wieder.
struct BoardStatusRow: View {
    /// Aus, wo „Trennen“ schon als eigener Knopf danebensteht.
    var hasMenu = true

    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Nach dem Start steht kurz „Verbinden“ da, danach genügt das Zeichen. Bei großer Schrift bleibt das Wort:
    /// Der Knopf hat dort eine eigene Zeile, ohne Wort würde nichts frei.
    private var showsWord: Bool { model.arrival.step < .settled || typeSize > .xLarge }

    var body: some View {
        Group {
            if let name = model.hub.boardName {
                VStack(alignment: .leading, spacing: 2) {
                    if hasMenu {
                        ConnectedBoardMenu(name: name) { status(name) }.accessibilityLabel("\(name), \(detail)")
                    } else {
                        status(name).accessibilityElement(children: .combine)
                    }
                    if model.hub.isRotated, model.hub.state.isConnected {
                        Text("Brett steht gedreht. Seine LEDs stimmen, die Koordinaten auf seinem Rand nicht.")
                            .font(.subheadline).foregroundStyle(Color.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .multilineTextAlignment(.leading)
                .id(model.hub.isReconnecting)
                .transition(.swap)
            } else {
                ConnectBoardButton(showsWord: showsWord).buttonStyle(CompactButtonStyle(isRound: !showsWord)).transition(.swap)
            }
        }
        // So hoch wie der Knopf, damit beim Trennen nichts verrutscht.
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .animation(.page, value: model.hub.state)
        .animation(reduceMotion || model.arrival.isCutShort ? nil : .rearrange, value: showsWord)
    }

    private func status(_ name: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.headline).foregroundStyle(Color.ink)
            HStack(spacing: 6) {
                if model.hub.isReconnecting { ConnectedLabel.reconnecting } else { ConnectedLabel(detail) }
                if hasMenu { MenuChevron() }
            }
            .font(.subheadline)
            .foregroundStyle(Color.inkMuted)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    private var detail: String {
        if model.hub.isReconnecting { return ConnectedLabel.reconnecting.text }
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
