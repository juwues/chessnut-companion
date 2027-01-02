import AVFoundation
import ChessDomain
import CoreImage.CIFilterBuiltins
import PlaySession
import SwiftUI
import VisionKit

// Eine Partie an zwei iPhones: Einladen, Beitreten und Meldungen während der Partie.

/// Das eine iPhone zeigt den Code, das andere scannt ihn. Sobald sich beide gefunden haben, beginnt die Partie von selbst.
struct NearbyPairingView: View {
    let pairing: NearbyPairing

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    private var waitingTime: Duration? { pairing.play.flatMap { $0.problem != nil ? nil : $0.isHost ? .usualPairing : .usualConnecting } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if let play = pairing.play {
                        if play.isHost { InvitationCode(play: play) } else { JoiningMessage(play: play) }
                    } else {
                        CodeScanner(pairing: pairing)
                    }
                }
                .frame(maxWidth: 560, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(16)
            }
            .scrollBounceBehavior(.basedOnSize)
            .screen()
            .offersConnectionHelp(after: waitingTime)
            .navigationTitle(pairing.play?.isHost == true ? "Einladen" : "Beitreten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        // Im Hintergrund kappt iOS die Verbindung, ohne es zu melden.
        .onChange(of: scenePhase == .background) { _, isInBackground in pairing.play?.setInBackground(isInBackground) }
    }
}

private struct InvitationCode: View {
    let play: NearbyPlay

    var body: some View {
        CodeImage(text: play.code.absoluteString)
        if let problem = play.problem {
            NearbyProblem(problem: problem)
        } else {
            WindowMessage("Lass deinen Code scannen", "Dafür auf dem anderen Gerät „Zu zweit“ öffnen, „Jeder am eigenen Gerät“ wählen und auf „Code scannen“ tippen. Danach geht es sofort los.")
                .fixedSize(horizontal: false, vertical: true)
            ConnectionNote(text: "Eure Geräte verbinden sich über WLAN. Schaltet es auf beiden ein, Internet braucht ihr nicht.")
        }
    }
}

/// Womit und wie sich die Geräte finden, leise unter dem, was zu tun ist.
struct ConnectionNote: View {
    var text: String
    var isSearching = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Label {
            Text(text).foregroundStyle(Color.inkMuted).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "wifi").fontWeight(.semibold).foregroundStyle(Color.connection)
                .symbolEffect(.variableColor.iterative, options: .repeat(.continuous), isActive: isSearching && !reduceMotion)
        }
        .font(.footnote)
    }
}

/// Auch im dunklen Erscheinungsbild schwarz auf weiß mit Rand, sonst erkennen ihn manche Kameras nicht.
struct CodeImage: View {
    var text: String

    var body: some View {
        Group {
            if let image = Self.image(text) {
                Image(decorative: image, scale: 1).interpolation(.none).resizable().scaledToFit()
            }
        }
        .padding(20)
        .background(.white, in: .rect(cornerRadius: 22))
        .containerRelativeFrame(.horizontal) { width, _ in min(width * 0.72, 340) }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Code zum Scannen")
        .accessibilityIdentifier("einladung")
    }

    private static func image(_ text: String) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        return filter.outputImage.flatMap { CIContext().createCGImage($0, from: $0.extent) }
    }
}

private struct JoiningMessage: View {
    let play: NearbyPlay
    /// Meist dauert es eine Sekunde. Wer länger wartet, soll das wissen und Hilfe finden.
    @State private var isSlow = false

    var body: some View {
        if let problem = play.problem {
            DevicePairPicture(symbol: "wifi.slash", isConnection: false)
            NearbyProblem(problem: problem)
        } else {
            VStack(alignment: .leading, spacing: 24) {
                // Dort, wo eben noch die Kamera war.
                Color.surface
                    .aspectRatio(1, contentMode: .fit)
                    .clipShape(.rect(cornerRadius: 22))
                    .overlay { DevicePairPicture(symbol: "wifi", isSearching: true) }
                WindowMessage("Geräte werden verbunden", isSlow
                    ? "Das dauert länger als sonst. Lasst die App auf beiden Geräten offen, die Suche läuft noch."
                    : "Sie verbinden sich über WLAN, ganz ohne Internet. Lasst die App auf beiden Geräten offen.")
                    .fixedSize(horizontal: false, vertical: true)
            }
            .task {
                try? await Task.sleep(for: .usualConnecting)
                if !Task.isCancelled { isSlow = true }
            }
        }
    }
}

extension View {
    /// Bietet unten Hilfe an, wenn sich die Geräte nach dieser Zeit noch nicht gefunden haben. `nil`: Gerade sucht niemand.
    func offersConnectionHelp(after delay: Duration?) -> some View { modifier(ConnectionHelpOffer(delay: delay)) }
}

private struct ConnectionHelpOffer: ViewModifier {
    var delay: Duration?

    /// Nach welcher Wartezeit die Hilfe kam. Beginnt danach etwas anderes, gilt sie nicht mehr.
    @State private var offered: Duration?
    @State private var isShown = false

    private var isOffered: Bool { delay != nil && offered == delay }

    func body(content: Content) -> some View {
        content
            .safeAreaBar(edge: .bottom, spacing: 0) {
                if isOffered {
                    Button("Hilfe beim Verbinden") { isShown = true }
                        .buttonStyle(.secondary)
                        .frame(maxWidth: 560)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .bottomBar()
                        .transition(.opacity)
                }
            }
            .animation(.fade, value: isOffered)
            .task(id: delay) {
                guard let delay, !isOffered else { return }
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled else { return }
                offered = delay
                AccessibilityNotification.Announcement("Hilfe beim Verbinden ist jetzt da.").post()
                #if DEBUG
                if Demo.showsConnectionHelp { isShown = true }
                #endif
            }
            .onChange(of: delay) { isShown = false }
            .navigationDestination(isPresented: $isShown) { ConnectionHelpView() }
    }
}

extension Duration {
    /// Der Code ist gescannt, meist dauert es jetzt eine Sekunde.
    static let usualConnecting = Duration.seconds(8)
    /// Hier ist Zeit, den Code erst einmal zu scannen oder die App am anderen Gerät zu öffnen.
    static let usualPairing = Duration.seconds(20)
}

/// Warum sich zwei Geräte nicht finden, das Wahrscheinlichste zuerst. Haben sie sich gefunden, schließt sich das ganze Fenster.
private struct ConnectionHelpView: View {
    /// Der Zugriff steht zuletzt, denn der Knopf darunter führt genau dorthin.
    private static let tips = [
        WindowTip(symbol: "tram.fill", title: "Netz im Zug, Hotel oder Café trennen", text: "Dort lässt das WLAN Geräte oft nicht zueinander. Tippt im Kontrollzentrum auf das WLAN-Zeichen: Das trennt nur das Netz und reicht schon."),
        WindowTip(symbol: "wifi", title: "WLAN nicht ganz ausschalten", text: "In den Einstellungen muss es an sein, auch im Flugmodus. Ein Netz braucht ihr nicht."),
        WindowTip(symbol: "lock.shield", title: "VPN ausschalten", text: "Manche VPN-Apps sperren Geräte in der Nähe aus."),
        WindowTip(symbol: "personalhotspot", title: "Eigenes Netz öffnen", text: "Schaltet an einem iPhone den persönlichen Hotspot ein und verbindet das andere Gerät damit."),
        WindowTip(symbol: "gearshape", title: "Zugriff erlauben", text: "„Lokales Netzwerk“ muss für diese App an sein."),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                WindowMessage("Prüft das auf beiden Geräten", "Habt ihr die App dafür verlassen, geht die Suche danach von selbst weiter.")
                VStack(spacing: 12) {
                    WindowTips(tips: Self.tips)
                    SettingsButton()
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .screen()
        .navigationTitle("Hilfe beim Verbinden")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct NearbyProblem: View {
    var problem: NearbyPlay.Problem

    var body: some View {
        WindowMessage(problem.title, problem.text).fixedSize(horizontal: false, vertical: true)
        if problem == .notAllowed { SettingsButton() }
    }
}

private struct SettingsButton: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button("Einstellungen öffnen") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }.buttonStyle(.secondary)
    }
}

// MARK: - Scannen

private struct CodeScanner: View {
    let pairing: NearbyPairing

    @Environment(AppModel.self) private var model
    @State private var isAllowed: Bool?

    var body: some View {
        Group {
            if isAllowed == false {
                DevicePairPicture(symbol: "qrcode", isConnection: false)
                WindowMessage("Die App darf die Kamera nicht benutzen", "Erlaube es in den Einstellungen. Oder scanne den Code mit der Kamera-App, sie öffnet dann diese App.")
                    .fixedSize(horizontal: false, vertical: true)
                SettingsButton()
            } else {
                Group { if isAllowed == true { CameraView { model.joinNearby($0) } } else { Color.surface } }
                    .aspectRatio(1, contentMode: .fit)
                    .clipShape(.rect(cornerRadius: 22))
                    .accessibilityLabel("Kamera")
                WindowMessage(pairing.problem?.title ?? "Scanne den Code", pairing.problem?.text ?? "Dafür auf dem anderen Gerät „Zu zweit“ öffnen, „Jeder am eigenen Gerät“ wählen und auf „Einladen“ tippen.")
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .task {
            // Ohne passende Kamera, etwa im Simulator, hilft auch die Erlaubnis nicht.
            guard DataScannerViewController.isSupported else { return isAllowed = false }
            isAllowed = await AVCaptureDevice.requestAccess(for: .video)
        }
        .sensoryFeedback(.warning, trigger: pairing.problem) { _, new in new != nil }
        .onChange(of: pairing.problem) { _, new in if let new { AccessibilityNotification.Announcement(new.title).post() } }
    }
}

/// Meldet jeden QR-Code, den die Kamera sieht.
private struct CameraView: UIViewControllerRepresentable {
    var onCode: (URL) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onCode) }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])], isGuidanceEnabled: false, isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        Log.attempt("Kamera starten") { try scanner.startScanning() }
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {}

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) { scanner.stopScanning() }

    @MainActor final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        private let onCode: (URL) -> Void
        init(_ onCode: @escaping (URL) -> Void) { self.onCode = onCode }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            for case .barcode(let code) in addedItems {
                if let url = code.payloadStringValue.flatMap({ URL(string: $0) }) { onCode(url) }
            }
        }
    }
}

// MARK: - Während der Partie

/// Vorschläge des Gegners und deine eigenen, online wie an zwei iPhones.
struct RemoteOffers: View {
    let remote: any RemotePlay
    var name: String

    var body: some View {
        if let offer = remote.offer {
            RemoteQuestion(text: "\(offer.text(from: name)).") {
                Button("Annehmen") { remote.answer(true) }
                Button("Ablehnen", role: .destructive) { remote.answer(false) }
            }
        }
        if let asked = remote.asked { RemoteNote(text: asked.confirmation) }
    }
}

extension View {
    /// Für den Bereich um `RemoteOffers`, denn er steht auch da, solange niemand etwas vorschlägt.
    func announcesOffers(of remote: any RemotePlay, from name: String) -> some View {
        animation(.page, value: remote.offer)
            .sensoryFeedback(.impact(weight: .light), trigger: remote.offer) { _, new in new != nil }
            .onChange(of: remote.offer) { _, offer in
                if let offer { AccessibilityNotification.Announcement(offer.text(from: name)).post() }
            }
    }
}

struct RemoteNote: View {
    var text: String

    var body: some View {
        Text(text).foregroundStyle(Color.inkMuted).fixedSize(horizontal: false, vertical: true).transition(.rearranged)
    }
}

struct RemoteQuestion<Buttons: View>: View {
    var text: String
    var note: String?
    @ViewBuilder var buttons: Buttons

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text).font(.body.weight(.medium)).fixedSize(horizontal: false, vertical: true)
            if let note { Text(note).font(.subheadline).foregroundStyle(Color.inkMuted).fixedSize(horizontal: false, vertical: true) }
            // Auch ohne Knöpfe nähme sich ihre Reihe sonst einen Abstand.
            if Buttons.self != EmptyView.self { AnswerButtons { buttons } }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .panel()
        // Der letzte Zug macht ihr Platz oder kommt danach an ihre Stelle.
        .transition(.rearranged)
    }
}

extension ConnectedLabel {
    init(_ contact: NearbyPlay.Contact) {
        self.init(contact.title, strength: contact == .good ? .full : contact == .weak ? .half : .none)
    }
}

extension ContactNote.Offer {
    /// Wie bei „Zu zweit“ vor der Partie. Hier sitzt schon jeder an seinem Gerät, deshalb „Zusammen“.
    var title: String { self == .together ? "Zusammen an diesem Gerät" : "Jeder am eigenen Gerät" }
    var symbol: String { self == .together ? "iphone.and.arrow.forward.inward" : "iphone.and.arrow.forward.outward" }
}

extension RemoteQuestion<EmptyView> {
    init(text: String, note: String) { self.init(text: text, note: note) {} }
}

/// Unter dem Brett, wo sonst der Coach spricht. Ohne Verbindung geht die Partie weiter, sobald beide wieder da sind.
struct NearbyPanel: View {
    let session: GameSession
    let nearby: NearbyPlay
    var name: String

    /// Ob hier etwas steht.
    static func hasNews(of nearby: NearbyPlay, in session: GameSession) -> Bool {
        nearby.shownProblem != nil || nearby.contactNote != nil || nearby.isConnected && (nearby.offer != nil || nearby.asked != nil) || helpNote(for: nearby, in: session) != nil
    }

    /// Wer Hilfe hat, steht bis zum ersten eigenen Zug da.
    static func helpNote(for nearby: NearbyPlay, in session: GameSession) -> String? {
        guard nearby.place == .apart, nearby.isConnected, nearby.offer == nil, nearby.asked == nil, session.talk == nil, !session.isEnded,
              !session.game.moves.contains(where: { $0.side == session.playerSide }) else { return nil }
        return nearby.nearbyGame.help.note(partner: nearby.partnerName, limit: nearby.invitation.helpLimit)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let problem = nearby.shownProblem {
                RemoteNote(text: "\(problem.title). \(problem.text)")
                if problem == .notAllowed { SettingsButton() }
            } else {
                if let note = nearby.contactNote { contact(note) }
                if nearby.isConnected { RemoteOffers(remote: nearby, name: name) }
                if let note = Self.helpNote(for: nearby, in: session) { RemoteNote(text: note) }
            }
        }
        .animation(.page, value: nearby.contactNote)
        .announcesOffers(of: nearby, from: name)
        .onChange(of: nearby.contactNote?.title) { _, title in
            if let title { AccessibilityNotification.Announcement(title).post() }
        }
    }

    @ViewBuilder private func contact(_ note: ContactNote) -> some View {
        // Ohne Rückfrage: Beide Wege führen jederzeit zurück.
        switch note.offer {
        case .together: RemoteQuestion(text: note.title, note: note.detail) { Button(ContactNote.Offer.together.title) { session.playHere() } }
        case .apart: RemoteQuestion(text: note.title, note: note.detail) { Button(ContactNote.Offer.apart.title) { session.playApart() } }
        case nil: RemoteQuestion(text: note.title, note: note.detail)
        }
    }
}
