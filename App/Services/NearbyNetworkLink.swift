import dnssd
import Foundation
import Network
import PlaySession

/// Verbindung zum zweiten iPhone über das lokale WLAN oder direkt von Gerät zu Gerät, ohne Server und ohne Internet.
///
/// Verschlüsselt wird mit dem Schlüssel aus dem QR-Code. Wer ihn nicht kennt, kommt nicht über den Aufbau der Verbindung hinaus.
/// Dafür braucht es `NWConnection`: Die neueren Typen des Network-Frameworks kennen keine vereinbarten Schlüssel.
@MainActor
final class NearbyNetworkLink: NearbyLink {
    var onEvent: ((NearbyLinkEvent) -> Void)?

    /// Steht auch in `NSBonjourServices`, sonst verweigert iOS die Suche.
    private static let serviceType = "_chessnutgame._tcp"
    private static let retryDelay = Duration.seconds(1)
    /// So lange hat ein Versuch Zeit. Ohne gemeinsames WLAN müssen sich die iPhones erst direkt verbinden, das dauert.
    private static let patience = Duration.seconds(10)
    /// Mehr hat keine Nachricht. Schützt davor, dass eine fehlerhafte Gegenstelle den Speicher füllt.
    private static let longestMessage = 1 << 20

    private let invitation: NearbyInvitation
    private let isHost: Bool
    private var isOpen = false
    private var listener: NWListener?
    private var browser: NWBrowser?
    /// Das einladende iPhone, sobald es gefunden ist.
    private var host: NWEndpoint?
    /// Kennt die Netze, mit denen dieses iPhone verbunden ist. Der direkte Weg von Gerät zu Gerät zählt nicht dazu.
    private var networks: NWPathMonitor?
    private var avoidsNetworks = false
    /// Noch nicht aufgebaut. Beim einladenden iPhone kann das auch ein fremdes Gerät ohne Schlüssel sein.
    private var candidates: [NWConnection] = []
    private var connection: NWConnection?
    private var inbox = Data()
    private var retry: Task<Void, Never>?

    init(invitation: NearbyInvitation, isHost: Bool) {
        self.invitation = invitation
        self.isHost = isHost
    }

    func open() {
        guard !isOpen else { return }
        isOpen = true
        search()
    }

    func close() {
        isOpen = false
        stopSearching()
        guard let old = connection else { return }
        connection = nil
        // Erst wenn auch die letzte Nachricht draußen ist, etwa die Zusage zur Revanche.
        old.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in old.cancel() })
    }

    func send(_ message: Data) {
        guard let connection else { return }
        // JSON enthält nie einen echten Zeilenumbruch, deshalb trennt er die Nachrichten.
        connection.send(content: message + Data("\n".utf8), completion: .contentProcessed { [weak self] error in
            guard error != nil else { return }
            MainActor.assumeIsolated { self?.lose(connection) }
        })
    }

    // MARK: - Finden

    private func search() {
        guard isOpen, connection == nil else { return }
        stopSearching()
        if isHost { listen() } else { browse() }
    }

    /// Sobald die Verbindung steht, soll nichts mehr suchen: Das bremst laut Apple die Übertragung.
    private func stopSearching() {
        retry?.cancel()
        listener?.cancel()
        browser?.cancel()
        networks?.cancel()
        candidates.forEach { $0.cancel() }
        (listener, browser, networks, host, candidates) = (nil, nil, nil, nil, [])
        avoidsNetworks = false
    }

    private func searchAgain(after delay: Duration = retryDelay) { later(delay) { $0.search() } }

    private func later(_ delay: Duration, _ work: @escaping @MainActor (NearbyNetworkLink) -> Void) {
        retry?.cancel()
        retry = Task { [weak self] in
            try? await Task.sleep(for: delay)
            if !Task.isCancelled, let self { work(self) }
        }
    }

    private func listen() {
        guard let listener = Log.attempt("Auf das zweite iPhone warten", { try NWListener(using: parameters) }) else { return searchAgain() }
        self.listener = listener
        listener.service = NWListener.Service(name: invitation.serviceName, type: Self.serviceType)
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            MainActor.assumeIsolated {
                guard let self, let listener, self.listener === listener else { return }
                switch state {
                case .ready: self.retry?.cancel()
                case .waiting(let error): self.recover(from: error, after: Self.patience)
                case .failed(let error):
                    Log.failure("Auf das zweite iPhone warten", error)
                    self.recover(from: error)
                default: break
                }
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            MainActor.assumeIsolated { self?.begin(connection) }
        }
        listener.start(queue: .main)
    }

    private func browse() {
        let parameters = NWParameters()
        parameters.includePeerToPeer = true
        let browser = NWBrowser(for: .bonjour(type: Self.serviceType, domain: nil), using: parameters)
        self.browser = browser
        let networks = NWPathMonitor()
        self.networks = networks
        networks.start(queue: .main)
        browser.stateUpdateHandler = { [weak self, weak browser] state in
            MainActor.assumeIsolated {
                guard let self, let browser, self.browser === browser else { return }
                switch state {
                case .ready: if self.host == nil { self.retry?.cancel() }
                case .waiting(let error): self.recover(from: error, after: Self.patience)
                case .failed(let error):
                    Log.failure("Das zweite iPhone suchen", error)
                    self.recover(from: error)
                default: break
                }
            }
        }
        browser.browseResultsChangedHandler = { [weak self, weak browser] results, _ in
            MainActor.assumeIsolated {
                guard let self, let browser, self.browser === browser else { return }
                let wasKnown = self.host != nil
                self.host = results.map(\.endpoint).first { if case .service(self.invitation.serviceName, _, _, _) = $0 { true } else { false } }
                guard !wasKnown, self.host != nil, self.candidates.isEmpty else { return }
                self.avoidsNetworks = false
                self.connect()
            }
        }
        browser.start(queue: .main)
    }

    /// Öffentliche Netze, etwa im Zug, lassen ihre Geräte oft nicht zueinander, auch wenn sich diese sehen. Deshalb nimmt jeder zweite
    /// Versuch nur den direkten Weg. Gesucht wird dabei weiter: Von vorn begonnen dauert es am direkten Weg am längsten.
    private func connect() {
        candidates.forEach { $0.cancel() }
        candidates = []
        guard let host, connection == nil else { return }
        let parameters = parameters
        if avoidsNetworks, let networks { parameters.prohibitedInterfaces = networks.currentPath.availableInterfaces }
        avoidsNetworks.toggle()
        begin(NWConnection(to: host, using: parameters))
        later(Self.patience) { $0.connect() }
    }

    /// Beim Warten fehlt meist nur gerade ein Netz, und es geht von selbst weiter. Lehnt iOS den Zugriff ab, kann die Frage danach noch
    /// offen sein. Das merkt nur ein neuer Versuch.
    private func recover(from error: NWError, after delay: Duration = retryDelay) {
        guard case .dns(DNSServiceErrorType(kDNSServiceErr_PolicyDenied)) = error else { return searchAgain(after: delay) }
        onEvent?(.denied)
        searchAgain()
    }

    // MARK: - Verbindung

    private var parameters: NWParameters {
        let tls = NWProtocolTLS.Options(), security = tls.securityProtocolOptions
        let key = invitation.key.withUnsafeBytes { DispatchData(bytes: $0) }
        let identity = Data(invitation.serviceName.utf8).withUnsafeBytes { DispatchData(bytes: $0) }
        sec_protocol_options_add_pre_shared_key(security, key as __DispatchData, identity as __DispatchData)
        if let suite = tls_ciphersuite_t(rawValue: UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256)) { sec_protocol_options_append_tls_ciphersuite(security, suite) }
        // Mit TLS 1.3 gibt es bei Apple keine vereinbarten Schlüssel.
        sec_protocol_options_set_max_tls_protocol_version(security, .TLSv12)

        let tcp = NWProtocolTCP.Options()
        // Ein Zug ist winzig und soll sofort los.
        tcp.noDelay = true
        tcp.connectionTimeout = 8
        // Die Vorgaben sind fürs Internet gedacht. Im selben Raum ist nach dieser Zeit niemand mehr da.
        tcp.connectionDropTime = 10
        let parameters = NWParameters(tls: tls, tcp: tcp)
        parameters.includePeerToPeer = true
        return parameters
    }

    private func begin(_ new: NWConnection) {
        guard isOpen, connection == nil else { return new.cancel() }
        candidates.append(new)
        new.stateUpdateHandler = { [weak self, weak new] state in
            MainActor.assumeIsolated {
                guard let self, let new else { return }
                switch state {
                case .ready: self.adopt(new)
                case .failed: self.lose(new)
                case .waiting(let error):
                    // Oft ist nur der Weg noch nicht bereit, der direkte braucht einige Sekunden. Kommt dagegen eine Absage, lassen sich die
                    // Geräte zueinander, und das andere ist gleich wieder so weit.
                    guard error == .posix(.ECONNREFUSED) else { return }
                    self.avoidsNetworks = false
                    self.lose(new)
                default: break
                }
            }
        }
        new.start(queue: .main)
    }

    private func adopt(_ new: NWConnection) {
        guard isOpen, connection == nil, candidates.contains(where: { $0 === new }) else { return }
        candidates.removeAll { $0 === new }
        connection = new
        inbox = Data()
        stopSearching()
        onEvent?(.connected)
        receive(from: new)
    }

    private func lose(_ old: NWConnection) {
        old.cancel()
        if candidates.contains(where: { $0 === old }) {
            candidates.removeAll { $0 === old }
            // Das einladende iPhone wartet ohnehin weiter.
            if !isHost, isOpen { later(Self.retryDelay) { $0.connect() } }
        } else if connection === old {
            connection = nil
            onEvent?(.disconnected)
            search()
        }
    }

    private func receive(from connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            MainActor.assumeIsolated {
                guard let self, self.connection === connection else { return }
                if let data { self.sort(data, from: connection) }
                // Eine Nachricht kann die Verbindung beendet haben.
                guard self.connection === connection else { return }
                if isComplete || error != nil || self.inbox.count > Self.longestMessage { self.lose(connection) } else { self.receive(from: connection) }
            }
        }
    }

    /// Eine Lieferung kann mehrere Nachrichten oder nur ein Stück davon enthalten.
    private func sort(_ data: Data, from connection: NWConnection) {
        inbox += data
        while self.connection === connection, let end = inbox.firstIndex(of: UInt8(ascii: "\n")) {
            let message = Data(inbox[..<end])
            inbox = Data(inbox[inbox.index(after: end)...])
            onEvent?(.received(message))
        }
    }
}
