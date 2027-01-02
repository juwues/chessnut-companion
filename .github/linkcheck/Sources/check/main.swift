import Foundation
import Network
import PlaySession
import ChessDomain

@MainActor final class End {
    let link: NearbyNetworkLink; let name: String; var connected = false; var got: [String] = []
    init(_ i: NearbyInvitation, _ h: Bool) {
        name = h ? "host" : "guest"; link = NearbyNetworkLink(invitation: i, isHost: h)
        link.onEvent = { [unowned self] e in
            switch e {
            case .connected: connected = true
            case .disconnected: connected = false
            case .received(let d): got.append(String(decoding: d, as: UTF8.self))
            case .denied: print("  \(name) DENIED")
            }
        }
    }
}
@MainActor func wait(_ what: String, _ limit: Double, _ done: () -> Bool) async -> Bool {
    let start = ContinuousClock.now
    while !done() {
        if ContinuousClock.now - start > .seconds(limit) { print("FEHLT \(what) nach \(limit) s"); return false }
        try? await Task.sleep(for: .milliseconds(20))
    }
    print("ok \(what): \(ContinuousClock.now - start)"); return true
}
func service(_ i: NearbyInvitation) -> NWListener.Service { .init(name: i.serviceName, type: "_chessnutgame._tcp") }

@MainActor func run() async -> Bool {
    var ok = true
    let p = NWPathMonitor(); p.start(queue: .main); try? await Task.sleep(for: .seconds(1))
    print("Netze:", p.currentPath.availableInterfaces.map(\.name))
    for round in 1...3 {
        let i = NearbyInvitation(hostSide: .white), h = End(i, true), g = End(i, false)
        if round == 2 { g.link.open(); try? await Task.sleep(for: .seconds(3)); h.link.open() } else { h.link.open(); g.link.open() }
        ok = await wait("Runde \(round) verbinden", 30) { h.connected && g.connected } && ok
        h.link.send(Data("a".utf8)); g.link.send(Data("b".utf8))
        ok = await wait("Nachrichten", 5) { h.got == ["b"] && g.got == ["a"] } && ok
        h.link.close(); h.connected = false
        ok = await wait("Abbruch bemerkt", 15) { !g.connected } && ok
        try? await Task.sleep(for: .seconds(3)); h.link.open()
        ok = await wait("wieder verbinden", 30) { h.connected && g.connected } && ok
        h.link.close(); g.link.close()
    }
    // Ein Gerät, das zu sehen ist, aber nicht antwortet, wie in einem Netz, das seine Geräte trennt.
    let i = NearbyInvitation(hostSide: .white), g = End(i, false), h = End(i, true)
    let tcp = NWParameters.tcp; tcp.includePeerToPeer = true
    let mute = try! NWListener(using: tcp); mute.service = service(i)
    var tries: [Double] = []; let start = Date(); var held: [NWConnection] = []
    mute.newConnectionHandler = { c in MainActor.assumeIsolated { tries.append(Date().timeIntervalSince(start)); c.start(queue: .main); held.append(c) } }
    mute.start(queue: .main); g.link.open()
    try? await Task.sleep(for: .seconds(35))
    print("Versuche am stummen Gerät nach Sekunden:", tries.map { Int($0) })
    mute.cancel(); held.forEach { $0.cancel() }; try? await Task.sleep(for: .seconds(1)); h.link.open()
    ok = await wait("nach stummem Gerät verbinden", 40) { h.connected && g.connected } && ok
    h.link.close(); g.link.close()
    return ok
}
setvbuf(stdout, nil, _IOLBF, 0)
Task { @MainActor in exit(await run() ? 0 : 1) }
dispatchMain()
