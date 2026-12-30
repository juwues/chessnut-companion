import Testing
import ChessDomain
@testable import BoardLink

private func sq(_ name: String) -> Square { Square(name)! }
private func squares(_ names: String...) -> Set<Square> { Set(names.map(sq)) }

private func packet(_ payload: [Int: UInt8]) -> [UInt8] {
    var bytes: [UInt8] = [0x01, 0x24] + Array(repeating: 0, count: 36)
    for (index, value) in payload { bytes[index] = value }
    return bytes
}

@Suite struct CodecTests {
    // Von Hand berechnet: Nutzdaten ab Byte 2, h8 = unteres Nibble von Byte 2, a1 = oberes Nibble von Byte 33.
    let startPayload: [UInt8] = [0x58, 0x23, 0x31, 0x85, 0x44, 0x44, 0x44, 0x44] + Array(repeating: 0, count: 16)
        + [0x77, 0x77, 0x77, 0x77, 0xA6, 0xC9, 0x9B, 0x6A]

    @Test func startPosition() throws {
        #expect(try ChessnutCodec.decodePlacement([0x01, 0x24] + startPayload) == .start)
        #expect(Array(ChessnutCodec.encodePlacement(.start)[2..<34]) == startPayload)
    }

    @Test func singleCorners() throws {
        var a1 = Placement.empty; a1[sq("a1")] = Piece(.white, .rook)
        var h8 = Placement.empty; h8[sq("h8")] = Piece(.black, .rook)
        var h1 = Placement.empty; h1[sq("h1")] = Piece(.white, .king)
        #expect(try ChessnutCodec.decodePlacement(packet([33: 0x60])) == a1)
        #expect(try ChessnutCodec.decodePlacement(packet([2: 0x08])) == h8)
        #expect(try ChessnutCodec.decodePlacement(packet([30: 0x0C])) == h1)
        #expect(Array(ChessnutCodec.encodePlacement(a1)[0..<34]) == Array(packet([33: 0x60])[0..<34]))
    }

    @Test func invalidPacketsThrow() {
        #expect(throws: ChessnutCodecError.self) { try ChessnutCodec.decodePlacement(Array(repeating: 0, count: 33)) }
        #expect(throws: ChessnutCodecError.self) { try ChessnutCodec.decodePlacement(packet([2: 0x0D])) }
        #expect(throws: ChessnutCodecError.self) { try ChessnutCodec.decodePlacement(packet([2: 0xF0])) }
    }

    @Test func toneCommands() {
        #expect(ChessnutCodec.toneCommand(BoardTone(hertz: 1000, milliseconds: 200)) == [0x0B, 0x04, 0x03, 0xE8, 0x00, 0xC8])
    }

    @Test func ledCommands() {
        #expect(ChessnutCodec.ledCommand(LEDPattern(squares("a1"))) == [0x0A, 0x08, 0, 0, 0, 0, 0, 0, 0, 0x80])
        #expect(ChessnutCodec.ledCommand(LEDPattern(squares("h8"))) == [0x0A, 0x08, 0x01, 0, 0, 0, 0, 0, 0, 0])
        #expect(ChessnutCodec.ledCommand(LEDPattern(squares("e4"))) == [0x0A, 0x08, 0, 0, 0, 0, 0x08, 0, 0, 0])
        #expect(ChessnutCodec.ledCommand(.off) == [0x0A, 0x08, 0, 0, 0, 0, 0, 0, 0, 0])
    }

    @Test func battery() {
        let charging = ChessnutCodec.parseBattery([0x2A, 0x02, 0xD5, 0x00])
        #expect(charging?.percent == 85 && charging?.isCharging == true)
        let idle = ChessnutCodec.parseBattery([0x2A, 0x02, 0x40, 0x00])
        #expect(idle?.percent == 64 && idle?.isCharging == false)
        #expect(ChessnutCodec.parseBattery([0x2A, 0x02]) == nil)
        #expect(ChessnutCodec.parseBattery([0x01, 0x24, 0x10]) == nil)
    }
}

/// Spielt Brettereignisse mit künstlicher Zeit ab.
private struct Rig {
    var sync: BoardSynchronizer
    var game: ChessGame
    var player: Side?
    var now = ContinuousClock.now
    var board: Placement
    var status: BoardSyncStatus = .inSync
    var leds: Set<Square> = []
    var moves: [String] = []
    var takeBacks = 0
    var statuses: [BoardSyncStatus] = []
    var flippedBoard = false

    init(fen: String = ChessGame.standardFEN, player: Side? = .white, targets: Bool = false, flipped: Bool = false, start: Bool = true) {
        sync = BoardSynchronizer(settings: .init(showLegalTargets: targets))
        game = ChessGame(fen: fen)!
        self.player = player
        board = game.placement
        flippedBoard = flipped
        apply(sync.update(game: game, playerSide: player, now: now))
        if start { send(); rest() }
    }

    mutating func apply(_ outputs: [BoardSyncOutput]) {
        for output in outputs {
            switch output {
            case .status(let value):
                #expect(value != status, "Status doppelt gemeldet")
                status = value
                statuses.append(value)
            case .leds(let value):
                #expect(value.squares != leds, "LEDs doppelt gemeldet")
                leds = value.squares
            case .playerMove(let move): moves.append(move.uci)
            case .takeBack: takeBacks += 1
            }
        }
    }

    mutating func send() {
        var raw = board
        if flippedBoard {
            for square in Square.allCases { raw[square] = board[Square(index: 63 - square.index)!] }
        }
        apply(sync.board(raw, now: now))
    }

    mutating func wait(_ duration: Duration) {
        let end = now + duration
        while let due = sync.nextDeadline, due <= end {
            now = max(now, due)
            apply(sync.tick(now: now))
        }
        now = end
    }

    mutating func rest() { wait(.seconds(3)) }

    mutating func lookBack(_ isOn: Bool) { apply(sync.lookBack(isOn, now: now)) }

    mutating func lift(_ name: String, settle: Bool = true) {
        board[sq(name)] = nil
        send()
        wait(settle ? .milliseconds(400) : .milliseconds(50))
    }

    mutating func place(_ piece: Character, _ name: String, settle: Bool = true) {
        board[sq(name)] = Piece(fenCharacter: piece)
        send()
        wait(settle ? .milliseconds(400) : .milliseconds(50))
    }

    mutating func move(_ from: String, _ to: String, settle: Bool = true) {
        let piece = board[sq(from)]!.fenCharacter
        lift(from, settle: false)
        place(piece, to, settle: settle)
    }

    mutating func update() { apply(sync.update(game: game, playerSide: player, now: now)) }

    mutating func play(_ uci: String) {
        try! game.play(ChessMove(uci: uci)!)
        update()
    }
}

private let castleFEN = "r3k2r/pppppppp/8/8/8/8/PPPPPPPP/R3K2R w KQkq - 0 1"

@Suite struct SynchronizerTests {
    /// Sonst gälte das Aufbauen als fertig, während die Hand noch über dem Brett ist, und die Uhr liefe schon.
    @Test func setupEndsOnlyWhenTheBoardRests() {
        var rig = Rig(start: false)
        rig.play("e2e4")
        rig.sync.beginSetup()
        rig.board = rig.game.placement
        rig.send()
        rig.wait(.milliseconds(50))
        rig.lift("g8")
        #expect(!rig.sync.hasMatched && rig.status == .mismatch([sq("g8")]))
        rig.place("n", "g8")
        #expect(rig.sync.hasMatched && rig.status == .inSync)
    }

    // MARK: - Figur in der Hand (B3)

    /// Es wird die Stellung nach `moves` aufgebaut, auf dem Brett steht `board`.
    private func settingUp(_ board: String, for moves: String = "", flipped: Bool = false) -> Rig {
        var rig = Rig(flipped: flipped, start: false)
        for move in moves.split(separator: " ") { rig.play(String(move)) }
        rig.sync.beginSetup()
        rig.board = Placement(fen: board)!
        rig.send()
        rig.wait(.milliseconds(400))
        return rig
    }

    private let whiteKnight = Piece(.white, .knight)

    @Test(arguments: [false, true])
    func liftedPieceSeesOnlyItsOwnSquare(flipped: Bool) {
        // Springer g1 steht auf g4, Läufer c8 auf c5.
        var rig = settingUp("rn1qkbnr/pppppppp/8/2b5/6N1/8/PPPPPPPP/RNBQKB1R", flipped: flipped)
        #expect(rig.status == .mismatch([sq("g1"), sq("g4"), sq("c5"), sq("c8")]))
        rig.lift("g4")
        #expect(rig.status == .placing(whiteKnight, from: sq("g4"), on: sq("g1")))
        #expect(rig.leds == (flipped ? squares("b8") : squares("g1")))
        rig.place("N", "g1")
        #expect(rig.status == .mismatch([sq("c5"), sq("c8")]))
        rig.lift("c5")
        rig.place("b", "c8")
        #expect(rig.sync.hasMatched && rig.status == .inSync && rig.leds.isEmpty)
    }

    /// Von acht Bauern passt jeder überall. Gezeigt wird das nächste freie Feld.
    @Test func equalPiecesGoToTheNearestFreeSquare() {
        var rig = settingUp("rnbqkbnr/pppppppp/8/8/1P5P/P7/2PPPPPN/RNBQKB1R")
        rig.lift("b4")
        #expect(rig.leds == squares("b2"))
        rig.place("P", "b2")
        // h2 ist besetzt, also geht a2 vor, obwohl es weiter weg ist.
        rig.lift("h4")
        #expect(rig.leds == squares("a2"))
        rig.place("P", "a2")
        rig.lift("a3")
        #expect(rig.leds == squares("h2"), "Besetzt, aber das einzige Feld")
        // Der Springer im Weg geht vor, danach ist wieder der Bauer dran.
        rig.lift("h2")
        #expect(rig.status == .placing(whiteKnight, from: sq("h2"), on: sq("g1")))
        rig.place("N", "g1")
        #expect(rig.status == .placing(Piece(.white, .pawn), from: sq("a3"), on: sq("h2")))
        rig.place("P", "h2")
        #expect(rig.sync.hasMatched)
    }

    @Test func pieceSetDownOnTheWrongSquareIsGuidedAgain() {
        var rig = settingUp("rnbqkbnr/pppppppp/8/8/3N4/8/PPPPPPPP/RNBQKB1R")
        rig.lift("d4")
        rig.place("N", "f3")
        #expect(rig.status == .mismatch([sq("g1"), sq("f3")]) && rig.moves.isEmpty)
        rig.lift("f3")
        #expect(rig.leds == squares("g1"))
        rig.place("N", "g1")
        rig.rest()
        #expect(rig.status == .inSync)
    }

    /// Auch wenn noch ein zweites Feld für sie frei ist.
    @Test func correctlyPlacedPieceGoesBackHome() {
        var rig = settingUp("rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/R1BQKB1R")
        rig.board[sq("b1")] = whiteKnight
        rig.send(); rig.wait(.milliseconds(400))
        rig.lift("b1")
        #expect(rig.leds == squares("b1"))
    }

    @Test func surplusPieceTurnsTheBoardDark() {
        // 1. e4 d5 2. exd5: Der schwarze Bauer steht noch auf d6, die Springer noch falsch.
        var rig = settingUp("rnbqkb1r/ppp1pppp/3p1n2/3P4/8/8/PPPP1PPP/RNBQKBNR", for: "e2e4 d7d5 e4d5")
        rig.lift("d6")
        #expect(rig.status == .placing(Piece(.black, .pawn), from: sq("d6"), on: nil) && rig.leds.isEmpty)
        rig.rest()
        #expect(rig.status == .mismatch([sq("f6"), sq("g8")]) && rig.leds == squares("f6", "g8"))
        rig.lift("f6")
        #expect(rig.leds == squares("g8"))
    }

    @Test func surplusPieceIsNamedEachTimeItIsLifted() {
        var rig = settingUp("rnbqkb1r/ppp1pppp/3p1n2/3P4/8/8/PPPP1PPP/RNBQKBNR", for: "e2e4 d7d5 e4d5")
        for _ in 0..<3 {
            rig.lift("d6")
            #expect(rig.status == .placing(Piece(.black, .pawn), from: sq("d6"), on: nil))
            rig.wait(.seconds(2))
            #expect(rig.status == .placing(Piece(.black, .pawn), from: sq("d6"), on: nil))
            rig.place("p", "d6")
        }
    }

    @Test func forgottenPieceBringsBackAllWrongSquares() {
        var rig = settingUp("rnbqkbnr/pppppppp/8/8/3N4/8/PPPPPPPP/RNBQKB1R")
        rig.lift("d4")
        rig.wait(.seconds(8))
        #expect(rig.status == .placing(whiteKnight, from: sq("d4"), on: sq("g1")))
        rig.wait(.seconds(3))
        #expect(rig.status == .mismatch([sq("g1")]))
        #expect(rig.sync.nextDeadline == nil)
        rig.place("N", "g1")
        #expect(rig.sync.hasMatched)
    }

    /// Mitten in der Partie: Der Springer steht auf einem Feld, auf das er nicht ziehen darf.
    @Test func illegalMoveIsGuidedBack() {
        var rig = Rig()
        rig.lift("g1")
        #expect(rig.status == .lifted(sq("g1"), targets: [sq("f3"), sq("h3")]), "Ein gewöhnlicher Zug braucht keine Hilfe")
        rig.place("N", "g4")
        rig.rest()
        #expect(rig.leds == squares("g1", "g4"))
        rig.lift("g4")
        #expect(rig.status == .placing(whiteKnight, from: sq("g4"), on: sq("g1")) && rig.leds == squares("g1"))
        // Stattdessen ein erlaubter Zug.
        rig.place("N", "f3")
        #expect(rig.moves == ["g1f3"] && rig.leds.isEmpty)
    }

    @Test func legalTargetsComeBeforeTheWayBack() {
        var rig = Rig(targets: true)
        rig.move("g1", "g4")
        rig.rest()
        rig.lift("g4")
        #expect(rig.leds == squares("f3", "h3"))
        rig.place("N", "g1")
        // Der Turm darf nirgendwohin.
        rig.move("h1", "h5")
        rig.rest()
        rig.lift("h5")
        #expect(rig.leds == squares("h1"))
    }

    /// Eine schon vor der Abweichung geschlagene Figur liegt neben dem Brett und lenkt nicht ab.
    @Test func earlierVictimIsNotInHand() {
        var rig = Rig()
        rig.lift("e7")
        rig.move("g1", "e7")
        rig.rest()
        #expect(rig.leds == squares("g1", "e7"))
        rig.lift("e7")
        #expect(rig.leds == squares("g1"))
    }

    @Test func standInPawnMayStandForTheQueen() {
        var rig = Rig(fen: "8/P6k/8/8/8/8/7K/8 w - - 0 1", start: false)
        rig.play("a7a8q")
        rig.play("h7g7")
        rig.sync = BoardSynchronizer()
        rig.sync.beginSetup()
        _ = rig.sync.update(game: rig.game, playerSide: .white, now: rig.now)
        rig.board = Placement(fen: "8/6k1/8/8/P7/8/7K/8")!
        rig.send(); rig.wait(.milliseconds(400))
        rig.lift("a4")
        #expect(rig.leds == squares("a8"))
        rig.place("P", "a8")
        #expect(rig.sync.hasMatched)
    }

    @Test func startsInSync() {
        let rig = Rig()
        #expect(rig.status == .inSync && rig.leds.isEmpty && rig.moves.isEmpty)
        #expect(rig.sync.nextDeadline == nil)
    }

    @Test func positionNeedsRest() {
        var rig = Rig()
        rig.move("e2", "e4", settle: false)
        rig.wait(.milliseconds(200))
        #expect(rig.moves.isEmpty)
        rig.wait(.milliseconds(100))
        #expect(rig.moves == ["e2e4"])
        rig.send(); rig.rest()
        #expect(rig.moves == ["e2e4"])
    }

    @Test func slidingPassesIntermediateSquares() {
        var rig = Rig()
        rig.move("e2", "e3", settle: false)
        rig.move("e3", "e4")
        #expect(rig.moves == ["e2e4"])
    }

    @Test func liftShowsTargetsOnlyWithSetting() {
        var rig = Rig(targets: true)
        rig.lift("e2")
        #expect(rig.status == .lifted(sq("e2"), targets: [sq("e3"), sq("e4")]))
        #expect(rig.leds == squares("e3", "e4"))
        rig.wait(.seconds(5))
        #expect(rig.leds == squares("e3", "e4"))
        rig.place("P", "e2")
        #expect(rig.status == .inSync && rig.leds.isEmpty)

        var quiet = Rig()
        quiet.lift("e2"); quiet.rest()
        #expect(quiet.leds.isEmpty && quiet.status == .lifted(sq("e2"), targets: [sq("e3"), sq("e4")]))
    }

    @Test func mismatchAfterRestLightsWrongSquares() {
        var rig = Rig()
        let forbidden = BoardSyncStatus.forbiddenMove(ChessMove(uci: "e2e5")!, squares: [sq("e2"), sq("e5")])
        rig.move("e2", "e5")
        #expect(rig.status != forbidden)
        rig.wait(.milliseconds(1200))
        #expect(rig.status == forbidden)
        #expect(rig.leds == squares("e2", "e5"))
        rig.move("e5", "e2")
        #expect(rig.status == .inSync && rig.leds.isEmpty)
    }

    @Test func opponentMoveIsGuided() {
        var rig = Rig(player: .black)
        rig.play("e2e4")
        #expect(rig.status == .executeOpponentMove(ChessMove(uci: "e2e4")!))
        #expect(rig.leds == squares("e2", "e4"))
        rig.lift("e2"); rig.rest()
        #expect(rig.leds == squares("e2", "e4"))
        rig.place("P", "e4")
        #expect(rig.status == .inSync && rig.leds.isEmpty && rig.moves.isEmpty)
    }

    @Test func screenMoveOfPlayerIsGuidedToo() {
        var rig = Rig(player: .white)
        rig.play("g1f3")
        #expect(rig.leds == squares("g1", "f3"))
        rig.move("g1", "f3")
        #expect(rig.status == .inSync && rig.leds.isEmpty)
    }

    @Test func wrongExecutionReportsMismatch() {
        var rig = Rig(player: .black)
        rig.play("e2e4")
        rig.move("d2", "d4"); rig.rest()
        #expect(rig.status == .mismatch([sq("d2"), sq("e2"), sq("d4"), sq("e4")]))
    }

    @Test func replyAfterObservedExecutionIsAccepted() {
        var rig = Rig(player: .black)
        rig.play("e2e4")
        rig.move("e2", "e4", settle: false)
        rig.move("e7", "e5")
        #expect(rig.moves == ["e7e5"])
        #expect(rig.leds.isEmpty)
    }

    @Test func skippedPlyIsNotAcceptedBlindly() {
        var rig = Rig(player: .black)
        rig.play("e2e4")
        rig.board[sq("e2")] = nil; rig.board[sq("e4")] = Piece(.white, .pawn)
        rig.board[sq("e7")] = nil; rig.board[sq("e5")] = Piece(.black, .pawn)
        rig.send(); rig.rest()
        #expect(rig.moves.isEmpty)
        #expect(rig.status == .mismatch([sq("e5"), sq("e7")]))
    }

    @Test func userCannotMoveForOpponent() {
        var rig = Rig(player: .black)
        rig.move("e2", "e4"); rig.rest()
        #expect(rig.moves.isEmpty)
        #expect(rig.status == .mismatch([sq("e2"), sq("e4")]))
    }

    @Test func bothSidesOnBoard() {
        var rig = Rig(player: nil)
        rig.move("e2", "e4")
        rig.play("e2e4")
        rig.move("e7", "e5")
        #expect(rig.moves == ["e2e4", "e7e5"])
    }

    /// Zu zweit greift der andere oft schon zur Figur, bevor das Brett zur Ruhe kommt.
    @Test func quickReplyWithThePieceStillInHand() {
        var rig = Rig(player: nil)
        rig.move("e2", "e4", settle: false)
        rig.lift("e7")
        #expect(rig.moves == ["e2e4"])
        rig.play("e2e4")
        #expect(rig.statuses.allSatisfy { if case .executeOpponentMove = $0 { false } else { true } })
        #expect(rig.leds.isEmpty)
        rig.place("p", "e5")
        #expect(rig.moves == ["e2e4", "e7e5"])
    }

    @Test func twoQuickPliesArriveOneAfterTheOther() {
        var rig = Rig(player: nil)
        rig.move("e2", "e4", settle: false)
        rig.move("e7", "e5")
        #expect(rig.moves == ["e2e4"])
        rig.play("e2e4")
        #expect(rig.moves == ["e2e4", "e7e5"])
        rig.play("e7e5")
        #expect(rig.status == .inSync && rig.leds.isEmpty)
    }

    @Test func quickRecapture() {
        var rig = Rig(fen: "4k3/8/2p5/3p4/4P3/8/8/4K3 w - - 0 1", player: nil)
        rig.lift("d5", settle: false)
        rig.move("e4", "d5", settle: false)
        rig.lift("d5", settle: false)
        rig.move("c6", "d5")
        #expect(rig.moves == ["e4d5"])
        rig.play("e4d5")
        #expect(rig.moves == ["e4d5", "c6d5"])
    }

    /// Schwarz könnte auf d2 schlagen. Das leere Feld b1 sieht deshalb so aus, als stünde der Springer schon dort und
    /// Schwarz nähme ihn gerade weg.
    @Test func liftedPieceIsNotTakenForAMoveAndItsCapture() {
        var rig = Rig(fen: "rnbqk2r/pppppp1p/5n1b/8/4P1p1/3P1N1P/PPP2PP1/RNBQKB1R w KQkq - 0 5", player: nil)
        rig.lift("b1")
        rig.rest()
        #expect(rig.moves.isEmpty)
        #expect(rig.status == .lifted(sq("b1"), targets: [sq("d2"), sq("a3"), sq("c3")]))
        rig.place("N", "c3")
        #expect(rig.moves == ["b1c3"])
    }

    /// Wer eine Figur nur in der Hand hält, hat noch nicht gezogen, egal wohin sie könnte und wer dort schlagen würde.
    @Test(arguments: [
        "rnbqk2r/pppppp1p/5n1b/8/4P1p1/3P1N1P/PPP2PP1/RNBQKB1R w KQkq - 0 5",
        "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1",
        "r2q1rk1/pP1p2pp/Q4n2/bbp1p3/Np6/1B3NBn/pPPP1PPP/R3K2R b KQ - 0 1",
        "8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1",
    ])
    func everyMoveCountsOnlyOnceThePieceStands(fen: String) throws {
        let game = try #require(ChessGame(fen: fen))
        for move in game.legalMoves {
            var after = game
            try after.play(move)
            var rig = Rig(fen: fen, player: nil)
            rig.lift(move.from.name)
            if game.placement[move.to] != nil { rig.lift(move.to.name) }
            #expect(rig.moves.isEmpty, "\(move.uci) schon beim Anheben gemeldet: \(rig.moves)")
            rig.board = after.placement
            rig.send()
            rig.rest()
            #expect(rig.moves == [move.uci])
        }
    }

    /// Solange nur Figuren fehlen, ist offen, wer sie in der Hand hat. Erst die schlagende Figur klärt es.
    @Test func recaptureWithAPauseAfterLiftingTheVictim() {
        var rig = Rig(fen: "4k3/8/2p5/3p4/4P3/8/8/4K3 w - - 0 1", player: nil)
        rig.lift("d5", settle: false)
        rig.move("e4", "d5", settle: false)
        rig.lift("d5")
        #expect(rig.moves.isEmpty)
        rig.move("c6", "d5")
        #expect(rig.moves == ["e4d5"])
        rig.play("e4d5")
        #expect(rig.moves == ["e4d5", "c6d5"])
    }

    @Test func threeQuickPliesAreNotGuessed() {
        var rig = Rig(player: nil)
        rig.move("e2", "e4", settle: false)
        rig.move("e7", "e5", settle: false)
        rig.move("g1", "f3")
        rig.rest()
        #expect(rig.moves.isEmpty)
        #expect(rig.leds.count == 6)
    }

    @Test func twoPliesAfterReconnectAreNotGuessed() {
        var rig = Rig(player: nil)
        rig.apply(rig.sync.reset())
        rig.move("e2", "e4", settle: false)
        rig.move("e7", "e5")
        rig.rest()
        #expect(rig.moves.isEmpty)
    }

    // MARK: Zurückstellen

    /// Der Zug steht auf dem Brett und in der Partie, danach steht das Brett wieder wie davor.
    @Test(arguments: [
        (ChessGame.standardFEN, "e2e4"),
        ("4k3/8/8/3p4/4P3/8/8/4K3 w - - 0 1", "e4d5"),
        (castleFEN, "e1g1"),
        ("4k3/8/8/3pP3/8/8/8/4K3 w - d6 0 1", "e5d6"),
        ("4k3/P7/8/8/8/8/8/4K3 w - - 0 1", "a7a8q"),
    ])
    func puttingTheMoveBackTakesItBack(fen: String, move: String) throws {
        for player in [Side.white, nil] {
            var rig = Rig(fen: fen, player: player)
            rig.sync.allowsTakeBack = true
            let before = rig.game
            try rig.game.play(#require(ChessMove(uci: move)))
            rig.board = rig.game.placement
            rig.send()
            rig.rest()
            #expect(rig.moves == [move])
            rig.update()
            rig.board = before.placement
            rig.send()
            rig.wait(.milliseconds(400))
            #expect(rig.takeBacks == 1)
            rig.game = before
            rig.update()
            rig.rest()
            #expect(rig.takeBacks == 1 && rig.status == .inSync && rig.leds.isEmpty)
            // Danach zählt ein anderer Zug sofort.
            rig.move("e1", "e2")
            #expect(rig.moves.count == (fen == ChessGame.standardFEN || fen == castleFEN ? 1 : 2))
        }
    }

    @Test func puttingAStandInPawnBackTakesThePromotionBack() {
        var rig = Rig(fen: "4k3/P7/8/8/8/8/8/4K3 w - - 0 1")
        rig.sync.allowsTakeBack = true
        rig.move("a7", "a8"); rig.rest()
        rig.play("a7a8q")
        rig.move("a8", "a7")
        #expect(rig.moves == ["a7a8q"] && rig.takeBacks == 1)
    }

    /// Erst wenn auch die geschlagene Figur wieder steht, ist der Zug zurückgestellt.
    @Test func captureIsTakenBackOnlyWithTheVictim() {
        var rig = Rig(fen: "4k3/8/8/3p4/4P3/8/8/4K3 w - - 0 1", player: nil)
        rig.sync.allowsTakeBack = true
        rig.lift("d5"); rig.move("e4", "d5")
        rig.play("e4d5")
        rig.move("d5", "e4")
        #expect(rig.takeBacks == 0)
        rig.place("p", "d5")
        #expect(rig.takeBacks == 1)
    }

    /// Wer auf dem Bildschirm zieht, hat das Brett noch im alten Stand. Das ist kein Zurückstellen.
    @Test func moveNotYetOnTheBoardIsNotTakenBack() {
        var rig = Rig()
        rig.sync.allowsTakeBack = true
        rig.play("e2e4")
        rig.lift("e2"); rig.place("P", "e2"); rig.rest()
        #expect(rig.takeBacks == 0)
        #expect(rig.status == .executeOpponentMove(ChessMove(uci: "e2e4")!))
        rig.move("e2", "e4"); rig.move("e4", "e2")
        #expect(rig.takeBacks == 1)
    }

    @Test func afterTheReplyNothingIsTakenBack() {
        var rig = Rig()
        rig.sync.allowsTakeBack = true
        rig.move("e2", "e4")
        rig.play("e2e4"); rig.play("e7e5")
        rig.move("e4", "e2"); rig.rest()
        #expect(rig.takeBacks == 0)
        // Auch der Zug des Computers lässt sich nicht für ihn zurückstellen.
        rig.move("e2", "e4"); rig.move("e7", "e5"); rig.move("e5", "e7"); rig.rest()
        #expect(rig.takeBacks == 0)
    }

    /// Der Bildschirm zeigt die Stellung vor dem Gegnerzug, das Brett darf mitgehen. Danach gehört der Zug wieder darauf.
    @Test func lookingBackTheBoardMayFollow() {
        var rig = Rig()
        rig.sync.allowsTakeBack = true
        rig.move("e2", "e4")
        rig.play("e2e4"); rig.play("e7e5")
        #expect(rig.status == .executeOpponentMove(ChessMove(uci: "e7e5")!))
        rig.lookBack(true)
        #expect(rig.status == .inSync && rig.leds.isEmpty, "Es steht schon, was der Bildschirm zeigt")
        rig.lookBack(false)
        #expect(rig.status == .executeOpponentMove(ChessMove(uci: "e7e5")!) && rig.leds == [sq("e7"), sq("e5")])
        rig.move("e7", "e5"); rig.rest()
        rig.lookBack(true)
        rig.move("e5", "e7"); rig.rest()
        #expect(rig.status == .inSync && rig.leds.isEmpty)
        rig.lookBack(false)
        #expect(rig.status == .executeOpponentMove(ChessMove(uci: "e7e5")!))
        rig.move("e7", "e5"); rig.rest()
        #expect(rig.status == .inSync && rig.takeBacks == 0 && rig.moves == ["e2e4"])
    }

    @Test(arguments: [true, false])
    func lookingBackBothMovesCanBeTakenBack(isReplyShown: Bool) {
        var rig = Rig()
        rig.sync.allowsTakeBack = true
        let start = rig.game
        rig.move("e2", "e4")
        rig.play("e2e4"); rig.play("e7e5")
        if isReplyShown { rig.move("e7", "e5"); rig.rest() }
        rig.lookBack(true)
        if isReplyShown { rig.move("e5", "e7") }
        #expect(rig.takeBacks == 0)
        rig.move("e4", "e2")
        #expect(rig.takeBacks == 1)
        rig.game = start
        rig.update(); rig.rest()
        #expect(rig.status == .inSync && rig.leds.isEmpty)
        rig.move("d2", "d4")
        #expect(rig.moves == ["e2e4", "d2d4"])
    }

    /// Wer beim Zurückschauen mit der eigenen Figur beginnt, stellt sie zurück und versucht keinen unerlaubten Zug.
    @Test func lookingBackIsNoForbiddenMove() {
        var rig = Rig()
        rig.sync.allowsTakeBack = true
        rig.move("e2", "e4")
        rig.play("e2e4"); rig.play("e7e5")
        rig.move("e7", "e5"); rig.rest()
        rig.lookBack(true)
        rig.move("e4", "e2"); rig.rest()
        #expect(!rig.statuses.contains { if case .forbiddenMove = $0 { true } else { false } })
        rig.move("e5", "e7")
        #expect(rig.takeBacks == 1)
    }

    /// Steht der eigene Zug noch gar nicht auf dem Brett, ist Zurückschauen kein Zurückstellen.
    @Test func lookingBackNeedsTheMoveOnTheBoard() {
        var rig = Rig()
        rig.sync.allowsTakeBack = true
        rig.play("e2e4"); rig.play("e7e5"); rig.rest()
        rig.lookBack(true); rig.rest()
        #expect(rig.takeBacks == 0)
        if case .mismatch = rig.status {} else { Issue.record("Beide Züge fehlen auf dem Brett") }
    }

    @Test func puttingBackIsAMismatchWhereItIsNotAllowed() {
        var rig = Rig()
        rig.move("e2", "e4")
        rig.play("e2e4")
        rig.move("e4", "e2"); rig.rest()
        #expect(rig.takeBacks == 0)
        #expect(rig.status == .forbiddenMove(ChessMove(uci: "e4e2")!, squares: [sq("e2"), sq("e4")]))
    }

    /// Nach dem Matt räumen die Spieler auf, daran ändert sich nichts mehr.
    @Test func finishedGameIsNotTakenBack() {
        var rig = Rig(fen: "6k1/5ppp/8/8/8/8/8/R3K3 w - - 0 1", player: nil)
        rig.sync.allowsTakeBack = true
        rig.move("a1", "a8")
        rig.play("a1a8")
        rig.move("a8", "a1"); rig.rest()
        #expect(rig.moves == ["a1a8"] && rig.takeBacks == 0)
        #expect(rig.status == .inSync && rig.leds.isEmpty)
    }

    /// Das Matt des Gegners leuchtet, bis es dasteht oder jemand abräumt.
    @Test func clearingTheBoardAfterMateIsNoMismatch() {
        var rig = Rig(fen: "6k1/5ppp/8/8/8/8/8/R3K3 w - - 0 1", player: .black)
        rig.play("a1a8")
        #expect(rig.status == .executeOpponentMove(ChessMove(uci: "a1a8")!))
        rig.move("a1", "a8")
        #expect(rig.status == .inSync)
        rig.lift("f7"); rig.lift("g7"); rig.rest()
        #expect(rig.status == .inSync && rig.leds.isEmpty)
    }

    /// Auch wer beim Aufbauen oder mit einer Abweichung aufgibt, räumt danach nur noch ab.
    @Test(arguments: [true, false])
    func clearingTheBoardAfterResigningNeedsNoGuidance(whileSettingUp: Bool) {
        var rig = whileSettingUp ? settingUp("rnbqkbnr/pppppppp/8/8/3N4/8/PPPPPPPP/RNBQKB1R") : Rig()
        if !whileSettingUp { rig.move("g1", "d4"); rig.rest() }
        #expect(rig.leds == squares("g1", "d4"))
        rig.game.resign(.white); rig.update()
        rig.lift("d4")
        #expect(rig.status == .inSync && rig.leds.isEmpty)
    }

    /// Übergibt jemand mitten in der Partie, gilt sofort die neue Aufteilung.
    @Test func handoverChangesWhoMayMove() {
        var rig = Rig(player: .white)
        rig.move("e2", "e4")
        rig.play("e2e4")
        rig.player = nil
        rig.update()
        rig.move("e7", "e5")
        #expect(rig.moves == ["e2e4", "e7e5"])
        rig.play("e7e5")
        rig.player = .black
        rig.update()
        rig.move("g1", "f3"); rig.rest()
        #expect(rig.moves.count == 2)
        #expect(rig.status == .mismatch([sq("g1"), sq("f3")]))
    }

    @Test(arguments: [false, true])
    func captureInEitherOrder(victimFirst: Bool) {
        var rig = Rig(fen: "4k3/8/8/3p4/4P3/8/8/4K3 w - - 0 1", targets: true)
        if victimFirst { rig.lift("d5"); rig.rest(); #expect(rig.status == .inSync); rig.lift("e4") } else { rig.lift("e4"); rig.lift("d5") }
        rig.rest()
        #expect(rig.status == .lifted(sq("e4"), targets: [sq("e5"), sq("d5")].sorted()))
        rig.place("P", "d5")
        #expect(rig.moves == ["e4d5"])
        #expect(rig.leds.isEmpty)
    }

    @Test func castlingKingFirstWaitsForRook() {
        var rig = Rig(fen: castleFEN)
        rig.move("e1", "g1")
        #expect(rig.moves.isEmpty)
        rig.rest()
        #expect(rig.leds == squares("h1", "f1"))
        rig.lift("h1")
        rig.place("R", "f1")
        #expect(rig.moves == ["e1g1"])
        #expect(rig.leds.isEmpty)
    }

    @Test func castlingRookFirst() {
        var quick = Rig(fen: castleFEN)
        quick.move("h1", "f1", settle: false)
        quick.move("e1", "g1")
        #expect(quick.moves == ["e1g1"])

        // Ein ruhender Turm wartet erst auf den König.
        var steady = Rig(fen: castleFEN)
        steady.move("h1", "f1")
        steady.wait(.seconds(1))
        #expect(steady.moves.isEmpty && steady.status == .inSync)
        steady.move("e1", "g1")
        #expect(steady.moves == ["e1g1"])
    }

    @Test(arguments: [("h1", "f1"), ("a1", "d1")])
    func rookBesideTheKingCountsAfterAWhile(from: String, to: String) {
        var rig = Rig(fen: castleFEN)
        rig.move(from, to)
        rig.wait(.milliseconds(1500))
        #expect(rig.moves.isEmpty)
        rig.wait(.milliseconds(500))
        #expect(rig.moves == [from + to])
    }

    /// Gewartet wird nur, wo wirklich eine Rochade daraus werden kann.
    @Test(arguments: [
        ("r3k2r/pppppppp/8/8/8/8/PPPPPPPP/R3K2R w - - 0 1", "h1", "f1"),
        (castleFEN, "h1", "g1"),
        ("4k3/8/8/1b6/8/8/8/4K2R w K - 0 1", "h1", "f1"),
    ])
    func otherRookMovesCountAtOnce(fen: String, from: String, to: String) {
        var rig = Rig(fen: fen)
        rig.move(from, to)
        #expect(rig.moves == [from + to])
    }

    @Test func kingInHandHoldsTheRookMoveBack() {
        var rig = Rig(fen: castleFEN, targets: true)
        rig.move("h1", "f1")
        rig.lift("e1"); rig.rest()
        #expect(rig.moves.isEmpty)
        #expect(rig.status == .lifted(sq("e1"), targets: [sq("g1")]) && rig.leds == squares("g1"))
        // Doch nur ein Turmzug.
        rig.place("K", "e1"); rig.rest()
        #expect(rig.moves == ["h1f1"])
    }

    /// Zu zweit darf der andere sofort antworten, dann war es ein Turmzug.
    @Test func quickReplySettlesTheRookMove() {
        var rig = Rig(fen: castleFEN, player: nil)
        rig.move("h1", "f1"); rig.move("e7", "e5")
        #expect(rig.moves == ["h1f1"])
    }

    /// Der Turmzug steht schon in der Partie, dann erst kommt der König.
    @Test(arguments: [("h1", "f1", "g1"), ("a1", "d1", "c1")], [Side.white, nil])
    func lateKingTurnsTheRookMoveIntoCastling(squares: (rook: String, rookTo: String, kingTo: String), player: Side?) throws {
        var rig = Rig(fen: castleFEN, player: player)
        rig.sync.allowsTakeBack = true
        let before = rig.game
        rig.move(squares.rook, squares.rookTo); rig.rest()
        rig.play(squares.rook + squares.rookTo)
        rig.lift("e1"); rig.rest()
        #expect(rig.status == .lifted(sq("e1"), targets: [sq(squares.kingTo)]))
        rig.place("K", squares.kingTo)
        #expect(rig.takeBacks == 1 && rig.moves.last == "e1" + squares.kingTo)
        rig.game = before
        rig.update()
        rig.play("e1" + squares.kingTo)
        rig.rest()
        #expect(rig.takeBacks == 1 && rig.moves.count == 2 && rig.status == .inSync && rig.leds.isEmpty)
    }

    /// Die Antwort des Computers steht schon in der Partie, aber noch nicht auf dem Brett.
    @Test func lateKingAlsoOvertakesTheReply() {
        var rig = Rig(fen: castleFEN)
        rig.sync.allowsTakeBack = true
        rig.move("h1", "f1"); rig.rest()
        rig.play("h1f1"); rig.play("e7e5")
        rig.move("e1", "g1")
        #expect(rig.takeBacks == 1 && rig.moves == ["h1f1", "e1g1"])
    }

    @Test func puttingTheRookBackStillTakesItBack() {
        var rig = Rig(fen: castleFEN, player: nil)
        rig.sync.allowsTakeBack = true
        rig.move("h1", "f1"); rig.rest()
        rig.play("h1f1")
        rig.move("f1", "h1")
        #expect(rig.takeBacks == 1 && rig.moves == ["h1f1"])
    }

    /// Online ist der Turmzug schon gesendet. Und wo keine Rochade erlaubt war, wird auch nachträglich keine daraus.
    @Test(arguments: [(castleFEN, false), ("r3k2r/pppppppp/8/8/8/8/PPPPPPPP/R3K2R w - - 0 1", true)])
    func lateKingIsAMismatchOtherwise(fen: String, allowsTakeBack: Bool) {
        var rig = Rig(fen: fen)
        rig.sync.allowsTakeBack = allowsTakeBack
        rig.move("h1", "f1"); rig.rest()
        rig.play("h1f1")
        rig.move("e1", "g1"); rig.rest()
        #expect(rig.takeBacks == 0 && rig.moves == ["h1f1"])
        #expect(rig.status == .forbiddenMove(ChessMove(uci: "e1g1")!, squares: [sq("e1"), sq("g1")]))
    }

    @Test func opponentCastlingLightsKingAndRook() {
        var rig = Rig(fen: castleFEN, player: .black)
        rig.play("e1c1")
        #expect(rig.leds == squares("e1", "c1", "a1", "d1"))
        rig.move("e1", "c1"); rig.rest()
        #expect(rig.leds == squares("e1", "c1", "a1", "d1"))
        rig.move("a1", "d1")
        #expect(rig.status == .inSync && rig.leds.isEmpty)
    }

    @Test func enPassantNeedsCapturedPawnRemoved() {
        let fen = "4k3/8/8/3pP3/8/8/8/4K3 w - d6 0 1"
        var rig = Rig(fen: fen)
        rig.move("e5", "d6")
        #expect(rig.moves.isEmpty)
        rig.rest()
        #expect(rig.leds == squares("d5"))
        rig.lift("d5")
        #expect(rig.moves == ["e5d6"])
    }

    @Test func promotionUsesPlacedPiece() {
        var rig = Rig(fen: "8/P3k3/8/8/8/8/8/4K3 w - - 0 1")
        rig.lift("a7")
        rig.place("N", "a8")
        #expect(rig.moves == ["a7a8n"])
    }

    @Test func promotionPawnStandInBecomesQueen() {
        var rig = Rig(fen: "8/P3k3/8/8/8/8/8/4K3 w - - 0 1")
        rig.move("a7", "a8")
        rig.wait(.milliseconds(800))
        #expect(rig.moves.isEmpty)
        rig.wait(.milliseconds(400))
        #expect(rig.moves == ["a7a8q"])
        rig.play("a7a8q")
        rig.rest()
        #expect(rig.status == .inSync && rig.leds.isEmpty)
        rig.play("e7f6")
        rig.move("e7", "f6")
        // Der Bauer zählt auch auf dem neuen Feld weiter als Dame.
        rig.move("a8", "d5")
        #expect(rig.moves == ["a7a8q", "a8d5"])
        rig.play("a8d5")
        rig.rest()
        #expect(rig.status == .inSync)
        rig.game.undo(3); rig.update()
        rig.board = rig.game.placement; rig.send(); rig.rest()
        #expect(rig.status == .inSync)
    }

    @Test func opponentPromotionAcceptsStandIn() {
        var rig = Rig(fen: "8/P3k3/8/8/8/8/8/4K3 w - - 0 1", player: .black)
        rig.play("a7a8q")
        rig.move("a7", "a8")
        #expect(rig.status != .inSync)
        rig.rest()
        #expect(rig.status == .inSync && rig.leds.isEmpty)
    }

    /// Beim Fortsetzen weiß der Abgleich nichts mehr von der Ersatzfigur, nur noch die Zugfolge.
    @Test func resumedGameStillAcceptsStandIn() {
        var rig = Rig(fen: "8/P3k3/8/8/8/8/8/4K3 w - - 0 1", start: false)
        for move in ["a7a8q", "e7f6", "a8d5", "f6g6"] { try! rig.game.play(ChessMove(uci: move)!) }
        rig.sync = BoardSynchronizer()
        rig.update()
        rig.board = rig.game.placement
        rig.board[sq("d5")] = Piece(.white, .pawn)
        rig.send(); rig.rest()
        #expect(rig.status == .inSync && rig.sync.hasMatched)
    }

    @Test func takebackShowsSquaresAndDoesNotReplay() {
        var rig = Rig()
        rig.move("e2", "e4")
        rig.play("e2e4")
        rig.game.undo(); rig.update()
        rig.rest()
        #expect(rig.moves == ["e2e4"])
        #expect(rig.status == .mismatch([sq("e2"), sq("e4")]))
        rig.move("e4", "e2")
        #expect(rig.status == .inSync)
        rig.move("e2", "e4")
        #expect(rig.moves == ["e2e4", "e2e4"])
    }

    @Test func newGameRequiresSetup() {
        var rig = Rig()
        rig.move("e2", "e4")
        rig.play("e2e4")
        rig.game = ChessGame(); rig.update()
        rig.rest()
        #expect(rig.moves == ["e2e4"])
        #expect(rig.leds == squares("e2", "e4"))
    }

    @Test func rotatedBoardIsDetected() {
        var rig = Rig(targets: true, flipped: true)
        #expect(rig.sync.isFlipped && rig.status == .inSync)
        rig.lift("e2")
        #expect(rig.leds == squares("d6", "d5"))
        #expect(rig.status == .lifted(sq("e2"), targets: [sq("e3"), sq("e4")]))
        rig.place("P", "e4")
        #expect(rig.moves == ["e2e4"])
        rig.flippedBoard = false
        rig.play("e2e4")
        rig.board = rig.game.placement
        rig.send(); rig.rest()
        #expect(!rig.sync.isFlipped && rig.status == .inSync)
    }

    @Test func rotatedBoardWithMissingPiece() {
        var rig = Rig(flipped: true, start: false)
        rig.board[sq("a2")] = nil
        rig.send(); rig.rest()
        #expect(rig.sync.isFlipped)
        #expect(rig.status == .mismatch([sq("a2")]))
        #expect(rig.leds == squares("h7"))
    }

    @Test func resetForgetsBoardAndAcceptsSingleMove() {
        var rig = Rig()
        rig.apply(rig.sync.reset())
        #expect(rig.sync.nextDeadline == nil)
        rig.board[sq("e2")] = nil; rig.board[sq("e4")] = Piece(.white, .pawn)
        rig.send(); rig.rest()
        #expect(rig.moves == ["e2e4"])
    }

    @Test func resetNeverSkipsTwoPlies() {
        var rig = Rig(player: .black)
        rig.play("e2e4")
        rig.apply(rig.sync.reset())
        #expect(rig.leds.isEmpty)
        rig.board[sq("e2")] = nil; rig.board[sq("e4")] = Piece(.white, .pawn)
        rig.board[sq("e7")] = nil; rig.board[sq("e5")] = Piece(.black, .pawn)
        rig.send(); rig.rest()
        #expect(rig.moves.isEmpty)
        #expect(rig.leds == squares("e5", "e7"))
    }
}

@Suite struct SimulatedBoardTests {
    @Test func emitsEventsAndRecordsLEDs() async {
        let board = SimulatedBoard()
        await board.connect()
        board.move(from: sq("e2"), to: sq("e4"))
        await board.setLEDs(LEDPattern(squares("e4")))
        await board.disconnect()
        var events: [BoardEvent] = []
        for await event in board.events {
            events.append(event)
            if event == .state(.disconnected) { break }
        }
        var lifted = Placement.start; lifted[sq("e2")] = nil
        var moved = lifted; moved[sq("e4")] = Piece(.white, .pawn)
        #expect(events == [
            .state(.connected(name: "Chessnut Simulator")), .placement(.start),
            .placement(lifted), .placement(moved), .state(.disconnected),
        ])
        #expect(board.ledPatterns == [LEDPattern(squares("e4"))])
        #expect(board.placement == moved)
    }
}

/// Spec B3: Ein Zugversuch, den die Regeln nicht erlauben, ist etwas anderes als eine verrutschte Figur.
@Suite struct ForbiddenMoveTests {
    /// Weiß steht im Schach, und der Turm bewacht die Reihe darüber.
    private static let checkFEN = "6k1/8/8/8/8/2r5/1q4K1/8 w - - 0 1"

    private func forbidden(_ uci: String, _ names: String...) -> BoardSyncStatus {
        .forbiddenMove(ChessMove(uci: uci)!, squares: names.map(sq).sorted())
    }

    @Test func kingStepsIntoCheckAndTriesAgain() {
        var rig = Rig(fen: Self.checkFEN)
        rig.move("g2", "g3"); rig.rest()
        #expect(rig.status == forbidden("g2g3", "g2", "g3") && rig.leds == squares("g2", "g3"))
        // Die Figur in der Hand gehört zurück oder darf gleich richtig ziehen.
        rig.lift("g3")
        #expect(rig.status == .placing(Piece(.white, .king), from: sq("g3"), on: sq("g2")))
        rig.place("K", "h2"); rig.rest()
        #expect(rig.status == forbidden("g2h2", "g2", "h2"), "Der zweite Versuch braucht auch einen Grund")
        rig.move("h2", "h1")
        #expect(rig.moves == ["g2h1"])
    }

    @Test func forbiddenCapture() {
        var rig = Rig(fen: "4k3/8/8/2p5/3p4/4K3/8/8 w - - 0 1")
        // Wer erst die geschlagene Figur wegnimmt und dann überlegt, versucht trotzdem einen Zug.
        rig.lift("d4"); rig.rest()
        rig.move("e3", "d4"); rig.rest()
        #expect(rig.status == forbidden("e3d4", "e3", "d4"))
    }

    @Test func forbiddenCastlingWithAndWithoutRook() {
        var rig = Rig(fen: "r3k2r/8/8/8/1b6/8/8/R3K2R w KQkq - 0 1")
        rig.move("e1", "g1"); rig.rest()
        #expect(rig.status == forbidden("e1g1", "e1", "g1"))
        rig.move("h1", "f1"); rig.rest()
        #expect(rig.status == forbidden("e1g1", "e1", "f1", "g1", "h1"))
        rig.move("g1", "e1"); rig.move("f1", "h1")
        #expect(rig.status == .inSync && rig.moves.isEmpty)
    }

    /// Wer sofort loslegt, bevor das Brett einmal zur Ruhe kam, bekommt für die Rochade trotzdem einen Grund.
    @Test func forbiddenCastlingBeforeTheBoardWasEverAtRest() {
        var rig = Rig(fen: "4k3/8/8/8/1b6/8/8/4K2R w K - 0 1", start: false)
        rig.send()
        rig.lift("e1", settle: false); rig.lift("h1"); rig.rest()
        rig.place("K", "g1"); rig.rest()
        rig.place("R", "f1"); rig.rest()
        #expect(rig.status == forbidden("e1g1", "e1", "f1", "g1", "h1"))
    }

    @Test func pinnedPawnPromotes() {
        var rig = Rig(fen: "8/r2P2K1/8/8/8/8/8/k7 w - - 0 1")
        rig.lift("d7", settle: false)
        rig.place("Q", "d8"); rig.rest()
        #expect(rig.status == forbidden("d7d8", "d7", "d8"))
    }

    @Test func ownPieceWhileTheOpponentThinks() {
        var rig = Rig()
        rig.move("e2", "e4"); rig.play("e2e4")
        rig.move("d2", "d4"); rig.rest()
        #expect(rig.status == forbidden("d2d4", "d2", "d4"))
    }

    /// Mehrere Figuren stehen falsch. Beim Aufräumen bleibt irgendwann nur eine übrig, das ist kein Zugversuch.
    @Test func tidyingUpIsNoAttempt() {
        var rig = Rig()
        rig.move("a1", "a5", settle: false); rig.move("h1", "h5"); rig.rest()
        #expect(rig.status == .mismatch(["a1", "h1", "a5", "h5"].map(sq)))
        rig.move("h5", "h1"); rig.rest()
        #expect(rig.status == .mismatch([sq("a1"), sq("a5")]))
        rig.move("a5", "a1")
        #expect(rig.status == .inSync)
        rig.move("a1", "a5"); rig.rest()
        #expect(rig.status == forbidden("a1a5", "a1", "a5"), "Jetzt passte das Brett wieder")
    }

    @Test func pieceOfTheOpponentHasOnlySlipped() {
        var rig = Rig()
        rig.move("a8", "a5"); rig.rest()
        #expect(rig.status == .mismatch([sq("a5"), sq("a8")]))
        // Zu zweit hat hier jemand gezogen, der nicht dran ist.
        var shared = Rig(player: nil)
        shared.move("e7", "e5"); shared.rest()
        #expect(shared.status == forbidden("e7e5", "e5", "e7"))
    }

    @Test func settingUpIsNoAttempt() {
        var rig = Rig(start: false)
        rig.sync.beginSetup()
        rig.move("e2", "e5"); rig.rest()
        #expect(rig.status == .mismatch([sq("e2"), sq("e5")]))
    }
}
