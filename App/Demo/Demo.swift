#if DEBUG
import Analysis
import BoardLink
import ChessDomain
import Coach
import EngineKit
import Foundation
import LichessKit
import PlaySession
import Synchronization

/// Startet die App mit simuliertem Brett und Beispielpartien, für UI-Tests und die Arbeit im Simulator.
/// Die Engines sind echt, nur Brett und Coach sind Attrappen.
///
/// Analyse ohne Wartezeit: `-ausgewertet` (dieselbe Partie wie `-falle`, schon ausgewertet, mit Werten von Stockfish), mit `-zeige analyse` dazu `-zug 13` (nach diesem Halbzug) und `-karte jess`, `probieren` oder `blaettern` (gleich mit dieser Karte).
///
/// Startargumente: `-demo`, optional `-hell`, `-wie-system` (folgt dem Simulator), `-einfuehrung` (erster Start, noch ohne Partien, mit `-seite coach` gleich auf dieser Seite), `-erklaeren` (Karten, die beim ersten Mal etwas erklären), `-neuerungen` (als käme die App gerade von einem Update), `-name Mika` (im Profil steht schon ein Name), `-galerie`, `-ohne-netz` (Modelle lassen sich nicht laden), `-online` (bei Lichess angemeldet, Gegner ist eine Attrappe), `-herausforderung` (dort fordert dich gleich jemand heraus), `-einladung 5` (dasselbe nach so vielen Sekunden, nach der Partie möchte er eine Revanche), `-brett-weg` (die Verbindung zum Brett bricht gleich ab), `-speicher` (zwei Partien liegen auf dem Brett), `-falle` (die neueste Partie enthält zwei klare Fehler), `-zu-zweit` (die neueste Partie spielten zwei Menschen, schon ausgewertet), `-nachholen` (Partien ohne Auswertung werden wie in der echten App von sich aus ausgewertet), `-verlauf` (fünf ausgewertete Partien, noch ein Sieg gegen dieselbe Stärke wäre der dritte in Folge), `-unlesbar` (eine gespeicherte Partie ist beschädigt), `-schluessel` (als wäre ein Claude-Schlüssel hinterlegt), `-tageslimit` (die KI hat für heute keine Antworten mehr), `-restzeit 25` (Sekunden für den Nutzer in der Partie aus `-partie`, mit 5 Minuten Bedenkzeit), `-quer` (öffnet diese Partie gleich im Querformat) und `-boardMoves e2e4,g1f3` für Züge, die „von Hand“ auf dem Brett geschehen, sobald es verbunden ist. `-mitspieler` (am zweiten iPhone sitzt eine Attrappe, mit `-abbruch` ist sie nach ihrem ersten Zug eine Weile weg, mit `-verlassen` kommt sie nicht wieder). `-stoert` (drei Meldungen vom Coach sind schon ungelesen geschlossen, mit `-partie e2e4,d7d5 -zeige partie` auch die vierte). `-geraete schwach` öffnet gleich eine laufende Partie an zwei iPhones, die so verbunden ist oder so liegt (Namen in `DemoContact`). Für zwei echte Simulatoren `-einladen <Code>` und `-beitreten <Code>` mit derselben Einladung als Adresse, dazu `-zuege e2e4,g1f3` für die eigenen Züge dort. Mit nur einem davon wartet es, und `-verbindungshilfe` öffnet dann die Hilfe, sobald sie angeboten wird. `-brettstellung <FEN>` stellt die Figuren schon vorher so auf das Brett. `-angehoben d6,g4` hebt danach diese Figuren an, nach je zehn Sekunden die nächste, und nimmt jede fünfmal neu auf. Mit `-wackelkontakt` geht es alle vier Sekunden aus und wieder an. `-tester` und `-verkauf` bieten das Zusatzpaket an, kostenlos oder als Kauf bei einer Attrappe des App Store, die mit `-ohne-app-store` nicht antwortet. Die beiden Partien ohne Grenze sind dann schon gespielt. `-telefon anna` zeigt einen Bildschirm für die Bilder der Einführung (Namen in `DemoPhone`). `-zeige einstellungen` öffnet gleich diesen Bildschirm (Namen in `screens(of:)`), für `scripts/pictures.sh`. `-sitzweise gegenueber` (oder `nebeneinander`) macht aus der Partie aus `-partie` eine zwischen Anna und Ben, `-tipp` fragt darin gleich nach einem Tipp. `-brettmodell air` macht es zu diesem Brett (Namen in `BoardModel`), `-brettsuche` öffnet gleich das Fenster zum Verbinden, `-pruefung leds` die Prüfung des Bretts an dieser Stelle (`figuren`, `leds`, `ton`, `fertig`, `fehler`). Mit `-getrennt` verbindet man es erst in der App, mit `-ohne-brett` ist keins zu finden, mit `-ohne-bluetooth` ist Bluetooth für die App abgelehnt.
@MainActor
struct Demo {
    var boardMoves: [ChessMove]
    var liftedSquares: [Square] = []
    var runningGame: [ChessMove] = []
    var isLight = false
    var followsSystem = false
    var showsIntro = false
    var explains = false
    var isUpdated = false
    /// `-app-start`: Die Startseite tritt auf wie nach einem echten Start. Sonst steht sie gleich fertig da, damit kein Bild davon abhängt, wie schnell es entsteht.
    var showsArrival = false
    var hasClaudeKey = false
    var isOverLimit = false
    var hasStoredGames = false
    var isDisconnected = false
    var hasNoBoard = false
    var hasNoPermission = false
    var isFlaky = false
    /// `-brett-weg`: Die Verbindung zum Brett bricht kurz nach dem Start ab und kommt nicht wieder.
    var losesBoard = false
    var hasBrokenGame = false
    var hasTrap = false
    var hasHistory = false
    var hasReviewedTrap = false
    var hasTwoPlayerGame = false
    var catchesUp = false
    var feelsDisturbed = false
    var lichess: DemoLichess?
    var secondsLeft: Double?
    var placement: Placement?
    var hasPartner = false
    /// Wie lange der Mitspieler nach seinem ersten Zug weg ist.
    var partnerAbsence: Duration?
    /// Öffnet gleich eine laufende Partie an zwei iPhones in diesem Zustand.
    var contact: DemoContact?
    var phone: DemoPhone?
    var invitation: (NearbyInvitation, isHost: Bool)?
    var ownMoves: [ChessMove] = []
    var ownName: String?
    var package: ExtraPackage.Offer?
    var hasNoAppStore = false
    var screen: String?
    /// Zwei Menschen spielen die laufende Partie an diesem Bildschirm.
    var seating: Seating?
    var asksForHint = false

    /// `-film` zeigt statt der App das Fenster zum Teilen einer Beispielpartie, `-film-online` das einer ausgewerteten gegen einen Menschen.
    static let film: GameRecord? = {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-film-online") {
            var record = GameRecord(online: OnlineGame(id: "demo", opponentName: "anna_b"), playerSide: .white)
            (record.moves, record.outcome) = (operaGame, .win(.white, .checkmate))
            record.review = GameReview(moves: [], accuracyWhite: 91, accuracyBlack: 62)
            return record
        }
        return arguments.contains("-film") ? GameRecord(opponent: .maia(.small, elo: 1500), playerSide: .white, moves: operaGame, outcome: .win(.white, .checkmate)) : nil
    }()
    /// `-film-scheitert`: Das Bild gelingt, das Video nicht.
    static let filmFails = ProcessInfo.processInfo.arguments.contains("-film-scheitert")
    /// `-wenige-bilder` schreibt das Video mit zwei Bildern je Sekunde. Die Rechner von GitHub zeichnen 3D ohne Grafikchip,
    /// ein ganzer Film dauert dort mehrere Minuten.
    static let savesFrames = ProcessInfo.processInfo.arguments.contains("-wenige-bilder")
    /// `-film-langsam`: Mit `-wenige-bilder` wäre das Video auf einem schnellen Mac fertig, bevor der Test den wartenden Knopf ansieht.
    static let filmIsSlow = ProcessInfo.processInfo.arguments.contains("-film-langsam")
    /// `-galerie` zeigt statt der App alle gemeinsamen Komponenten.
    static let showsGallery = ProcessInfo.processInfo.arguments.contains("-galerie")

    /// Für Bilder im Querformat ohne Tippen und Drehen, etwa über `simctl`.
    static let isLandscape = ProcessInfo.processInfo.arguments.contains("-quer")
    /// Öffnet die Hilfe beim Verbinden, sobald sie angeboten wird.
    static let showsConnectionHelp = ProcessInfo.processInfo.arguments.contains("-verbindungshilfe")

    /// `-seite coach`: Die Einführung beginnt auf dieser Seite.
    static let introPage: IntroPage? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-seite"), arguments.indices.contains(index + 1) else { return nil }
        return IntroPage.allCases.first { "\($0)" == arguments[index + 1] }
    }()

    enum AnalysisCard: String { case jess, probieren, blaettern }
    /// `-zug 13`, `-karte jess`: So beginnt die vollständige Analyse, für Bilder ohne Tippen.
    static let analysis: (ply: Int, card: AnalysisCard?)? = {
        let arguments = ProcessInfo.processInfo.arguments
        func value(_ name: String) -> String? { arguments.firstIndex(of: name).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil } }
        return value("-zug").flatMap { Int($0) }.map { ($0, value("-karte").flatMap(AnalysisCard.init)) }
    }()

    static func fromLaunchArguments(_ arguments: [String] = ProcessInfo.processInfo.arguments) -> Demo? {
        guard arguments.contains("-demo") else { return nil }
        func list(_ name: String) -> [String] {
            let list = arguments.firstIndex(of: name).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
            return (list ?? "").split(separator: ",").map(String.init)
        }
        func moves(_ name: String) -> [ChessMove] { list(name).compactMap { ChessMove(uci: $0) } }
        let placement = arguments.firstIndex(of: "-brettstellung").flatMap { arguments.indices.contains($0 + 1) ? Placement(fen: arguments[$0 + 1]) : nil }
        let secondsLeft = arguments.firstIndex(of: "-restzeit").flatMap { arguments.indices.contains($0 + 1) ? Double(arguments[$0 + 1]) : nil }
        func invitation(_ name: String) -> NearbyInvitation? {
            arguments.firstIndex(of: name).flatMap { arguments.indices.contains($0 + 1) ? URL(string: arguments[$0 + 1]) : nil }.flatMap { try? NearbyInvitation(url: $0) }
        }
        let nearby = invitation("-einladen").map { ($0, isHost: true) } ?? invitation("-beitreten").map { ($0, isHost: false) }
        return Demo(boardMoves: moves("-boardMoves"), liftedSquares: list("-angehoben").compactMap { Square($0) }, runningGame: moves("-partie"), isLight: arguments.contains("-hell"), followsSystem: arguments.contains("-wie-system"),
                    showsIntro: arguments.contains("-einfuehrung"), explains: arguments.contains("-erklaeren"), isUpdated: arguments.contains("-neuerungen"), showsArrival: arguments.contains("-app-start"), hasClaudeKey: arguments.contains("-schluessel"),
                    isOverLimit: arguments.contains("-tageslimit"),
                    hasStoredGames: arguments.contains("-speicher"), isDisconnected: arguments.contains("-getrennt"), hasNoBoard: arguments.contains("-ohne-brett"), hasNoPermission: arguments.contains("-ohne-bluetooth"), isFlaky: arguments.contains("-wackelkontakt"), losesBoard: arguments.contains("-brett-weg"), hasBrokenGame: arguments.contains("-unlesbar"),
                    hasTrap: arguments.contains("-falle"), hasHistory: arguments.contains("-verlauf"), hasReviewedTrap: arguments.contains("-ausgewertet"), hasTwoPlayerGame: arguments.contains("-zu-zweit"), catchesUp: arguments.contains("-nachholen"), feelsDisturbed: arguments.contains("-stoert"),
                    lichess: arguments.contains("-online") ? DemoLichess(isChallenging: arguments.contains("-herausforderung"), invitesAfter: list("-einladung").first.flatMap(Double.init).map { .seconds($0) }) : nil, secondsLeft: secondsLeft, placement: placement,
                    hasPartner: arguments.contains("-mitspieler"), partnerAbsence: arguments.contains("-verlassen") ? .seconds(3600) : arguments.contains("-abbruch") ? .seconds(12) : nil, contact: list("-geraete").first.flatMap(DemoContact.init), phone: list("-telefon").first.flatMap(DemoPhone.init), invitation: nearby, ownMoves: moves("-zuege"), ownName: list("-name").first,
                    package: arguments.contains("-tester") ? .tester : arguments.contains("-verkauf") ? .purchase : nil, hasNoAppStore: arguments.contains("-ohne-app-store"),
                    screen: list("-zeige").first, seating: list("-sitzweise").first.map { $0 == "gegenueber" ? .across : .beside }, asksForHint: arguments.contains("-tipp"))
    }

    func makeModel() -> AppModel {
        let defaults = UserDefaults(suiteName: "demo") ?? .standard
        defaults.removePersistentDomain(forName: "demo")
        let settings = AppSettings(defaults: defaults)
        settings.remembersBoard = (!boardMoves.isEmpty || hasStoredGames || placement != nil || isFlaky || losesBoard) && !isDisconnected
        settings.hasSeenIntro = !showsIntro
        settings.knowsJess = !showsIntro
        settings.explained = explains ? [] : Set(Explainer.allCases)
        if !isUpdated { settings.news = ReleaseNews(settled: Bundle.main.version) }
        if isLight { settings.appearance = .light }
        if followsSystem { settings.appearance = .system }
        if let ownName { settings.ownName = ownName }
        if feelsDisturbed { for _ in 0..<3 { _ = settings.asksAboutLiveCoach(after: .closed) } }
        if package != nil { Self.records.prefix(2).forEach { settings.coachAllowance.count($0) } }
        let arguments = ProcessInfo.processInfo.arguments
        let boardModel = arguments.firstIndex(of: "-brettmodell").flatMap { arguments.indices.contains($0 + 1) ? BoardModel(rawValue: arguments[$0 + 1]) : nil }
        if boardModel != nil { settings.remembersBoard = !isDisconnected }
        if arguments.contains("-brettsuche") { settings.resumesBoardSearch = true }
        let board = SimulatedBoard(name: boardModel?.title ?? SimulatedBoard.name, placement: placement ?? .start, recordings: hasStoredGames ? Self.recordings : [], searchTime: hasNoBoard ? .seconds(3600) : isDisconnected ? .seconds(8) : .zero,
                                   isAllowed: !hasNoPermission)
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        if hasBrokenGame {
            let games = folder.appending(path: "Games")
            try? FileManager.default.createDirectory(at: games, withIntermediateDirectories: true)
            try? Data("kaputt".utf8).write(to: games.appending(path: "kaputt.json"))
        }
        let lichessHTTP: any HTTPClient & HTTPLineClient = if let lichess { lichess } else { URLSessionHTTPClient() }
        let partner: (@MainActor (NearbyInvitation, Bool) -> any NearbyLink) = { [hasPartner, partnerAbsence, phone, contact = contact ?? (phone?.partnerName == nil ? nil : .good)] in
            hasPartner || contact != nil ? DemoPartner.link(for: $0, isHost: $1, name: phone?.partnerName ?? "Anna", absence: partnerAbsence, contact: contact) : NearbyNetworkLink(invitation: $0, isHost: $1)
        }
        let model = AppModel(settings: settings, board: board, directory: folder,
                             coachAccount: CoachAccount(host: "coach.example", store: DemoSecrets(hasClaudeKey ? [.claude: "demo"] : [:]), http: DemoInvitations()),
                             coach: DemoCoach(outage: isOverLimit ? .dailyLimit : nil),
                             lichessStore: DemoSignIn(isSignedIn: lichess != nil), lichessHTTP: lichessHTTP, chessComHTTP: DemoChessCom(), package: ExtraPackage(offersTesterUnlock: package == .tester, store: package == .purchase ? DemoAppStore(isReachable: !hasNoAppStore) : nil),
                             arrival: showsArrival ? AppArrival() : AppArrival(marks: []), speech: SilentSpeech(), sound: SilentSounds(), nearbyLink: partner)
        var running = runningGame.isEmpty ? [] : [GameRecord(opponent: .maia(.small, elo: 1500), playerSide: .white, moves: runningGame)]
        if let seating, !running.isEmpty {
            settings.seating = seating
            running[0] = GameRecord(opponent: nil, playerSide: .white, names: PlayerNames(white: "Anna", black: "Ben"), moves: runningGame)
        }
        if let secondsLeft, !running.isEmpty {
            running[0].clock = GameClock(control: TimeControl(minutes: 5), white: .seconds(300 - secondsLeft), black: .seconds(83))
        }
        if let contact {
            running.insert(contact.record, at: 0)
        }
        model.catchesUpOnReviews = catchesUp
        model.seed(running + (hasTwoPlayerGame ? [Self.twoPlayerGame] : []) + (showsIntro ? [] : hasHistory ? Self.history : hasReviewedTrap ? [Self.reviewedTrap] + Self.records.dropFirst() : hasTrap ? [Self.trap] + Self.records.dropFirst() : Self.records))
        model.library.source = Self.download
        model.undoLimit = .seconds(20)
        model.noticeLimit = .seconds(12)
        model.invitationLimit = .seconds(20)
        if hasNoBoard { model.boardSearchLimit = .seconds(12) }
        model.onGameStart = { [boardMoves, liftedSquares, ownMoves, isAlone = invitation == nil] in
            // `-zuege` ohne Einladung: Diese Züge spielt die Demo auf dem Bildschirm, etwa bis zum Matt.
            if isAlone {
                Task {
                    for move in ownMoves {
                        repeat { guard (try? await Task.sleep(for: .seconds(1))) != nil else { return } } while model.session?.play(move) != true
                    }
                }
            }
            Task {
                for move in boardMoves {
                    repeat { guard (try? await Task.sleep(for: .seconds(1.5))) != nil else { return } } while !model.hub.state.isConnected
                    board.move(from: move.from, to: move.to)
                }
                for square in liftedSquares {
                    guard (try? await Task.sleep(for: .seconds(10))) != nil else { return }
                    guard let piece = board.lift(square) else { continue }
                    // „Kommt weg“ steht nur drei Sekunden da, so lange dauert bei GitHub ein einziger Blick des Tests.
                    for _ in 0..<5 {
                        guard (try? await Task.sleep(for: .seconds(2.6))) != nil else { return }
                        board.place(piece, on: square)
                        guard (try? await Task.sleep(for: .seconds(0.4))) != nil else { return }
                        board.lift(square)
                    }
                }
            }
        }
        if let invitation {
            settings.ownName = invitation.isHost ? "Julius" : "Anna"
            model.pairNearby(invitation.0, isHost: invitation.isHost)
            Task { [ownMoves] in
                for move in ownMoves {
                    repeat { guard (try? await Task.sleep(for: .seconds(1))) != nil else { return } } while model.session?.play(move) != true
                }
            }
        }
        if losesBoard {
            Task {
                try? await Task.sleep(for: .seconds(1))
                board.loseConnection()
            }
        }
        if isFlaky {
            Task {
                while (try? await Task.sleep(for: .seconds(4))) != nil {
                    board.loseConnection()
                    guard (try? await Task.sleep(for: .seconds(4))) != nil else { return }
                    await board.connect()
                }
            }
        }
        if Self.isLandscape || contact != nil && contact != .waiting, let game = model.currentGame { model.resume(game) }
        if let screen { show(screen, in: model) }
        if feelsDisturbed, screen == "partie", let session = model.session {
            Task {
                // Die Dame ist weg, und die Meldung dazu stört.
                session.play(ChessMove(uci: "d1g4")!)
                while session.talk == nil { guard (try? await Task.sleep(for: .seconds(0.5))) != nil else { return } }
                session.dismissTalk()
            }
        }
        if asksForHint { model.session?.requestHint() }
        if let index = arguments.firstIndex(of: "-pruefung"), arguments.indices.contains(index + 1) { Self.check(model, upTo: arguments[index + 1]) }
        // `-exakter`: die andere Spielweise ist eingestellt. `-modell 79m`: Dieses Maia-Modell ist gewählt, aber noch nicht da, mit `-modell-laden` lädt es schon.
        if arguments.contains("-exakter") { settings.prefer(.stockfish) }
        if let index = arguments.firstIndex(of: "-modell"), arguments.indices.contains(index + 1), let item = MaiaModel(rawValue: arguments[index + 1]) {
            model.chooseModel(item)
            if arguments.contains("-modell-laden") { model.library.download(item) }
        }
        contact?.prepare(model)
        phone?.show(in: model)
        return model
    }

    private static func check(_ model: AppModel, upTo step: String) {
        Task {
            while model.hub.placement == nil { guard (try? await Task.sleep(for: .seconds(0.2))) != nil else { return } }
            let check = BoardCheck(hub: model.hub)
            model.boardCheck = check
            while step != "figuren", check.current == .pieces { guard (try? await Task.sleep(for: .seconds(0.2))) != nil else { return } }
            guard ["ton", "fertig", "fehler"].contains(step) else { return }
            check.answer(step != "fehler")
            if step != "ton", check.current == .tone { check.answer(true) }
        }
    }

    private func show(_ screen: String, in model: AppModel) {
        if screen == "partie" {
            // Ohne laufende beginnt eine neue, noch vor dem ersten Zug.
            if let game = model.currentGame { return model.resume(game) }
            return model.startGame(.maia(.small, elo: 1500), side: .white)
        }
        if screen == "zusatzpaket" { return model.packageOccasion = .settings }
        guard let route = Self.screens(of: model)[screen] else { fatalError("Kein Bildschirm „\(screen)“") }
        model.path = [route]
    }

    /// Die Auswertungen gibt es nur mit `-verlauf`: Dort ist schon alles gerechnet, das Bild muss auf keine Engine warten.
    private static func screens(of model: AppModel) -> [String: Route] {
        var screens: [String: Route] = [
            "neue-partie": .newGame(.computer), "auswahl": .playTogether, "zu-zweit": .newGame(.twoPlayer), "zwei-geraete": .newGame(.twoDevices), "online": .newGame(.online), "partien": .games,
            "einstellungen": .settings, "neuerungen": .news, "profil": .profile, "brett": .boardSettings, "brettdesign": .boardStyle, "gegner": .opponentSettings, "coach": .coachSettings,
        ]
        // Eine mit eigenem Fehler, sonst hätte Jess nichts zu besprechen.
        if let lost = model.games.first(where: { game in game.review?.moves.contains { $0.judgement == .blunder && $0.side == game.playerSide } == true }) {
            screens["partiedetails"] = .review(lost.id)
            screens["partiedetails-nach-partie"] = .review(lost.id, closes: true)
            screens["analyse"] = .analysis(lost.id)
            screens["besprechung"] = .guidedReview(lost.id)
        }
        return screens
    }

    /// Lädt nichts. Das mittlere Modell ist nach acht Sekunden da, das große bleibt unterwegs stehen, damit man es in Ruhe abbrechen kann.
    /// Mit `-ohne-netz` bricht es stattdessen ab.
    private static func download(_ model: MaiaModel) -> AsyncThrowingStream<Double, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await Task.sleep(for: .seconds(2))
                    for step in 1...(model == .medium ? 60 : 38) {
                        continuation.yield(Double(step) / 60)
                        try await Task.sleep(for: .seconds(0.1))
                    }
                    if ProcessInfo.processInfo.arguments.contains("-ohne-netz") { throw URLError(.notConnectedToInternet) }
                    if model != .medium { try await Task.sleep(for: .seconds(3600)) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Morphy gegen Herzog Karl und Graf Isouard, Paris 1858. Der Nutzer spielt hier Schwarz.
    static let operaGame = """
        e2e4 e7e5 g1f3 d7d6 d2d4 c8g4 d4e5 g4f3 d1f3 d6e5 f1c4 g8f6 f3b3 d8e7 b1c3 c7c6 c1g5 b7b5 c3b5 c6b5 c4b5 b8d7 \
        e1c1 a8d8 d1d7 d8d7 h1d1 e7e6 b5d7 f6d7 b3b8 d7b8 d1d8
        """.split(separator: " ").compactMap { ChessMove(uci: String($0)) }

    /// Der Nutzer spielt Weiß, übersieht erst einen geschenkten Springer und verliert dann einen Läufer. Beides kostet so viel,
    /// dass Stockfish es bei jeder Suchtiefe als Fehler wertet.
    static var trap: GameRecord {
        let moves = "e2e4 e7e5 g1f3 d7d6 f1c4 c8g4 h2h3 g4h5 b1c3 g8f6 d2d3 f6e4 e1g1 e4c3 b2c3 f8e7 c4f7 h5f7 d3d4".split(separator: " ").compactMap { ChessMove(uci: String($0)) }
        return GameRecord(startedAt: Date(timeIntervalSince1970: 1_797_600_000), opponent: .maia(.small, elo: 1500), playerSide: .white, moves: moves,
                          outcome: .win(.black, .resignation))
    }

    /// Mit den Werten, zu denen Stockfish kommt. Anders als in `history` unterscheiden sich die Züge, und Jess hat zu jedem etwas zu sagen.
    private static var reviewedTrap: GameRecord {
        // Bewertung nach dem Zug, Einstufung, bester Zug und wie es mit ihm weiterginge.
        let lines = """
            43 best e2e4 e4 c6 c4 e6
            35 best e7e5 e5 Nf3 Nc6 d4
            33 best g1f3 Nf3 Nc6 Bb5 Bc5
            58 good b8c6 Nc6 d4 exd4 Nxd4
            35 good d2d4 d4 exd4 Nxd4 g6
            102 inaccuracy g8f6 Nf6 d4 exd4 Nxd4
            78 best h2h3 h3 Be6 Bxe6 fxe6
            83 best g4h5 Bh5 d4 Nd7 Qe2
            81 good d2d4 d4 Nd7 Nc3 Ngf6
            82 best g8f6 Nf6 d4 Bxf3 gxf3
            71 good d2d4 d4 exd4 Qxd4 Nc6
            438 blunder c7c6 c6 Qe2 Be7 g4
            -104 blunder d3e4 dxe4 Be7 Ne2 Bxf3
            -86 best e4c3 Nxc3 bxc3 Nd7 Rb1
            -109 best b2c3 bxc3 Nd7 d4 Be7
            -106 best f8e7 Be7 Rb1 b6 Re1
            -529 blunder a1b1 Rb1 b6 Re1 Nd7
            -518 best h5f7 Bxf7 d4 O-O Rb1
            -525 good a1b1 Rb1 O-O Rxb7 Qc8
            """.split(separator: "\n").map { $0.split(separator: " ").map(String.init) }
        var record = trap
        guard let game = try? record.game() else { return record }
        var before = 30
        let moves = zip(game.moves, lines).enumerated().map { ply, pair in
            let (move, line) = pair, after = Int(line[0]) ?? 0, sign = move.side == .white ? 1 : -1
            defer { before = after }
            return ReviewedMove(ply: ply, side: move.side, san: move.san, move: move.move, scoreBefore: .centipawns(before), scoreAfter: .centipawns(after),
                                winBefore: WinProbability.percent(for: .centipawns(sign * before)), winAfter: WinProbability.percent(for: .centipawns(sign * after)),
                                judgement: MoveJudgement.allCases.first { "\($0)" == line[1] } ?? .good, bestMove: ChessMove(uci: line[2]), bestLine: Array(line[3...]))
        }
        record.review = GameReview(moves: moves, accuracyWhite: 44, accuracyBlack: 64)
        return record
    }

    /// Erst dreimal in dieselbe Falle, dann zwei Siege: ergibt einen Vorsatz und einen Schnitt.
    static var history: [GameRecord] {
        let day = 86_400.0, base = Date(timeIntervalSince1970: 1_797_600_000)
        let losses = (2..<5).map { index in
            var record = GameRecord(startedAt: base - Double(index) * day, opponent: trap.opponent, playerSide: .white, moves: trap.moves, outcome: trap.outcome)
            // Le2 lässt das Matt durch den Springer zu.
            record.review = review(of: record, allowingMate: 12, answer: "Nf3#", accuracy: 58 + Double(index))
            return record
        }
        let wins = (0..<2).map { index in
            var record = GameRecord(startedAt: base - Double(index) * day, opponent: trap.opponent, playerSide: .white, moves: scholar, outcome: .win(.white, .checkmate))
            record.review = review(of: record, allowingMate: 5, answer: "Qxf7#", accuracy: 84)
            return record
        }
        return wins + losses
    }

    /// Dieselben Züge wie `trap`, aber am Brett zwischen zwei Menschen. Auf beiden Seiten gibt es etwas zu besprechen.
    private static var twoPlayerGame: GameRecord {
        var record = GameRecord(startedAt: trap.startedAt + 3600, opponent: nil, playerSide: .white, moves: trap.moves, outcome: trap.outcome)
        record.review = review(of: record, allowingMate: 12, answer: "Nf3#", accuracy: 58)
        // Schwarz stellt den Springer ein, Weiß sieht es nicht.
        record.review?.moves[11].judgement = .mistake
        record.review?.moves[11].winBefore = 62
        return record
    }

    /// Jeder Zug gilt als bester, bis auf den einen, der ein Matt zulässt.
    private static func review(of record: GameRecord, allowingMate mistake: Int, answer: String, accuracy: Double) -> GameReview? {
        guard let game = try? record.game() else { return nil }
        let moves = game.moves.enumerated().map { ply, move in
            let loser = game.moves[mistake].side
            func chance(_ ply: Int) -> Double { ply > mistake ? (move.side == loser ? 0 : 100) : 50 }
            func score(_ ply: Int) -> Score { ply > mistake ? .mate(loser == .white ? -1 : 1) : .centipawns(0) }
            return ReviewedMove(ply: ply, side: move.side, san: move.san, move: move.move, scoreBefore: score(ply), scoreAfter: score(ply + 1),
                                winBefore: chance(ply), winAfter: chance(ply + 1), judgement: ply == mistake ? .blunder : .best, bestMove: nil,
                                bestLine: ply == mistake + 1 ? [answer] : [])
        }
        return GameReview(moves: moves, accuracyWhite: accuracy, accuracyBlack: 100 - accuracy / 2)
    }

    private static var scholar: [ChessMove] {
        "e2e4 e7e5 f1c4 b8c6 d1h5 g8f6 h5f7".split(separator: " ").compactMap { ChessMove(uci: String($0)) }
    }

    /// Neueste zuletzt: erst eine Partie bis zum Matt, dann eine, bei der das Ergebnis offen ist.
    static var recordings: [BoardRecording] {
        [operaGame, Array(operaGame.prefix(24))].map { moves in
            var game = ChessGame(), placements = [game.placement]
            for move in moves where (try? game.play(move)) != nil { placements.append(game.placement) }
            return BoardRecording(placements)
        }
    }

    /// Je eine Partie für jedes `GameMark`, dazu eine unterbrochene und eine mit Namen.
    static var eachKind: [GameRecord] {
        let day = Date(timeIntervalSince1970: 1_797_600_000)
        var online = GameRecord(online: OnlineGame(id: "demo", opponentName: "anna_b"), playerSide: .white)
        online.startedAt = day
        online.moves = operaGame
        online.outcome = .win(.white, .checkmate)
        let loaded = recordings.flatMap { $0.games() }.map { GameRecord($0, importedAt: day) }
        return [
            GameRecord(startedAt: day, opponent: .maia(.small, elo: 1500), playerSide: .white, moves: Array(operaGame.prefix(12))),
            GameRecord(startedAt: day, opponent: .maia(.small, elo: 1100), playerSide: .white, moves: scholar, outcome: .win(.white, .checkmate)),
            online,
            GameRecord(startedAt: day, opponent: nil, playerSide: .white, names: PlayerNames(white: "Anna", black: "Ben"), moves: operaGame, outcome: .win(.white, .checkmate)),
        ] + loaded
    }

    static var records: [GameRecord] {
        let day = 86_400.0
        // Fester Tag, damit Screenshots vergleichbar bleiben.
        let base = Date(timeIntervalSince1970: 1_797_600_000)
        var records = [
            GameRecord(startedAt: base, opponent: .maia(.small, elo: 1500), playerSide: .black, moves: operaGame, outcome: .win(.white, .checkmate)),
            GameRecord(startedAt: base - 2 * day, opponent: .maia(.small, elo: 1100), playerSide: .white, moves: scholar, outcome: .win(.white, .checkmate)),
            GameRecord(startedAt: base - 20 * day, opponent: .stockfish(elo: 1600), playerSide: .white,
                       moves: Array(operaGame.prefix(18)), outcome: .win(.black, .resignation)),
        ]
        records[0].lichessURL = URL(string: "https://lichess.org")
        return records
    }
}

/// Verkauft ohne Geld und ohne Anmeldung.
private final class DemoAppStore: PackageStore {
    private struct Offline: Error {}
    private let isReachable: Bool
    private var isBought = false
    init(isReachable: Bool) { self.isReachable = isReachable }

    private func answer() async throws {
        try await Task.sleep(for: .seconds(0.5))
        if !isReachable { throw Offline() }
    }

    func price() async throws -> String {
        try await answer()
        return "0,00 €"
    }

    func isOwned() async -> Bool { isBought }

    func purchase() async throws -> PurchaseOutcome {
        try await answer()
        isBought = true
        return .bought
    }

    func restore() async throws { try await answer() }
    func changes() -> AsyncStream<Void> { AsyncStream { $0.finish() } }
}

/// Tests sollen auf dem Mac nicht laut sprechen.
private final class SilentSpeech: SpeechOutput {
    func speak(_ text: String) async { try? await Task.sleep(for: .milliseconds(60 * text.count)) }
    func stop() {}
    func rest() {}
}

/// Dass eine Datei fehlt, fiele sonst erst am Gerät auf.
private final class SilentSounds: SoundOutput {
    init() { for cue in SoundCue.allCases { assert(!SoundService.takes(of: cue).isEmpty, "Kein Klang für \(cue)") } }
    func play(_ cue: SoundCue) {}
}

/// Statt der Keychain, damit kein Demo-Lauf einen echten Zugang ändert.
private final class DemoSecrets: CoachSecretStore {
    private let secrets: Mutex<[CoachAccess: String]>
    init(_ secrets: [CoachAccess: String]) { self.secrets = Mutex(secrets) }
    func secret(for access: CoachAccess) -> String? { secrets.withLock { $0[access] } }
    func setSecret(_ secret: String?, for access: CoachAccess) throws { secrets.withLock { $0[access] = secret } }
}

private final class DemoSignIn: LichessCredentialStore {
    private var credentials: LichessCredentials?
    init(isSignedIn: Bool) {
        guard isSignedIn else { return }
        let token = LichessToken(accessToken: "demo", expiresAt: .distantFuture, scopes: [LichessOAuth.playScope])
        credentials = LichessCredentials(name: DemoLichess.userName, token: token)
    }
    func load() -> LichessCredentials? { credentials }
    func save(_ credentials: LichessCredentials?) throws { self.credentials = credentials }
}

/// Die Funktion hinter dem Einladungscode, soweit das Verbinden sie braucht. Gültig ist nur „springer“.
private struct DemoInvitations: HTTPClient {
    func send(_ request: URLRequest) async throws -> HTTPResponse {
        try await Task.sleep(for: .seconds(1))
        let isKnown = request.value(forHTTPHeaderField: "x-pilot-code") == "springer"
        return HTTPResponse(status: isKnown ? 400 : 401, body: Data(#"{"error":"\#(isKnown ? "aufgabe_unbekannt" : "code_ungueltig")"}"#.utf8))
    }
}

private struct DemoCoach: ChessCoach, ConversationWriter {
    var outage: CoachError?

    private func work() async throws {
        try await Task.sleep(for: .seconds(1))
        if let outage { throw outage }
    }

    func script(for situation: TalkSituation, from local: ConversationScript, playerElo: Int) async throws -> ConversationScript {
        try await work()
        var script = local
        if !situation.talk.isConcrete { script.explanation = CoachMessage(text: "Deine Figuren stehen sich jetzt gegenseitig im Weg.") }
        return script
    }

    func hints(for game: ChessGame, evaluation: PositionEvaluation, study: Study?, from local: HintScript, playerElo: Int) async throws -> HintScript {
        try await work()
        // So lang, wie das Modell schreibt, damit man auf den Bildern sieht, ob es passt.
        var script = local
        script.set.solution.text += " Dein Gegner muss darauf antworten, und du bestimmst, wie es weitergeht."
        script.objection?.text += " Sein König steht dann im Freien und findet so schnell keinen Schutz mehr."
        return script
    }

    func report(for game: ChessGame, review: GameReview, player: Side, playerElo: Int) async throws -> CoachReport {
        if let outage { throw outage }
        return LocalCoach.report(for: game, review: review, player: player)
    }

    func answer(_ question: CoachQuestion, on ply: Int, of review: GameReview, in game: ChessGame, player: Side, playerElo: Int) async throws -> CoachMessage {
        try await work()
        return switch question {
        case .warningSign:
            CoachMessage(text: "Dein König stand noch in der Mitte, und die Linien vor ihm waren offen. Frag dich in solchen Stellungen vor jedem Zug: Welches Schach kann mein Gegner als Nächstes geben?")
        case .opponentIdea:
            CoachMessage(text: "Dein Gegner will schnell alle Figuren ins Spiel bringen und deinen König in der Mitte angreifen. Achte deshalb auf die offenen Linien vor ihm.")
        case .keyPoint:
            CoachMessage(text: "Bring zuerst deinen König in Sicherheit. Dafür muss der Läufer neben ihm ins Spiel, dann ist der Weg für die Rochade frei.",
                         annotation: BoardAnnotation(marks: Square("e8").map { [.init(square: $0, tone: .neutral)] } ?? []))
        }
    }
}
#endif
