import ChessDomain
import Testing
@testable import BoardLink

@Suite struct BoardModelTests {
    @Test(arguments: [
        ("Chessnut Go", BoardModel.go), ("Chessnut GO", .go), ("Chessnut Air", .air), ("Chessnut Air\n", .air),
        ("Chessnut Air+", .airPlus), ("Chessnut Air Plus", .airPlus), ("Chessnut Pro", .pro), ("Chessnut Move", .move), ("chessnut move ", .move),
    ])
    func namesTheModel(name: String, model: BoardModel) {
        #expect(BoardModel(name: name) == model)
    }

    @Test(arguments: ["Chessnut", "Chessnut Evo", "Chessnut Simulator", "MILLENNIUM CHESS", "Go", "Air", ""])
    func unknownNamesStayUnknown(name: String) { #expect(BoardModel(name: name) == nil) }

    @Test func connectsOnlyToWhatItCanTalkTo() {
        #expect(BoardModel.supportedName(among: ["Chessnut Air\n", nil]) == "Chessnut Air")
        #expect(BoardModel.supportedName(among: [nil, "Chessnut Move"]) == "Chessnut Move")
        #expect(BoardModel.supportedName(among: ["Chessnut", "Chessnut Move"]) == "Chessnut Move", "Der genauere Name entscheidet über die Befehle")
        #expect(BoardModel.supportedName(among: ["Chessnut"]) == "Chessnut")
        #expect(BoardModel.supportedName(among: ["Chessnut", "Chessnut Evo"]) == nil)
        #expect(BoardModel.supportedName(among: ["Kopfhörer", nil]) == nil)
        #expect(BoardModel.supportedName(among: [nil, nil]) == nil)
    }

    @Test func titlesAreNames() {
        for model in BoardModel.allCases { #expect(BoardModel(name: model.title) == model) }
        #expect(BoardModel.supportedName(among: ["Chessnut GO"]) == "Chessnut Go")
    }

    @Test func onlyTheGoIsProven() {
        #expect(BoardModel.allCases.filter { !$0.isBeta } == [.go])
        #expect(BoardModel.allCases.filter { !$0.hasTones || !$0.recordsGames } == [.move])
    }

    // Go, Air, Air+ und Pro bekommen genau dieselben Befehle.
    @Test(arguments: ["Chessnut", "Chessnut Go", "Chessnut Air\n", "Chessnut Air+", "Chessnut Pro"])
    func classicProfile(name: String) {
        let profile = ChessnutProfile(name: name)
        #expect(profile.openingCommands == [[0x21, 0x01, 0x00], [0x29, 0x01, 0x00], [0x31, 0x01, 0x00]])
        #expect(profile.ledCommand(LEDPattern([Square("h8")!])) == [0x0A, 0x08, 0x01, 0, 0, 0, 0, 0, 0, 0])
        #expect(profile.parseBattery([0x2A, 0x02, 0x64, 0x00])?.percent == 100)
        #expect(profile.parseBattery([0x41, 0x03, 0x0C, 0x01, 0x5B]) == nil)
    }

    // Am echten Air mitgeschnitten (MoveAPiece, CHESSNUT_PROTOCOL.md), Grundstellung mit Zeitstempel.
    @Test func readsTheStartPositionOfARealAir() throws {
        let packet: [UInt8] = [0x01, 0x24, 0x58, 0x23, 0x31, 0x85, 0x44, 0x44, 0x44, 0x44, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
                               0x77, 0x77, 0x77, 0x77, 0xA6, 0xC9, 0x9B, 0x6A, 0xCB, 0x01, 0x00, 0x00]
        #expect(try ChessnutCodec.decodePlacement(packet) == .start)
    }

    // Bytes wie in den Tests von BoardKit, dazu die vier Ecken von Hand nach chess_move_api: h8 zuerst, unteres Nibble zuerst.
    @Test func moveLightsInGreen() {
        let profile = ChessnutProfile(name: "Chessnut Move")
        var opening = [UInt8](repeating: 0, count: 34)
        (opening[0], opening[1], opening[19], opening[27]) = (0x43, 0x20, 0x20, 0x20)
        #expect(profile.ledCommand(LEDPattern([Square("e2")!, Square("e4")!])) == opening)
        var corners = [UInt8](repeating: 0, count: 34)
        (corners[0], corners[1], corners[2], corners[5], corners[30], corners[33]) = (0x43, 0x20, 0x02, 0x20, 0x02, 0x20)
        #expect(profile.ledCommand(LEDPattern([Square("h8")!, Square("a8")!, Square("h1")!, Square("a1")!])) == corners)
        #expect(profile.ledCommand(.off) == [0x43, 0x20] + Array(repeating: 0, count: 32))
    }

    @Test func moveBattery() {
        let profile = ChessnutProfile(name: "Chessnut Move")
        #expect(profile.openingCommands == [[0x21, 0x01, 0x00], [0x41, 0x01, 0x0C]], "Ton und Speicher kennt das Move laut Hersteller nicht")
        let charging = profile.parseBattery([0x41, 0x03, 0x0C, 0x01, 0x5B]), idle = profile.parseBattery([0x41, 0x03, 0x0C, 0x00, 0x5B])
        #expect(charging?.percent == 91 && charging?.isCharging == true)
        #expect(idle?.percent == 91 && idle?.isCharging == false)
        #expect(profile.parseBattery([0x41, 0x03, 0x0C, 0x01]) == nil)
        #expect(profile.parseBattery([0x41, 0x89, 0x0B, 0x01, 0x5B]) == nil, "Der Figurenstatus ist keine Akkumeldung")
        #expect(profile.parseBattery([0x2A, 0x02, 0x64, 0x00]) == nil)
    }
}
