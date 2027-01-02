import ChessDomain

public enum ChessnutCodecError: Error, Equatable, Sendable {
    case packetTooShort(Int)
    case unknownPieceCode(UInt8)
}

/// Dieselben Dienste und Stellungspakete, aber eigene Befehle für LEDs und Akku.
public enum ChessnutProfile: Sendable {
    /// Go, Air, Air+ und Pro
    case classic
    case move

    public init(name: String) { self = BoardModel(name: name) == .move ? .move : .classic }

    public var batteryCommand: [UInt8] {
        switch self {
        case .classic: [0x29, 0x01, 0x00]
        case .move: [0x41, 0x01, 0x0C]
        }
    }

    public func ledCommand(_ pattern: LEDPattern) -> [UInt8] {
        switch self {
        case .classic: ChessnutCodec.ledCommand(pattern)
        case .move: ChessnutCodec.colorCommand(pattern)
        }
    }

    public func parseBattery(_ packet: [UInt8]) -> (percent: Int, isCharging: Bool)? {
        switch self {
        case .classic: ChessnutCodec.parseBattery(packet)
        case .move: packet.count >= 5 && packet.starts(with: [0x41, 0x03, 0x0C]) ? (min(Int(packet[4]), 100), packet[3] == 1) : nil
        }
    }

    /// Nach dem Verbinden. Beim Move steht über einen Partiespeicher nichts in der Dokumentation.
    public var openingCommands: [[UInt8]] {
        switch self {
        case .classic: [ChessnutCodec.realtimeCommand, batteryCommand, ChessnutCodec.storedGamesCommand]
        case .move: [ChessnutCodec.realtimeCommand, batteryCommand]
        }
    }
}

/// Pakete der Chessnut-Bretter. Was nur für manche gilt, sortiert `ChessnutProfile`.
public enum ChessnutCodec {
    public static let namePrefix = "Chessnut"

    public static let fenServiceUUID = "1b7e8261-2877-41c3-b46e-cf057c562023"
    public static let fenNotifyUUID = "1b7e8262-2877-41c3-b46e-cf057c562023"
    public static let operationServiceUUID = "1b7e8271-2877-41c3-b46e-cf057c562023"
    public static let operationWriteUUID = "1b7e8272-2877-41c3-b46e-cf057c562023"
    public static let operationNotifyUUID = "1b7e8273-2877-41c3-b46e-cf057c562023"

    /// Hier kommen die gespeicherten Partien an.
    public static let fileServiceUUID = "1b7e8281-2877-41c3-b46e-cf057c562023"
    public static let fileNotifyUUID = "1b7e8283-2877-41c3-b46e-cf057c562023"

    public static let realtimeCommand: [UInt8] = [0x21, 0x01, 0x00]
    /// Im Speichermodus meldet das Brett keine Stellungen. Nur dort nimmt es das Löschen an.
    public static let storageCommand: [UInt8] = [0x21, 0x01, 0x01]
    public static let storedGamesCommand: [UInt8] = [0x31, 0x01, 0x00]
    public static let prepareReadingCommand: [UInt8] = [0x33, 0x01, 0x00]
    public static let readGameCommand: [UInt8] = [0x34, 0x01, 0x01]
    public static let deleteGameCommand: [UInt8] = [0x39, 0x01, 0x00]

    private static let pieceByCode: [Piece?] = [nil] + "qkbpnRPrBNQK".map { Piece(fenCharacter: $0) }

    /// Byte und Nibble eines Felds. Die Protokollspalte 0 ist die h-Linie, die Reihe 0 die achte.
    private static func position(of square: Square) -> (byte: Int, shift: Int) {
        let column = 7 - square.file
        let index = (7 - square.rank) * 8 + column
        return (index / 2 + 2, column % 2 == 0 ? 0 : 4)
    }

    public static func decodePlacement(_ packet: [UInt8]) throws -> Placement {
        guard packet.count >= 34 else { throw ChessnutCodecError.packetTooShort(packet.count) }
        var placement = Placement.empty
        for square in Square.allCases {
            let (byte, shift) = position(of: square)
            let code = (packet[byte] >> shift) & 0x0F
            guard Int(code) < pieceByCode.count else { throw ChessnutCodecError.unknownPieceCode(code) }
            placement[square] = pieceByCode[Int(code)]
        }
        return placement
    }

    /// Ein vollständiges Stellungspaket, wie es das Brett sendet (Zeitstempel null).
    public static func encodePlacement(_ placement: Placement) -> [UInt8] {
        var packet: [UInt8] = [0x01, 0x24] + Array(repeating: 0, count: 36)
        for (square, piece) in placement.pieces {
            let (byte, shift) = position(of: square)
            packet[byte] |= UInt8(pieceByCode.firstIndex(of: piece) ?? 0) << shift
        }
        return packet
    }

    static func ledCommand(_ pattern: LEDPattern) -> [UInt8] {
        var rows = [UInt8](repeating: 0, count: 8)
        for square in pattern.squares { rows[7 - square.rank] |= 0x80 >> square.file }
        return [0x0A, 0x08] + rows
    }

    /// Das Move hat farbige LEDs, je Feld ein Nibble an derselben Stelle wie in der Stellung: 1 rot, 2 grün, 3 blau.
    static func colorCommand(_ pattern: LEDPattern) -> [UInt8] {
        var packet: [UInt8] = [0x43, 0x20] + Array(repeating: 0, count: 32)
        for square in pattern.squares {
            let (byte, shift) = position(of: square)
            packet[byte] |= 2 << shift
        }
        return packet
    }

    /// Aus dem EasyLinkSDK des Herstellers. Einen Befehl für die LED-Helligkeit gibt es dort nicht.
    public static func toneCommand(_ tone: BoardTone) -> [UInt8] {
        [0x0B, 0x04, UInt8(tone.hertz >> 8), UInt8(tone.hertz & 0xFF), UInt8(tone.milliseconds >> 8), UInt8(tone.milliseconds & 0xFF)]
    }

    public static func parseStoredGames(_ packet: [UInt8]) -> Int? {
        guard packet.count >= 3, packet[0] == 0x32 else { return nil }
        return Int(packet[2])
    }

    public static func opensFile(_ packet: [UInt8]) -> Bool { packet.starts(with: [0x37, 0x01, 0xBE]) }
    public static func closesFile(_ packet: [UInt8]) -> Bool { packet.starts(with: [0x37, 0x01, 0xED]) }

    /// Angekündigte Zahl der Stellungen. Manche Firmware schickt sie vor der Datei, in Byte zu je 38 pro Stellung.
    static func parseFileSize(_ packet: [UInt8]) -> Int? {
        guard packet.count >= 4, packet[0] == 0x36 else { return nil }
        let bytes = Int(packet[2]) | Int(packet[3]) << 8
        return bytes > 0 && bytes % 38 == 0 ? bytes / 38 : nil
    }

    /// In der Datei darf der Kopf der Stellungspakete fehlen.
    static func decodeStoredPlacement(_ packet: [UInt8]) throws -> Placement {
        try decodePlacement(Array(repeating: 0, count: max(0, 34 - max(packet.count, 32))) + packet)
    }

    static func parseBattery(_ packet: [UInt8]) -> (percent: Int, isCharging: Bool)? {
        guard packet.count >= 3, packet[0] == 0x2A, packet[1] == 0x02 else { return nil }
        return (min(Int(packet[2] & 0x7F), 100), packet[2] & 0x80 != 0)
    }
}
