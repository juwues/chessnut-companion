import BoardLink
import Testing
@testable import PlaySession

/// B7: Eine Suche endet immer, mit einem Brett oder mit einer Meldung.
@MainActor @Suite struct BoardSearchTests {
    private static let never = Duration.seconds(3600)

    private func make(searchTime: Duration, limit: Duration = .seconds(30), grace: Duration = .zero) -> (SimulatedBoard, BoardHub, BoardSearch) {
        let board = SimulatedBoard(searchTime: searchTime)
        let hub = BoardHub(connection: board)
        return (board, hub, BoardSearch(hub: hub, limit: limit, grace: grace))
    }

    @Test func findsTheBoard() async {
        let (_, hub, search) = make(searchTime: .milliseconds(50))
        #expect(search.phase == .searching)
        search.start()
        await eventually("verbunden") { search.phase == .connected(name: SimulatedBoard.name) }
        search.stop()
        await eventually("bleibt verbunden") { hub.placement != nil }
        #expect(hub.state.isConnected)
    }

    @Test func alreadyConnectedInTheBackground() async {
        let (_, hub, search) = make(searchTime: .zero)
        hub.connect()
        await eventually("verbunden") { hub.state.isConnected }
        search.start()
        await eventually("gleich fertig") { search.phase == .connected(name: SimulatedBoard.name) }
    }

    @Test func givesUpAfterTheLimitAndStopsSearching() async {
        let (_, hub, search) = make(searchTime: Self.never, limit: .milliseconds(80))
        search.start()
        await eventually("nicht gefunden") { search.phase == .notFound }
        await eventually("Suche beendet") { hub.state == .disconnected }
        #expect(search.phase == .notFound)
    }

    @Test func searchesAgain() async {
        let (board, hub, search) = make(searchTime: Self.never, limit: .milliseconds(50))
        search.start()
        await eventually("nicht gefunden") { search.phase == .notFound && hub.state == .disconnected }
        search.limit = .seconds(30)
        search.start()
        #expect(search.phase == .searching)
        await eventually("sucht wieder") { hub.state == .scanning }
        board.report(.connected(name: "Chessnut Go"))
        await eventually("beim zweiten Mal") { search.phase == .connected(name: "Chessnut Go") }
    }

    /// Kurz vor Schluss gefunden: Der Verbindungsaufbau wird nicht mehr abgewürgt, aber auch nie verkürzt.
    @Test(arguments: [Duration.seconds(100), .seconds(1)])
    func aBoardThatAnswersGetsTimeToConnect(grace: Duration) async {
        let (board, hub, search) = make(searchTime: Self.never, grace: grace)
        search.start()
        await eventually("sucht") { hub.state == .scanning }
        let start = ContinuousClock.now
        board.report(.connecting(name: "Chessnut Go"))
        await eventually("verbindet") { hub.state == .connecting(name: "Chessnut Go") }
        if grace > .seconds(30) {
            await eventually("verlängert") { search.deadline >= start + grace }
        } else {
            #expect(search.deadline > start + .seconds(10))
        }
        #expect(search.phase == .searching)
    }

    @Test func bluetoothOffPausesTheLimit() async throws {
        let (board, hub, search) = make(searchTime: Self.never)
        search.start()
        await eventually("sucht") { hub.state == .scanning }
        board.report(.bluetoothOff)
        await eventually("Bluetooth aus") { search.phase == .bluetoothOff }
        search.limit = .milliseconds(50)
        try await Task.sleep(for: .milliseconds(150))
        #expect(search.phase == .bluetoothOff)
        board.report(.scanning)
        await eventually("nicht gefunden") { search.phase == .notFound }
    }

    @Test func missingPermission() async {
        let (board, hub, search) = make(searchTime: Self.never)
        search.start()
        await eventually("sucht") { hub.state == .scanning }
        board.report(.unauthorized)
        await eventually("gesperrt") { search.phase == .unauthorized }
        // Wer in den Einstellungen war und es erlaubt hat, muss nichts noch einmal antippen.
        board.report(.scanning)
        await eventually("sucht von selbst weiter") { search.phase == .searching }
    }

    @Test func deniedPermissionStaysUntilItIsGranted() async throws {
        let hub = BoardHub(connection: SimulatedBoard(isAllowed: false)), search = BoardSearch(hub: hub, limit: .milliseconds(50))
        for _ in 1...2 {
            search.start()
            await eventually("abgelehnt") { search.phase == .unauthorized }
            try await Task.sleep(for: .milliseconds(100))
            #expect(search.phase == .unauthorized, "Kein Zeitlimit, solange die Erlaubnis fehlt")
            search.stop()
            await eventually("Suche beendet") { hub.state == .disconnected }
        }
    }

    @Test func stoppingEndsTheSearch() async {
        let (_, hub, search) = make(searchTime: Self.never)
        search.start()
        await eventually("sucht") { hub.state == .scanning }
        search.stop()
        await eventually("beendet") { hub.state == .disconnected }
    }
}
