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

extension View {
    /// Brett ohne Farbe, solange es nicht verbunden ist. Der Rand lässt dem Schatten Platz, sonst schneidet `saturation` ihn ab.
    func coloured(_ isColoured: Bool) -> some View {
        padding(24).saturation(isColoured ? 1 : 0).padding(-24)
    }
}

/// Das leere Brett auf dem Tisch, im gewählten Aussehen. Jedes Design hat ein eigenes Bild aus `scripts/table-board.py`.
private struct TableSlab: View {
    /// Bildgröße in Feldern wie dort.
    private static let image = CGSize(width: 13, height: 8.6)

    @Environment(\.boardStyle) private var style

    var body: some View {
        Color.clear
            .aspectRatio(TableBoard.extent, contentMode: .fit)
            .overlay {
                style.table.resizable().interpolation(.high)
                    .aspectRatio(Self.image, contentMode: .fit)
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

/// Die stehenden Figuren und unter ihnen die Koordinaten, denn beides wechselt mit der Seite, von der man schaut.
/// Ein Zug gleitet wie auf dem flachen Brett.
private struct TablePieces: View {
    var placement: Placement
    var bottom: Side
    var lifted: LiftedPiece?
    /// Wie bei `BoardView`.
    var keepsPieces = false

    @State private var tracker = PieceTracker(.empty)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                TableCoordinates(bottom: bottom).zIndex(-100)
                ForEach(tracker.tokens) { token in
                    let finger = lifted?.square == token.square ? lifted?.point : nil
                    Image("table-" + token.piece.imageName).resizable().interpolation(.high)
                        .modifier(TablePlace(foot: finger.map { TableGeometry.place(of: $0) } ?? TableGeometry.place(of: token.square, bottom: bottom), isLifted: finger != nil))
                        // Erst geht die alte Figur, dann kommt die neue. Durchscheinend übereinander sähen sie nach einem Fehler aus.
                        .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.1)), removal: .opacity.animation(.easeIn(duration: 0.12))))
                }
            }
            .modifier(TableScale(cell: proxy.size.width / TableBoard.extent.width))
        }
        .aspectRatio(TableBoard.extent, contentMode: .fit)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            // Sie stehen schon da, wenn das Brett kommt.
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { tracker = PieceTracker(placement) }
        }
        .onChange(of: placement) { _, new in
            withAnimation(tracker.isJump(to: new) ? .page : reduceMotion ? nil : .snappy(duration: 0.22)) {
                tracker.update(to: new, keepsPieces: keepsPieces && !reduceMotion)
            }
        }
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
    private static let image = 3.6, footing = 0.5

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

    /// Schräg wirkt das Brett kleiner, deshalb ist es breiter. Die Höhe des flachen reicht dafür trotzdem.
    private static let tableWidth = 1.14

    @State private var lifted: LiftedPiece?
    /// Wer auf dem Tisch vorn sitzt. Wechselt erst, wenn die Figuren weg sind.
    @State private var seat: Side?
    @State private var isClearing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let bottom = isOnTable ? seat ?? board.bottom : board.bottom
        GeometryReader { proxy in
            let side = proxy.size.width, width = min(side * Self.tableWidth, maxTableWidth)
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
                TablePieces(placement: board.placement, bottom: bottom, lifted: lifted, keepsPieces: board.keepsPieces)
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
            guard isOnTable, seat != nil, old != new else { return seat = new }
            // Auf dem Tisch lassen sich Bilder nicht drehen. Von beiden Seiten sieht das Brett gleich aus, also gehen nur Figuren und Koordinaten und kommen andersherum wieder.
            withAnimation(.easeIn(duration: 0.12)) { isClearing = true } completion: {
                seat = new
                withAnimation(.easeOut(duration: 0.2)) { isClearing = false }
            }
        }
    }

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
