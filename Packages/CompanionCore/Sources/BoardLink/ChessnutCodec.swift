import ChessDomain

public enum ChessnutCodecError: Error, Equatable, Sendable {
    case packetTooShort(Int)
    case unknownPieceCode(UInt8)
}

/// Pakete des Classic-Profils (Chessnut Go).
public enum ChessnutCodec {
    public static let namePrefix = "Chessnut"

    public static let fenServiceUUID = "1b7e8261-2877-41c3-b46e-cf057c562023"
    public static let fenNotifyUUID = "1b7e8262-2877-41c3-b46e-cf057c562023"
    public static let operationServiceUUID = "1b7e8271-2877-41c3-b46e-cf057c562023"
    public static let operationWriteUUID = "1b7e8272-2877-41c3-b46e-cf057c562023"
    public static let operationNotifyUUID = "1b7e8273-2877-41c3-b46e-cf057c562023"

    public static let realtimeCommand: [UInt8] = [0x21, 0x01, 0x00]
    public static let batteryCommand: [UInt8] = [0x29, 0x01, 0x00]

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

    public static func ledCommand(_ pattern: LEDPattern) -> [UInt8] {
        var rows = [UInt8](repeating: 0, count: 8)
        for square in pattern.squares { rows[7 - square.rank] |= 0x80 >> square.file }
        return [0x0A, 0x08] + rows
    }

    /// Aus dem EasyLinkSDK des Herstellers. Einen Befehl für die LED-Helligkeit gibt es dort nicht.
    public static func toneCommand(_ tone: BoardTone) -> [UInt8] {
        [0x0B, 0x04, UInt8(tone.hertz >> 8), UInt8(tone.hertz & 0xFF), UInt8(tone.milliseconds >> 8), UInt8(tone.milliseconds & 0xFF)]
    }

    public static func parseBattery(_ packet: [UInt8]) -> (percent: Int, isCharging: Bool)? {
        guard packet.count >= 3, packet[0] == 0x2A, packet[1] == 0x02 else { return nil }
        return (min(Int(packet[2] & 0x7F), 100), packet[2] & 0x80 != 0)
    }
}
