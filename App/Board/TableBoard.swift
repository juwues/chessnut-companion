import ChessDomain
import PlaySession
import SwiftUI

/// Das Brett, wie es auf dem Tisch steht: schräg von oben, mit stehenden Figuren. Zum Ansehen, gezogen wird auf `TurningBoard`.
/// Füllt die Breite, die es bekommt.
struct TableBoard: View {
    var placement: Placement
    var bottom: Side = .white
    var lastMove: ChessMove?
    /// Felder, deren LEDs leuchten.
    var lit: Set<Square> = []

    /// Größe in Feldern. Höher als das Brett, damit auch ein König auf der letzten Reihe ganz zu sehen ist.
    nonisolated static let extent = CGSize(width: 12.1, height: 9.6)
    /// Davon leer unter der vorderen Ecke des Bretts.
    nonisolated static let spareBelow = 0.79
    /// So breit im Verhältnis zum Bildschirm schließt es mit den Knöpfen ab.
    static let share = 0.915

    var body: some View {
        ZStack {
            TableSlab()
            Canvas { context, size in
                let cell = size.width / Self.extent.width
                let surface = context.onTable(size, cell: cell)
                BoardView.drawTrace(surface, of: lastMove, except: lit, cell: cell, bottom: bottom)
                for square in lit { BoardView.drawLED(surface, square.rect(cell: cell, bottom: bottom), cell) }
            }
            TablePieces(placement: placement, bottom: bottom)
        }
        .aspectRatio(Self.extent, contentMode: .fit)
    }
}

/// Das leere Brett auf dem Tisch, im gewählten Aussehen. Jedes Design hat ein eigenes Bild aus `scripts/table-board.py`.
private struct TableSlab: View {
    /// Bildgröße in Feldern wie dort.
    private static let image = CGSize(width: 13, height: 8.6)

    @Environment(\.boardStyle) private var style
    @Environment(\.passingLight) private var light

    var body: some View {
        Color.clear
            .aspectRatio(TableBoard.extent, contentMode: .fit)
            .overlay {
                style.table.resizable().interpolation(.high)
                    .aspectRatio(Self.image, contentMode: .fit)
                    .overlay {
                        // Dasselbe Bild heller, statt Weiß darüberzulegen: So bleiben im Licht Felder und Maserung zu sehen.
                        if let light, light.arrival.step == .light {
                            style.table.resizable().interpolation(.high).contrast(0.8).brightness(0.2).mask { LightOnBoard(light: light) }
                        }
                    }
                    .scaleEffect(Self.image.width / TableBoard.extent.width)
            }
            .shadow(color: .black.opacity(0.22), radius: 12, y: 6)
    }
}

extension GraphicsContext {
    /// Flach gezeichnet und in die Lage des Bretts gedreht, damit alles genau auf seinen Feldern liegt. Der Ursprung ist die hintere linke Ecke der Felder.
    fileprivate func onTable(_ size: CGSize, cell: CGFloat) -> GraphicsContext {
        var surface = self
        surface.translateBy(x: size.width / 2, y: size.height / 2)
        surface.scaleBy(x: 1, y: TableGeometry.flatness)
        surface.rotate(by: .radians(TableGeometry.turn))
        surface.translateBy(x: -4 * cell, y: -4 * cell)
        return surface
    }
}

/// Zeilen und Linien, wie auf den Rahmen gedruckt. Anders als auf dem flachen Brett stehen die Zahlen rechts:
/// Links verdecken die stehenden Figuren der Randlinie sie, rechts ist vorn.
struct TableCoordinates: View {
    var bottom: Side

    /// Schriftgröße in Feldern.
    nonisolated static let fontSize = 0.34

    /// Was wo steht, in Feldern ab der hinteren linken Ecke. Gilt auch für das Brett im Film.
    nonisolated static func marks(bottom: Side) -> [(text: String, place: CGPoint)] {
        // Mitte der oberen Fläche des Rahmens, seine Kante ist abgerundet.
        let rim = 8.23
        return (0..<8).flatMap { step in
            let index = bottom == .white ? step : 7 - step, middle = Double(step) + 0.5
            return [(text: String("abcdefgh".dropFirst(index).prefix(1)), place: CGPoint(x: middle, y: rim)), (text: "\(index + 1)", place: CGPoint(x: rim, y: 8 - middle))]
        }
    }

    @Environment(\.boardStyle) private var style

    var body: some View {
        let color = style.label
        Canvas { context, size in
            let cell = size.width / TableBoard.extent.width, surface = context.onTable(size, cell: cell)
            for (text, place) in Self.marks(bottom: bottom) {
                surface.draw(Text(text).font(.system(size: Self.fontSize * cell, weight: .semibold)).foregroundStyle(color.opacity(0.8)), at: CGPoint(x: place.x * cell, y: place.y * cell))
            }
        }
    }
}

/// Eine Figur, die gerade am Finger hängt.
struct LiftedPiece: Equatable {
    var square: Square
    /// In Feldern ab der linken oberen Ecke des flachen Bretts.
    var point: CGPoint
}

/// Ein geschlagener König, und was ihn gerade hervorhebt.
struct FallenKing: Equatable {
    var square: Square
    /// Er kippt oder liegt schon.
    var isDown: Bool
    /// Diese Figuren bleiben deutlich, während er fällt, die übrigen treten zurück.
    var spotlight: Set<Square>?
}

/// Die stehenden Figuren und unter ihnen die Koordinaten, denn beides wechselt mit der Seite, von der man schaut.
/// Ein Zug gleitet wie auf dem flachen Brett.
private struct TablePieces: View {
    var placement: Placement
    var bottom: Side
    var lifted: LiftedPiece?
    /// Wie bei `BoardView`.
    var keepsPieces = false
    var fallen: FallenKing?

    @State private var tracker = PieceTracker(.empty)
    @State private var exchange: Task<Void, Never>?
    @State private var isFallReady = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                TableCoordinates(bottom: bottom).zIndex(-100)
                ForEach(tracker.tokens) { token in
                    let finger = lifted?.square == token.square ? lifted?.point : nil
                    let isBack = fallen?.spotlight.map { !$0.contains(token.square) } ?? false
                    figure(token)
                        .modifier(TablePlace(foot: finger.map { TableGeometry.place(of: $0) } ?? TableGeometry.place(of: token.square, bottom: bottom), isLifted: finger != nil))
                        .modifier(OffBoard(token, at: TableGeometry.center(of: token.square, bottom: bottom), onTable: true))
                        .opacity(isBack ? 0.28 : 1)
                        .animation(.easeInOut(duration: 0.25), value: isBack)
                        // Erst geht die alte Figur, dann kommt die neue. Durchscheinend übereinander sähen sie nach einem Fehler aus.
                        .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.1)), removal: .opacity.animation(.easeIn(duration: 0.12))))
                }
            }
            .modifier(TableScale(cell: proxy.size.width / TableBoard.extent.width))
        }
        .aspectRatio(TableBoard.extent, contentMode: .fit)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: fallen?.square) {
            isFallReady = false
            // Wenn der letzte Zug steht und sich gerade nichts bewegt.
            guard fallen != nil, (try? await Task.sleep(for: .milliseconds(300))) != nil else { return }
            isFallReady = true
        }
        .onAppear {
            // Sie stehen schon da, wenn das Brett kommt.
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { tracker = PieceTracker(placement) }
        }
        .onChange(of: placement) { _, new in
            exchange?.cancel()
            exchange = keepsPieces && !reduceMotion ? $tracker.exchangePawn(to: new) : nil
            guard exchange == nil else { return }
            withAnimation(tracker.isJump(to: new) ? .page : reduceMotion ? nil : .snappy(duration: 0.22)) {
                tracker.update(to: new, keepsPieces: keepsPieces && !reduceMotion)
            }
        }
    }

    @ViewBuilder private func figure(_ token: PieceTracker.Token) -> some View {
        if token.piece.kind == .king {
            let isDoomed = fallen?.square == token.square, isFallen = isDoomed && fallen?.isDown == true
            TopplingKing(side: token.piece.side, goesRight: TableGeometry.fallsRight(token.square, bottom: bottom, placement: placement), isReady: isDoomed && isFallReady || isFallen, progress: isFallen ? 1 : 0)
                .animation(isFallen ? .linear(duration: TopplingKing.duration) : .page, value: isFallen)
        } else {
            Image("table-" + token.piece.imageName).resizable().interpolation(.high)
        }
    }
}

/// Der König kippt quer zum Blick um und federt einmal kurz nach. Die Bilder kommen aus `scripts/table-board.py --falls`,
/// zwischen zweien dreht sich das nähere ein wenig mit.
private struct TopplingKing: View, Animatable {
    var side: Side
    var goesRight: Bool
    /// Alle Bilder liegen bereit. Lüden sie erst im Fallen, stockte er.
    var isReady: Bool
    /// Gleichmäßig animiert, die Kurve steckt in `angle`.
    var progress: Double

    /// Mit dem Nachfedern.
    static let duration = GameEnding.fallLength.inSeconds + 0.4
    /// Bildgröße in Feldern, Grad von Bild zu Bild und im letzten, wie im Skript.
    private nonisolated static let image = 4.6, step = 10.0, count = 9, end = 94.0
    /// Wie in `BoardPose`.
    private static let hidden = 0.002

    @Environment(\.tableCell) private var cell

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let angle = angle, index = min(Self.count, max(0, Int((angle / Self.step).rounded())))
        let drawn = index == Self.count ? Self.end : Double(index) * Self.step, way = goesRight ? 1.0 : -1
        let name = "table-" + Piece(side, .king).imageName
        ZStack {
            Image(name).resizable().interpolation(.high)
                .rotationEffect(.degrees(way * angle), anchor: UnitPoint(x: 0.5 + way * 0.1, y: 0.5 + TablePlace.footing / TablePlace.image))
                .opacity(index == 0 ? 1 : Self.hidden)
            if isReady || progress > 0 {
                ForEach(1...Self.count, id: \.self) { number in
                    Image("\(name)-\(goesRight ? "right" : "left")-\(number)").resizable().interpolation(.high)
                        .rotationEffect(.degrees(way * (angle - drawn)))
                        .opacity(index == number ? 1 : Self.hidden)
                }
                .frame(width: Self.image * cell, height: Self.image * cell)
                // Dort steht der Fuß in der Mitte des Bilds.
                .offset(y: TablePlace.footing * cell)
            }
        }
    }

    /// Er lehnt sich kaum merklich zurück, kippt dann immer schneller und schlägt auf.
    private var angle: Double {
        let time = progress * Self.duration, fall = GameEnding.fallLength.inSeconds
        guard time < fall else {
            let rest = time - fall
            return Self.end - 5 * abs(sin(19 * rest)) * exp(-9 * rest)
        }
        let part = max(0, time / fall)
        return (part < 0.34 ? -5 * sin(part / 0.34 * .pi) : 0) + Self.end * pow(max(0, (part - 0.2) / 0.8), 2.6)
    }
}

extension Binding<PieceTracker> {
    /// Spielt eine Umwandlung als Tausch zweier Figuren. `nil`, wenn es keine ist. Wer vorher weiterzieht, bricht sie ab.
    @MainActor func exchangePawn(to placement: Placement, completion: @escaping () -> Void = {}) -> Task<Void, Never>? {
        var moved = wrappedValue
        guard moved.advancePawn(to: placement) else { return nil }
        withAnimation(.snappy(duration: 0.22)) { wrappedValue = moved }
        var still = Transaction()
        still.disablesAnimations = true
        return Task { [still] in
            guard (try? await Task.sleep(for: PieceExchange.start)) != nil else { return }
            withTransaction(still) { wrappedValue.exchange(to: placement) }
            withAnimation(.easeIn(duration: PieceExchange.leaving.inSeconds)) { wrappedValue.move(.leaves) }
            guard (try? await Task.sleep(for: PieceExchange.gap)) != nil else { return }
            withAnimation(.easeOut(duration: PieceExchange.arriving.inSeconds)) { wrappedValue.move(.arrives) }
            guard (try? await Task.sleep(for: PieceExchange.arriving)) != nil else { return }
            withTransaction(still) { wrappedValue.endExchange() }
            completion()
        }
    }
}

/// Bei einer Umwandlung geht der Bauer über den nahen Rand vom Brett, und die neue Figur kommt von dort an seine Stelle, etwas versetzt,
/// damit sie sich nicht begegnen. Erst jenseits des Rahmens wird sie durchsichtig, eine Hand nimmt sie ja nicht in Luft auf.
/// Kein Übergang: In einem solchen kam die Feldgröße aus der Umgebung nicht an, und die Figuren blendeten nur auf der Stelle.
struct OffBoard: ViewModifier, Animatable {
    /// Das Feld, in Feldern ab der linken oberen Ecke der Zeichnung.
    var place: CGPoint
    var exchange: PieceTracker.Exchange?
    var onTable: Bool
    private var distance: Double

    @Environment(\.tableCell) private var tableCell
    @Environment(\.boardSide) private var boardSide

    init(_ token: PieceTracker.Token, at place: CGPoint, onTable: Bool) {
        self.place = place
        self.onTable = onTable
        exchange = token.exchange
        distance = token.isAway ? 1 : 0
    }

    nonisolated var animatableData: Double {
        get { distance }
        set { distance = newValue }
    }

    func body(content: Content) -> some View {
        content.offset(offset).opacity(1 - min(1, max(0, (distance - 0.6) / 0.4)))
    }

    private var offset: CGSize {
        guard let exchange, distance > 0 else { return .zero }
        let x = (place.x < 4 ? -1.0 : 1) * (exchange == .leaves ? 0.9 : -0.5) * distance, y = (place.y < 4 ? -1.6 : 1.6) * distance
        guard onTable else { return CGSize(width: x * boardSide / 8, height: y * boardSide / 8) }
        let from = TableGeometry.place(of: place), to = TableGeometry.place(of: CGPoint(x: place.x + x, y: place.y + y))
        // Auf dem Tisch hebt man sie dabei an.
        return CGSize(width: (to.x - from.x) * tableCell, height: (to.y - from.y - 0.5 * sin(distance * .pi / 2)) * tableCell)
    }
}

extension EnvironmentValues {
    /// Breite eines Felds auf dem Tisch in diesem Moment, auch während das Brett wächst oder schrumpft.
    @Entry fileprivate var tableCell: CGFloat = 0
    /// Wie weit das Brett gerade auf dem Tisch liegt.
    @Entry fileprivate var boardPose = BoardPose()
}

/// Hält die Figuren beim Größenwechsel zusammen, wie `Resizing` auf dem flachen Brett.
private struct TableScale: ViewModifier, Animatable {
    var cell: CGFloat

    nonisolated var animatableData: CGFloat {
        get { cell }
        set { cell = newValue }
    }

    func body(content: Content) -> some View {
        content.environment(\.tableCell, cell).frame(width: TableBoard.extent.width * cell, height: TableBoard.extent.height * cell)
    }
}

/// Platz einer Figur auf dem Tisch. `foot` in Feldern von der Mitte des Bretts aus.
private struct TablePlace: ViewModifier, Animatable {
    var foot: CGPoint
    var isLifted: Bool

    /// Bildgröße in Feldern und der Fuß der Figur darin, wie in `scripts/table-board.py`.
    static let image = 3.6, footing = 0.5

    @Environment(\.tableCell) private var cell

    nonisolated var animatableData: CGPoint.AnimatableData {
        get { foot.animatableData }
        set { foot.animatableData = newValue }
    }

    func body(content: Content) -> some View {
        content
            .frame(width: Self.image * cell, height: Self.image * cell)
            .scaleEffect(isLifted ? 1.15 : 1, anchor: UnitPoint(x: 0.5, y: 0.5 + Self.footing / Self.image))
            .position(x: (TableBoard.extent.width / 2 + foot.x) * cell, y: (TableBoard.extent.height / 2 + foot.y - Self.footing) * cell)
            // Die vorderen Figuren verdecken die hinteren.
            .zIndex(isLifted ? 100 : foot.y)
    }
}

// MARK: - Vom Tisch zum Bildschirm

/// Was in welchem Moment der Drehung zu sehen ist. Beide Bretter sind dabei nie durchscheinend übereinander zu sehen: Erst gehen die
/// Figuren, dann dreht sich das leere Brett, und erst wenn die Felder aufeinanderliegen, wechselt das Bild.
private struct BoardPose: Equatable {
    /// 0 flach auf dem Bildschirm, 1 auf dem Tisch. Gleichmäßig animiert, die Kurven stecken in den Abschnitten.
    var progress = 0.0

    /// So gut wie unsichtbar. Bei 0 zeichnet SwiftUI eine Ebene erst, wenn sie auftaucht, und die Drehung bliebe dafür kurz stehen.
    private static let hidden = 0.002

    /// Wie weit das flache Brett sich hingelegt hat.
    var lying: Double { share(0.08, 0.72) }
    var flatPieces: Double { max(Self.hidden, 1 - share(0, 0.25)) }
    /// Verschwindet erst, wenn das Brett auf dem Tisch es ganz verdeckt.
    var flatBoard: Double { max(Self.hidden, 1 - share(0.94, 1)) }
    var table: Double { max(Self.hidden, share(0.7, 0.94)) }

    /// Wie weit der Abschnitt von `start` bis `end` ist, mit weichem Anfang und Ende.
    private func share(_ start: Double, _ end: Double) -> Double {
        let part = min(1, max(0, (progress - start) / (end - start)))
        return part * part * (3 - 2 * part)
    }
}

/// Das Brett der Partie. Auf dem Tisch steht es in 3D, zum Ziehen auf dem Bildschirm richtet es sich auf. Bedienen lässt es sich immer
/// gleich, denn unter den stehenden Figuren liegt dasselbe `BoardView` mit allem, was auf den Feldern zu sehen ist.
struct TurningBoard: View {
    var board: BoardView
    var isOnTable: Bool
    /// Mehr Platz ist seitlich nicht.
    var maxTableWidth = CGFloat.infinity
    var fallen: FallenKing?
    /// Gleich richtet es sich für eine neue Partie auf. Wechselt dabei die Seite, kommen die Figuren erst auf dem flachen Brett wieder.
    var risesSoon = false

    /// So lange danach, von der neuen Partie an gerechnet.
    static let rise = Duration.milliseconds(450)

    /// Schräg wirkt das Brett kleiner, deshalb ist es breiter. Die Höhe des flachen reicht dafür trotzdem.
    static func tableWidth(beside side: CGFloat, max limit: CGFloat) -> CGFloat { min(side * 1.14, limit) }

    @State private var lifted: LiftedPiece?
    /// Wer vorn sitzt, wenn das Brett sich nicht drehen kann oder soll. Wechselt erst, wenn die Figuren weg sind.
    @State private var seat: Side?
    @State private var isClearing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let bottom = swapsPieces ? seat ?? board.bottom : board.bottom
        GeometryReader { proxy in
            let side = proxy.size.width, width = Self.tableWidth(beside: side, max: maxTableWidth)
            // Jede Ebene meldet dieselbe Größe. Sonst zieht die breitere Tischansicht die anderen in die Länge, und Holz und Figuren passen nicht zusammen.
            ZStack {
                BoardSurface().clipShape(.rect(cornerRadius: 6)).boardFrame()
                    .turns(with: bottom, isAnimated: !isOnTable)
                    .modifier(LyingDown(tableWidth: width))
                    .modifier(Fading(part: \.flatBoard))
                    .allowsHitTesting(false)
                TableSlab().frame(width: width)
                    .frame(width: side, height: side)
                    .modifier(Fading(part: \.table)).allowsHitTesting(false)
                touchable(bottom)
                    .boardFrame(isVisible: false)
                    .turns(with: bottom, isAnimated: !isOnTable)
                    .modifier(LyingDown(tableWidth: width))
                    .opacity(isClearing ? 0 : 1)
                TablePieces(placement: board.placement, bottom: bottom, lifted: lifted, keepsPieces: board.keepsPieces, fallen: fallen)
                    .frame(width: width)
                    .frame(width: side, height: side)
                    .modifier(Fading(part: \.table))
                    .opacity(isClearing ? 0 : 1)
                // Der Pfeil liegt unter den Figuren. Damit keine sein Ziel ganz verdeckt, schimmert er durch sie hindurch.
                ZStack { AnnotationLayer(annotation: board.annotation, bottom: .white).id(board.annotation).transition(.opacity) }
                    .animation(.easeOut(duration: 0.2), value: board.annotation)
                    .boardFrame(isVisible: false)
                    .turns(with: bottom, isAnimated: !isOnTable)
                    .modifier(LyingDown(tableWidth: width))
                    .opacity(isClearing ? 0 : 0.4)
                    .modifier(Fading(part: \.table))
                    .allowsHitTesting(false)
            }
            .frame(width: side, height: side)
        }
        .aspectRatio(1, contentMode: .fit)
        // Nur die Drehung folgt dieser Kurve. Ändert sich zugleich die Größe, bewegt sie sich mit dem Bildschirm.
        // Mit „Bewegung reduzieren“ wechselt das Bild sofort, wie die ganze Seite. Blendete es noch aus, stünde es dabei schon in der neuen Größe da.
        .animation(reduceMotion ? nil : .turn) { $0.modifier(Posing(progress: isOnTable ? 1 : 0)) }
        .onChange(of: board.bottom, initial: true) { old, new in
            guard swapsPieces, seat != nil, old != new else { return seat = new }
            // Auf dem Tisch lassen sich Bilder nicht drehen, und mit „Bewegung reduzieren“ soll sich nichts drehen. Von beiden Seiten sieht das Brett gleich aus, also gehen nur Figuren und Koordinaten und kommen andersherum wieder.
            guard !risesSoon || !isOnTable else {
                withAnimation(.easeIn(duration: 0.12)) { isClearing = true }
                Task {
                    try? await Task.sleep(for: .milliseconds(150))
                    seat = new
                    // Dann ist vom Brett in 3D schon nichts mehr zu sehen, und die flachen Figuren sind noch nicht da.
                    try? await Task.sleep(for: Self.rise + .milliseconds(100))
                    isClearing = false
                }
                return
            }
            withAnimation(.easeIn(duration: 0.12)) { isClearing = true } completion: {
                seat = new
                withAnimation(.easeOut(duration: 0.2)) { isClearing = false }
            }
        }
    }

    private var swapsPieces: Bool { isOnTable || reduceMotion }

    private func touchable(_ bottom: Side) -> some View {
        var board = board
        board.bottom = bottom
        board.hasSurface = false
        board.isOnTable = isOnTable
        board.onLift = { lifted = $0 }
        return board
    }
}

/// Gibt den Moment der Drehung an alle Ebenen weiter, damit keine den anderen hinterherläuft.
private struct Posing: ViewModifier, Animatable {
    var progress: Double

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View { content.environment(\.boardPose, BoardPose(progress: progress)) }
}

private struct Fading: ViewModifier {
    var part: KeyPath<BoardPose, Double>
    @Environment(\.boardPose) private var pose

    func body(content: Content) -> some View { content.opacity(pose[keyPath: part]) }
}

/// Blendet die Figuren des flachen Bretts aus, solange es auf dem Tisch liegt.
struct OnlyOnFlatBoard: ViewModifier {
    @Environment(\.boardPose) private var pose

    func body(content: Content) -> some View { content.opacity(pose.flatPieces) }
}

/// Legt das flache Brett um seine Mitte auf den Tisch. Dort liegt jedes Feld genau auf dem gleichen Feld des Bildes darunter: Ohne Perspektive
/// genügt dafür Drehen, Stauchen und Vergrößern.
private struct LyingDown: ViewModifier {
    var tableWidth: CGFloat
    @Environment(\.boardPose) private var pose

    func body(content: Content) -> some View { content.modifier(Effect(tableWidth: tableWidth, lying: pose.lying)) }

    private struct Effect: GeometryEffect {
        /// Wächst mit, wenn sich zugleich die Seite umbaut. Sonst lägen die Felder unterwegs neben denen des Bilds darunter.
        var tableWidth: CGFloat
        var lying: Double

        var animatableData: CGFloat {
            get { tableWidth }
            set { tableWidth = newValue }
        }

        func effectValue(size: CGSize) -> ProjectionTransform {
            // Wie viel breiter ein Feld auf dem Tisch ist als eines auf dem flachen Brett.
            let ratio = tableWidth / TableBoard.extent.width / max(1, (size.width - 2 * BoardFrame.rim) / 8)
            let upright = Double.pi / 2, angle = TableGeometry.turn * lying
            // So breit wie das Brett mit seinen Ecken ist, wächst es gleichmäßig. Unterwegs ragt es so nie über den Bildschirm hinaus.
            let breadth = { (angle: Double) in cos(angle) + sin(angle) }
            let scale = (1 + (ratio * breadth(TableGeometry.turn) - 1) * lying) / breadth(angle)
            return ProjectionTransform(CGAffineTransform(translationX: -size.width / 2, y: -size.height / 2)
                .concatenating(CGAffineTransform(rotationAngle: angle))
                .concatenating(CGAffineTransform(scaleX: scale, y: scale * sin(upright + (TableGeometry.tilt - upright) * lying)))
                .concatenating(CGAffineTransform(translationX: size.width / 2, y: size.height / 2)))
        }
    }
}
