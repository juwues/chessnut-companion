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
        CodeImage(text: play.invitation.url.absoluteString)
        if let problem = play.problem {
            NearbyProblem(problem: problem)
        } else {
            WindowMessage("Lass deinen Code scannen", "Dafür auf dem anderen Gerät „Zu zweit“ öffnen, „Jeder am eigenen Gerät“ wählen und auf „Code scannen“ tippen. Danach geht es sofort los.")
                .fixedSize(horizontal: false, vertical: true)
            Label {
                Text("Eure Geräte verbinden sich über WLAN. Schaltet es auf beiden ein, Internet braucht ihr nicht.")
                    .foregroundStyle(Color.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "wifi").fontWeight(.semibold).foregroundStyle(Color.connection)
            }
            .font(.footnote)
        }
    }
}

/// Auch im dunklen Erscheinungsbild schwarz auf weiß mit Rand, sonst erkennen ihn manche Kameras nicht.
private struct CodeImage: View {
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
    /// Meist dauert es eine Sekunde. Wer länger wartet, bekommt gesagt, woran es liegen kann.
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
                    ? "Das dauert länger als sonst. Zeigt das andere Gerät den Code noch, und ist WLAN auf beiden eingeschaltet?"
                    : "Sie verbinden sich über WLAN, ganz ohne Internet. Lasst die App auf beiden Geräten offen.")
                    .fixedSize(horizontal: false, vertical: true)
            }
            .task {
                try? await Task.sleep(for: .seconds(8))
                if !Task.isCancelled { isSlow = true }
            }
        }
    }
}

private struct NearbyProblem: View {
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
            AnswerButtons { buttons }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .panel()
        // Die Zugfolge macht ihr Platz oder kommt danach an ihre Stelle.
        .transition(.rearranged)
    }
}

/// Unter dem Brett, wo sonst der Coach spricht. Ohne Verbindung geht die Partie weiter, sobald beide wieder da sind.
struct NearbyPanel: View {
    let session: GameSession
    let nearby: NearbyPlay
    var name: String
    /// Kurze Aussetzer, etwa beim Blick auf eine Nachricht, sind keine Meldung wert.
    @Binding var isAway: Bool

    @Environment(AppModel.self) private var model
    @State private var isGoingOn = false

    /// Ob hier etwas steht.
    static func hasNews(of nearby: NearbyPlay, in session: GameSession, isAway: Bool) -> Bool {
        if nearby.problem != nil { return true }
        if nearby.isConnected { return nearby.offer != nil || nearby.asked != nil || helpNote(for: nearby, in: session) != nil }
        return isAway && (!session.isEnded || !nearby.isDelivered)
    }

    /// Wer Hilfe hat, steht bis zum ersten eigenen Zug da.
    static func helpNote(for nearby: NearbyPlay, in session: GameSession) -> String? {
        guard nearby.isConnected, nearby.offer == nil, nearby.asked == nil, session.talk == nil, !session.isEnded,
              !session.game.moves.contains(where: { $0.side == session.playerSide }) else { return nil }
        return nearby.nearbyGame.help.note(partner: nearby.partnerName, limit: nearby.invitation.helpLimit)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let problem = nearby.problem {
                RemoteNote(text: "\(problem.title). \(problem.text)")
                if problem == .notAllowed { SettingsButton() }
            } else if nearby.isConnected {
                RemoteOffers(remote: nearby, name: name)
                if let note = Self.helpNote(for: nearby, in: session) { RemoteNote(text: note) }
            } else if isAway, !session.isEnded {
                RemoteQuestion(text: "Nicht mit \(name) verbunden", note: "Es geht weiter, sobald ihr beide die App offen habt. Deinen nächsten Zug kannst du schon machen.") {
                    if !session.game.moves.isEmpty { Button("Hier zu zweit weiterspielen") { isGoingOn = true } }
                }
            } else if isAway, !nearby.isDelivered {
                RemoteNote(text: "\(name) hat das Ende noch nicht bekommen. Lass die Partie offen, bis ihr wieder verbunden seid.")
            }
        }
        .animation(.page, value: isAway)
        .announcesOffers(of: nearby, from: name)
        .task(id: nearby.isConnected) {
            guard !nearby.isConnected else { return isAway = false }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { isAway = true }
        }
        .alert("An diesem Gerät weiterspielen?", isPresented: $isGoingOn) {
            Button("Weiterspielen") { model.playOnOneDevice(session.record) }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Ihr spielt dann beide hier. Das andere Gerät kann nicht wieder einsteigen.")
        }
    }
}
