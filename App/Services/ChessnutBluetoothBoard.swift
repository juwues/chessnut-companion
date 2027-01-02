import BoardLink
import ChessDomain
@preconcurrency import CoreBluetooth
import Foundation

/// Chessnut-Brett über Bluetooth LE.
///
/// `@unchecked Sendable`: Sämtlicher veränderlicher Zustand wird ausschließlich auf `queue`
/// gelesen und geschrieben. Die öffentlichen Methoden springen dorthin, und CoreBluetooth
/// ruft alle Delegate-Methoden auf derselben Queue auf.
final class ChessnutBluetoothBoard: NSObject, BoardConnection, @unchecked Sendable {
    let events: AsyncStream<BoardEvent>

    /// Fragt nicht nach der Erlaubnis, anders als das Anlegen von `CBCentralManager`.
    static var isAllowed: Bool { CBCentralManager.authorization == .allowedAlways }

    private static let lastPeripheralKey = "board.lastPeripheral"
    private static let lastNameKey = "board.lastName"
    private static let writeSpacing: TimeInterval = 0.2
    private static let batteryInterval: TimeInterval = 60
    private static let fallbackScanDelay: TimeInterval = 8

    private let continuation: AsyncStream<BoardEvent>.Continuation
    private let queue = DispatchQueue(label: "chessnut.bluetooth")

    private var central: CBCentralManager?
    private var wantsConnection = false
    private var peripheral: CBPeripheral?
    /// Entscheidet, welche Befehle das Brett versteht.
    private var name = ChessnutCodec.namePrefix { didSet { profile = ChessnutProfile(name: name) } }
    private var profile = ChessnutProfile.classic
    private var writeCharacteristic: CBCharacteristic?
    private var notifying: Set<CBUUID> = []
    private var isReady = false
    private var state = BoardConnectionState.disconnected

    private var commands: [[UInt8]] = []
    private var pendingLEDs: [UInt8]?
    /// Zuletzt gewünschtes Muster; wird nach jedem Verbinden erneut gesendet.
    private var desiredLEDs = LEDPattern.off
    private var lastWrite = Date.distantPast
    private var isFlushScheduled = false
    private var batteryTimer: (any DispatchSourceTimer)?
    private var fallbackScan: DispatchWorkItem?

    private let storage: ChessnutStorage
    /// Zwischen Anfang und Ende einer Datei gehören auch Stellungen auf dem Echtzeit-Kanal zu ihr.
    private var isFileOpen = false

    private let fileService = CBUUID(string: ChessnutCodec.fileServiceUUID)
    private let fileNotify = CBUUID(string: ChessnutCodec.fileNotifyUUID)
    private let fenService = CBUUID(string: ChessnutCodec.fenServiceUUID)
    private let fenNotify = CBUUID(string: ChessnutCodec.fenNotifyUUID)
    private let operationService = CBUUID(string: ChessnutCodec.operationServiceUUID)
    private let operationWrite = CBUUID(string: ChessnutCodec.operationWriteUUID)
    private let operationNotify = CBUUID(string: ChessnutCodec.operationNotifyUUID)

    override init() {
        (events, continuation) = AsyncStream.makeStream(of: BoardEvent.self)
        let (storageCommands, outbox) = AsyncStream.makeStream(of: [UInt8].self)
        storage = ChessnutStorage { outbox.yield($0) }
        super.init()
        Task { [weak self] in
            for await command in storageCommands { self?.sendForStorage(command) }
        }
    }

    func connect() async {
        queue.async {
            self.wantsConnection = true
            if let central = self.central {
                if central.state == .poweredOn, self.peripheral == nil { self.start() }
                if central.state == .poweredOff { self.publish(.bluetoothOff) }
                if central.state == .unauthorized { self.publish(.unauthorized) }
            } else {
                // Erst hier anlegen, damit die Berechtigungsabfrage nicht beim App-Start erscheint.
                self.central = CBCentralManager(delegate: self, queue: self.queue)
            }
        }
    }

    func disconnect() async {
        queue.async {
            self.wantsConnection = false
            guard self.isReady, self.desiredLEDs != .off else { return self.finishDisconnecting() }
            // Mitten in der Partie leuchten oft noch Felder. Ohne diesen Befehl bliebe das Brett womöglich so stehen.
            self.commands = []
            self.pendingLEDs = self.profile.ledCommand(.off)
            self.flush()
            // Reicht für den Mindestabstand davor und das Senden selbst.
            self.queue.asyncAfter(deadline: .now() + 2 * Self.writeSpacing) {
                // Inzwischen soll es doch verbunden bleiben.
                guard !self.wantsConnection else {
                    self.pendingLEDs = self.profile.ledCommand(self.desiredLEDs)
                    return self.flush()
                }
                self.finishDisconnecting()
            }
        }
    }

    private func finishDisconnecting() {
        teardown(cancel: true)
        publish(.disconnected)
    }

    func setLEDs(_ pattern: LEDPattern) async {
        queue.async {
            self.desiredLEDs = pattern
            // Beim Trennen bleibt das Brett dunkel, auch wenn der Gegnerzug gerade blinkt.
            guard self.isReady, self.wantsConnection else { return }
            self.pendingLEDs = self.profile.ledCommand(pattern)
            self.flush()
        }
    }

    func play(_ tone: BoardTone) async {
        queue.async {
            guard self.isReady, BoardModel(name: self.name)?.hasTones != false else { return }
            self.commands.append(ChessnutCodec.toneCommand(tone))
            self.flush()
        }
    }

    // MARK: - Partiespeicher

    func readNewestGame() async throws(BoardStorageError) -> BoardRecording? {
        defer { queue.async { self.isFileOpen = false } }
        return try await storage.readNewestGame()
    }

    func deleteNewestGame() async throws(BoardStorageError) { try await storage.deleteNewestGame() }

    private func sendForStorage(_ command: [UInt8]) {
        queue.async {
            guard self.isReady else { return self.storage.interrupt() }
            self.commands.append(command)
            self.flush()
        }
    }

    // MARK: - Verbindungsaufbau

    private func start() {
        guard let central, wantsConnection, central.state == .poweredOn else { return }
        if let text = UserDefaults.standard.string(forKey: Self.lastPeripheralKey), let id = UUID(uuidString: text),
           let known = central.retrievePeripherals(withIdentifiers: [id]).first {
            connect(known, name: BoardModel.supportedName(among: [known.name, UserDefaults.standard.string(forKey: Self.lastNameKey)]) ?? ChessnutCodec.namePrefix)
            // Ist das gemerkte Brett nicht da, zusätzlich nach einem anderen suchen.
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.wantsConnection, self.peripheral?.state != .connected else { return }
                self.central?.scanForPeripherals(withServices: nil)
            }
            fallbackScan = work
            queue.asyncAfter(deadline: .now() + Self.fallbackScanDelay, execute: work)
        } else {
            publish(.scanning)
            central.scanForPeripherals(withServices: nil)
        }
    }

    private func connect(_ target: CBPeripheral, name: String) {
        peripheral = target
        self.name = name
        target.delegate = self
        publish(.connecting(name: name))
        // Läuft in CoreBluetooth ohne Zeitlimit, bis das Brett erreichbar ist.
        central?.connect(target)
    }

    private func resetLink() {
        isReady = false
        writeCharacteristic = nil
        notifying = []
        commands = []
        pendingLEDs = nil
        batteryTimer?.cancel()
        batteryTimer = nil
        isFileOpen = false
        storage.interrupt()
    }

    private func teardown(cancel: Bool) {
        fallbackScan?.cancel()
        fallbackScan = nil
        if central?.state == .poweredOn {
            central?.stopScan()
            if cancel, let peripheral { central?.cancelPeripheralConnection(peripheral) }
        }
        peripheral?.delegate = nil
        peripheral = nil
        resetLink()
    }

    private func becomeReady(_ target: CBPeripheral) {
        guard !isReady, writeCharacteristic != nil, notifying.isSuperset(of: [fenNotify, operationNotify]) else { return }
        isReady = true
        // Manchen Namen kennt iOS erst nach dem Verbinden genau.
        name = BoardModel.supportedName(among: [target.name, name]) ?? name
        UserDefaults.standard.set(target.identifier.uuidString, forKey: Self.lastPeripheralKey)
        UserDefaults.standard.set(name, forKey: Self.lastNameKey)
        publish(.connected(name: name))
        commands = profile.openingCommands
        pendingLEDs = profile.ledCommand(desiredLEDs)
        flush()

        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + Self.batteryInterval, repeating: Self.batteryInterval)
        timer.setEventHandler { [weak self] in
            guard let self, self.isReady, !self.isFileOpen else { return }
            self.commands.append(self.profile.batteryCommand)
            self.flush()
        }
        timer.resume()
        batteryTimer = timer
    }

    // MARK: - Schreiben

    /// Höchstens ein Schreibvorgang je 200 ms; von den LED-Mustern zählt nur das neueste.
    private func flush() {
        guard isReady, !isFlushScheduled, let peripheral, let characteristic = writeCharacteristic,
              !commands.isEmpty || pendingLEDs != nil else { return }
        let wait = Self.writeSpacing - Date().timeIntervalSince(lastWrite)
        if wait > 0 {
            isFlushScheduled = true
            queue.asyncAfter(deadline: .now() + min(wait, Self.writeSpacing)) { [weak self] in
                self?.isFlushScheduled = false
                self?.flush()
            }
            return
        }
        let bytes: [UInt8]
        if !commands.isEmpty {
            bytes = commands.removeFirst()
        } else if let leds = pendingLEDs {
            bytes = leds
            pendingLEDs = nil
        } else {
            return
        }
        let type: CBCharacteristicWriteType = characteristic.properties.contains(.write) ? .withResponse : .withoutResponse
        peripheral.writeValue(Data(bytes), for: characteristic, type: type)
        lastWrite = Date()
        flush()
    }

    private func publish(_ new: BoardConnectionState) {
        guard new != state else { return }
        state = new
        continuation.yield(.state(new))
    }

    private func connectionLost(_ target: CBPeripheral, delay: TimeInterval) {
        guard target === peripheral else { return }
        resetLink()
        guard wantsConnection, central?.state == .poweredOn else { return }
        publish(.reconnecting(name: name))
        queue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.wantsConnection, let current = self.peripheral, current.state == .disconnected else { return }
            self.central?.connect(current)
        }
    }
}

extension ChessnutBluetoothBoard: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            if wantsConnection, peripheral == nil { start() }
        case .poweredOff:
            teardown(cancel: false)
            publish(wantsConnection ? .bluetoothOff : .disconnected)
        case .unauthorized:
            teardown(cancel: false)
            publish(.unauthorized)
        case .resetting, .unsupported:
            teardown(cancel: false)
            publish(.disconnected)
        case .unknown:
            break
        @unknown default:
            break
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover found: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let advertised = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        guard wantsConnection, let name = BoardModel.supportedName(among: [found.name, advertised]) else { return }
        central.stopScan()
        fallbackScan?.cancel()
        if let peripheral, peripheral !== found { central.cancelPeripheralConnection(peripheral) }
        connect(found, name: name)
    }

    func centralManager(_ central: CBCentralManager, didConnect connected: CBPeripheral) {
        guard connected === peripheral, wantsConnection else {
            central.cancelPeripheralConnection(connected)
            return
        }
        fallbackScan?.cancel()
        central.stopScan()
        connected.discoverServices([fenService, operationService, fileService])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect failed: CBPeripheral, error: (any Error)?) {
        connectionLost(failed, delay: 2)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral lost: CBPeripheral, error: (any Error)?) {
        connectionLost(lost, delay: 0)
    }
}

extension ChessnutBluetoothBoard: CBPeripheralDelegate {
    func peripheral(_ target: CBPeripheral, didDiscoverServices error: (any Error)?) {
        guard error == nil, let services = target.services, services.count(where: { $0.uuid != fileService }) >= 2 else {
            central?.cancelPeripheralConnection(target)
            return
        }
        for service in services {
            target.discoverCharacteristics([fenNotify, operationWrite, operationNotify, fileNotify], for: service)
        }
    }

    func peripheral(_ target: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: (any Error)?) {
        guard error == nil else {
            // Spielen geht auch ohne den Partiespeicher.
            guard service.uuid != fileService else { return }
            central?.cancelPeripheralConnection(target)
            return
        }
        for characteristic in service.characteristics ?? [] {
            if characteristic.uuid == operationWrite { writeCharacteristic = characteristic }
            if [fenNotify, operationNotify, fileNotify].contains(characteristic.uuid) {
                target.setNotifyValue(true, for: characteristic)
            }
        }
        becomeReady(target)
    }

    func peripheral(_ target: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: (any Error)?) {
        guard error == nil else {
            guard characteristic.uuid != fileNotify else { return }
            central?.cancelPeripheralConnection(target)
            return
        }
        if characteristic.isNotifying { notifying.insert(characteristic.uuid) }
        becomeReady(target)
    }

    func peripheral(_ target: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        guard error == nil, target === peripheral, let data = characteristic.value else { return }
        let bytes = [UInt8](data)
        switch characteristic.uuid {
        case fileNotify: storage.receive(bytes, on: .file)
        case fenNotify where isFileOpen: storage.receive(bytes, on: .placement)
        case fenNotify:
            if let placement = try? ChessnutCodec.decodePlacement(bytes) { continuation.yield(.placement(placement)) }
        case operationNotify:
            if ChessnutCodec.opensFile(bytes) { isFileOpen = true }
            if ChessnutCodec.closesFile(bytes) { isFileOpen = false }
            storage.receive(bytes, on: .response)
            if let battery = profile.parseBattery(bytes) {
                continuation.yield(.battery(percent: battery.percent, isCharging: battery.isCharging))
            }
            if let count = ChessnutCodec.parseStoredGames(bytes) { continuation.yield(.storedGames(count)) }
        default: break
        }
    }
}
