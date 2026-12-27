import ChessDomain
import LichessKit
import PlaySession
import SwiftUI

// Über Lichess spielen: Einrichtung und Meldungen während der Partie.

/// Gegner, Farbe und Bedenkzeit. Ohne Anmeldung nur, wozu sie gut ist.
struct OnlineGameView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NewGameScreen(title: "Online") {
            if model.lichess.canPlay { choices } else { invitation }
        } bar: {
            OnlineStart()
        }
        .animation(.page, value: isWaiting)
        .onAppear { model.openLobby() }
        .onDisappear {
            model.closeLobby()
            // Der Bildschirm der Partie hält das iPhone selbst wach.
            if !model.path.contains(.game) { UIApplication.shared.isIdleTimerDisabled = false }
        }
        .onChange(of: model.lichess.canPlay) { model.openLobby() }
        // Im Hintergrund kappt iOS die Verbindung, ohne es zu melden.
        .onChange(of: scenePhase) { old, phase in if phase == .active, old != .active { model.lobby?.open() } }
        .onChange(of: model.lobby?.notice) { _, notice in if notice == .signedOut { model.lichess.reject() } }
        .onChange(of: isWaiting) { UIApplication.shared.isIdleTimerDisabled = isWaiting }
    }

    private var isWaiting: Bool { model.lobby?.wait != nil }

    private var invitation: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Spiel über Lichess").font(.headline)
            Text("Du forderst Freunde heraus oder findest einen Gegner in deiner Stärke. Der andere braucht weder diese App noch ein elektronisches Brett.")
                .foregroundStyle(Color.inkMuted)
            if model.lichess.name != nil {
                Text("Du bist schon angemeldet, aber nur zum Speichern deiner Partien. Stimm bei Lichess einmal zu, damit die App deine Züge schicken darf.")
                    .foregroundStyle(Color.inkMuted)
            }
            if let problem = model.lichess.problem { Text(problem.text) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .panel()
    }

    @ViewBuilder private var choices: some View {
        @Bindable var settings = model.settings
        let isStranger = settings.onlineRival == .stranger
        if let lobby = model.lobby { OpenOffers(lobby: lobby) }
        Group {
            NewGameQuestion(text: "Gegen wen?") {
                OpponentRow()
                if settings.onlineRival == .link {
                    Text("Du bekommst einen Link zum Verschicken. Wer ihn zuerst annimmt, spielt gegen dich.")
                        .foregroundStyle(Color.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                OptionList {
                    BoardRow()
                    if !isStranger { ChoiceRow(title: "Deine Farbe", options: SideChoice.online, selection: $settings.onlineSide) { $0.title } }
                    TimeControlRow(selection: timeControl, options: TimeControl.presets.filter { $0.isAllowedOnline(withStranger: isStranger) })
                    ToggleRow(title: "Gewertet", detail: ratedHint, isOn: $settings.playsRated)
                }
                Text("Coach und Tipps sind online aus, denn Lichess verbietet Hilfe. Auswerten kannst du danach.")
                    .font(.footnote)
                    .foregroundStyle(Color.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16)
            }
        }
        .disabled(isWaiting)
        .opacity(isWaiting ? 0.4 : 1)
    }

    private var ratedHint: String {
        // Ungewertet kann den Link auch jemand ohne Konto annehmen.
        model.settings.onlineRival == .link ? "Dein Gegner braucht dann ein Konto" : "Ändert deine Wertung bei Lichess"
    }

    private var timeControl: Binding<TimeControl?> {
        Binding { model.settings.onlineChoice } set: { if let new = $0 { model.settings.onlineTimeControl = new } }
    }
}

enum OnlineRival: Equatable {
    case stranger, link
    case friend(String)
}

extension AppSettings {
    var onlineRival: OnlineRival {
        switch onlineWay {
        case .seek: .stranger
        case .link: .link
        // Ohne Namen ist die Suche vorgewählt, dann geht es ohne Tippen los.
        case .name: friendName.isEmpty ? .stranger : .friend(friendName)
        }
    }
    /// Zufallsgegner gibt es nur mit längerer Bedenkzeit. Die eigene Wahl bleibt für Freunde erhalten.
    var onlineChoice: TimeControl { onlineTimeControl.isAllowedOnline(withStranger: onlineRival == .stranger) ? onlineTimeControl : .onlineStandard }
}

/// Zufallsgegner, jemand per Link, die letzten Gegner und ein neuer Name nebeneinander.
private struct OpponentRow: View {
    @Environment(AppModel.self) private var model
    @State private var isTyping = false
    @State private var typed = ""

    var body: some View {
        let chosen = model.settings.onlineRival
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 12) {
                PersonTile(name: "Zufall", isSelected: chosen == .stranger) { model.settings.onlineWay = .seek } face: { Image(systemName: "shuffle") }
                PersonTile(name: "Per Link", isSelected: chosen == .link) { model.settings.onlineWay = .link } face: { Image(systemName: "link") }
                ForEach(friends, id: \.self) { friend in
                    PersonTile(name: friend, isSelected: chosen == .friend(friend)) { choose(friend) } face: { Text(friend.prefix(1).uppercased()) }
                }
                PersonTile(name: "Name") {
                    typed = ""
                    isTyping = true
                } face: { Image(systemName: "plus") }
                    .accessibilityHint("Jemanden bei Lichess herausfordern")
            }
            // Platz für den Haken, der über den Kreis ragt.
            .padding(.vertical, 4)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .sensoryFeedback(.selection, trigger: chosen)
        .alert("Name bei Lichess", isPresented: $isTyping) {
            TextField("Name", text: $typed)
                .textContentType(.username)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            Button("Abbrechen", role: .cancel) {}
            Button("Übernehmen") { choose(name) }.disabled(!OnlineLobby.isName(name))
        } message: {
            Text("Wen möchtest du herausfordern?")
        }
    }

    private var name: String { typed.trimmingCharacters(in: .whitespaces) }

    /// Ein neu eingetippter Name steht vorn, bekannte behalten ihren Platz.
    private var friends: [String] {
        let recent = Array(model.gameLibrary.records.friends.prefix(6)), last = model.settings.friendName
        return last.isEmpty || recent.contains(last) ? recent : [last] + recent
    }

    private func choose(_ friend: String) {
        model.settings.friendName = friend
        model.settings.onlineWay = .name
    }
}

/// Was bei Lichess schon auf dich wartet.
private struct OpenOffers: View {
    let lobby: OnlineLobby

    var body: some View {
        if lobby.running != nil || !lobby.challenges.isEmpty {
            VStack(spacing: 0) {
                if let running = lobby.running {
                    row("Deine Partie gegen \(running.opponent.name) läuft", nil) {
                        Button("Weiterspielen") { lobby.joinRunning() }
                    }
                }
                ForEach(lobby.challenges) { challenge in
                    if lobby.running != nil || challenge.id != lobby.challenges.first?.id { Divider().overlay(Color.hairline).padding(.leading, 16) }
                    row("\(challenge.challenger?.name ?? "Jemand") fordert dich heraus", detail(challenge)) {
                        Button("Annehmen") { lobby.accept(challenge) }
                        Button("Ablehnen", role: .destructive) { lobby.decline(challenge) }
                    }
                }
            }
            .panel()
        }
    }

    private func detail(_ challenge: LichessChallenge) -> String {
        let control = TimeControl(minutes: (challenge.clockLimit ?? 0) / 60, increment: challenge.clockIncrement)
        return "\(Optional(control).title), \(challenge.isRated ? "gewertet" : "ungewertet")"
    }

    private func row(_ title: String, _ detail: String?, @ViewBuilder buttons: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium))
                if let detail { Text(detail).font(.subheadline).foregroundStyle(Color.inkMuted) }
            }
            .fixedSize(horizontal: false, vertical: true)
            AnswerButtons { buttons() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

/// Hauptaktion am unteren Rand. Während des Wartens steht dort, worauf.
struct OnlineStart: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if !model.lichess.canPlay {
            MainBar(piece: Piece(.white, .knight), title: model.lichess.isSigningIn ? "Anmeldung läuft" : "Bei Lichess anmelden",
                    subtitle: "Ein kostenloses Konto genügt", symbol: "chevron.right") { model.signInToLichess() }
                .disabled(model.lichess.isSigningIn)
        } else if let wait = model.lobby?.wait {
            // Neben dem Knopf bliebe bei sehr großer Schrift nur Platz für einzelne Silben.
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
            VStack(spacing: 12) {
                layout {
                    ProgressView()
                    VStack(alignment: .leading, spacing: 2) {
                        Text(wait.text).font(.headline).lineLimit(2)
                        Text(wait.detail).font(.subheadline).foregroundStyle(Color.inkMuted)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Abbrechen") { model.lobby?.cancel() }.buttonStyle(.compact).fixedSize()
                }
                .padding(16)
                .panel()
                .accessibilityElement(children: .contain)
                if let link = wait.link {
                    ShareLink(item: link, message: Text(invitation)) { Text("Link verschicken") }.buttonStyle(.primary)
                }
            }
        } else {
            VStack(spacing: 12) {
                if let notice = model.lobby?.notice {
                    Text(notice.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .panel()
                        .accessibilityIdentifier("online-meldung")
                }
                start
            }
        }
    }

    /// Begleittext zum Link in der Nachricht.
    private var invitation: String {
        let settings = model.settings
        return "Spiel mit mir eine Partie Schach, \(Optional(settings.onlineChoice).title). " + (settings.playsRated ? "Du brauchst ein Konto bei Lichess." : "Der Browser genügt.")
    }

    @ViewBuilder private var start: some View {
        let settings = model.settings
        switch settings.onlineRival {
        case .friend(let friend):
            MainBar(piece: Piece(.white, .knight), title: "\(friend) herausfordern", subtitle: Optional(settings.onlineChoice).title) {
                model.lobby?.challenge(friend, settings.onlineChoice, isRated: settings.playsRated, side: settings.onlineSide.fixed())
            }
        case .link:
            MainBar(piece: Piece(.white, .knight), title: "Link erstellen", subtitle: Optional(settings.onlineChoice).title) {
                model.lobby?.invite(settings.onlineChoice, isRated: settings.playsRated, side: settings.onlineSide.fixed())
            }
        case .stranger:
            MainBar(piece: Piece(.white, .knight), title: "Gegner suchen", subtitle: "Farbe wird gelost") {
                model.lobby?.seek(settings.onlineChoice, isRated: settings.playsRated)
            }
        }
    }
}

/// Meldungen zur laufenden Online-Partie, unter dem Brett an der Stelle des Coachs.
struct OnlinePanel: View {
    let online: OnlinePlay
    var name: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let problem = online.problem { note(problem.text) }
            if online.isSynced, !online.isConnected, online.problem == nil { note("Verbindung zu Lichess verloren, verbinde neu. Deine Uhr läuft weiter.") }
            if let offer = online.offer {
                question(offer == .draw ? "\(name) bietet Remis an." : "\(name) möchte einen Zug zurücknehmen.") {
                    Button("Annehmen") { online.answer(true) }
                    Button("Ablehnen", role: .destructive) { online.answer(false) }
                }
            }
            if online.isOpponentGone {
                if online.canClaimWin {
                    question("\(name) ist nicht zurückgekommen.") { Button("Sieg beanspruchen") { online.claimVictory() } }
                } else {
                    note("\(name) ist gerade nicht verbunden.")
                }
            }
            if let asked = online.asked { note(asked == .draw ? "Du hast Remis angeboten." : "Du hast darum gebeten, einen Zug zurückzunehmen.") }
        }
        .animation(.page, value: online.offer)
        .sensoryFeedback(.impact(weight: .light), trigger: online.offer) { _, new in new != nil }
        .onChange(of: online.offer) { _, offer in
            if let offer { AccessibilityNotification.Announcement(offer == .draw ? "\(name) bietet Remis an" : "\(name) möchte einen Zug zurücknehmen").post() }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).foregroundStyle(Color.inkMuted).fixedSize(horizontal: false, vertical: true)
    }

    private func question(_ text: String, @ViewBuilder buttons: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text).font(.body.weight(.medium)).fixedSize(horizontal: false, vertical: true)
            AnswerButtons { buttons() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .panel()
    }
}
