import ChessDomain
import Coach
import PlaySession
import SwiftUI

extension View {
    /// Rahmen, das Aussehen jedes Bretts in der App. Um ein kleines Brett wird er mit ihm schmaler.
    /// Unsichtbar hält er nur den Platz, für eine Ebene, die über dem Brett liegt.
    func boardFrame(rim: CGFloat = BoardFrame.rim, isVisible: Bool = true) -> some View {
        environment(\.boardRim, rim).padding(rim).background { if isVisible { BoardFrame(rim: rim) } }
            // Verschiebt sich das Brett, dann als Ganzes. Sonst stünde eine Figur, die unterwegs dazukommt, schon am Ziel.
            // Die Größe hält `Resizing` zusammen, sie gibt diese Gruppe nicht weiter.
            .geometryGroup()
    }
}

/// Was jemand gerade mit dem Brett tut.
enum BoardTouch { case none, chosen, dragged }

struct BoardFrame: View {
    /// Breit genug für die Koordinaten.
    nonisolated static let rim: CGFloat = 14

    var rim = BoardFrame.rim

    @Environment(\.boardAngle) private var angle
    @Environment(\.boardStyle) private var style

    /// Das Licht kommt immer von oben, auch wenn sich das Brett dreht.
    private func edge(_ y: Double) -> UnitPoint { UnitPoint(x: 0.5 + y * sin(angle.radians), y: 0.5 + y * cos(angle.radians)) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: rim + 8, style: .continuous)
        shape
            .fill(LinearGradient(colors: [Color(red: 0.36, green: 0.25, blue: 0.17), Color(red: 0.21, green: 0.14, blue: 0.10)], startPoint: edge(-0.5), endPoint: edge(0.5)))
            .strokeBorder(LinearGradient(colors: [.white.opacity(0.28), .clear], startPoint: edge(-0.5), endPoint: .center), lineWidth: 1)
            .shadow(color: .black.opacity(0.22), radius: 12, x: 6 * sin(angle.radians), y: 6 * cos(angle.radians))
            .overlay {
                if let texture = style.frameTexture {
                    texture.resizable().interpolation(.high).clipShape(shape)
                    shape
                        .fill(LinearGradient(colors: [.clear, .black.opacity(0.45)], startPoint: edge(-0.5), endPoint: edge(0.5)))
                        .strokeBorder(LinearGradient(colors: [.white.opacity(0.28), .clear], startPoint: edge(-0.5), endPoint: .center), lineWidth: 1)
                    // Die Spielfläche liegt eine Spur tiefer als der Rahmen.
                    RoundedRectangle(cornerRadius: 7).stroke(.black.opacity(0.35), lineWidth: 1.5).padding(rim - 0.5)
                }
            }
    }
}

/// Schachbrett: zeigt Stellung, LEDs des echten Bretts und Zeichnungen, nimmt Tippen und Ziehen an.
struct BoardView: View {
    var placement: Placement
    var bottom: Side = .white
    var lastMove: ChessMove?
    var checkedKing: Square?
    var lit: Set<Square> = []
    var annotation: BoardAnnotation = .none
    /// Es ist immer dasselbe Brett: Für die nächste Partie gehen die Figuren darauf zurück auf ihre Plätze. Sonst blendet eine andere Stellung über.
    var keepsPieces = false
    /// Legale Züge ab einem Feld. Leer heißt: hier darf nichts bewegt werden.
    var legalMoves: (Square) -> [ChessMove] = { _ in [] }
    var onMove: ((Square, Square) -> Void)?
    /// Jemand wollte eine Figur auf ein Feld ziehen, das ihr verwehrt ist, oder hat eine angefasst, die gar nicht ziehen darf.
    var onRefused: (Square, Square?) -> Void = { _, _ in }
    /// Die Figuren stehen nach einem Wechsel der Stellung auf ihren Plätzen.
    var onSettled: () -> Void = {}
    /// Zwei sitzen sich gegenüber: Die Figuren der anderen Seite stehen für sie richtig herum, wie auf einem echten Brett zwischen euch.
    var facesBoth = false
    /// Jemand wählt oder zieht gerade eine Figur.
    var onTouch: (BoardTouch) -> Void = { _ in }

    // Für `TurningBoard`, das Holz und stehende Figuren selbst zeigt.
    var hasSurface = true
    /// Darüber stehen Figuren in 3D. Dann zählt, welche davon man berührt.
    var isOnTable = false
    var onLift: (LiftedPiece?) -> Void = { _ in }

    /// Das Brett sieht hell und dunkel gleich aus, daher keine der anpassbaren Farben.
    private static let checkRed = Color(red: 0xD9 / 255, green: 0x63 / 255, blue: 0x4F / 255)

    @Environment(\.boardStyle) private var style
    @State private var tracker = PieceTracker(.empty)
    @State private var exchange: Task<Void, Never>?
    @State private var selected: Square?
    @State private var drag: Drag?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isBoardOnPage) private var isOnPage
    @Environment(\.isBoardTurned) private var isTurned

    private static let space = "brett"

    private struct Drag { var id: Int, from: Square, location: CGPoint }

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height), cell = side / 8
            ZStack(alignment: .topLeading) {
                Coordinates(bottom: bottom).modifier(OnlyOnFlatBoard()).modifier(Resizing(side: side))
                layers(cell).modifier(Resizing(side: side))
                fields(cell)
            }
            .frame(width: side, height: side, alignment: .topLeading)
            .contentShape(Path(touchArea(side)))
            .coordinateSpace(.named(Self.space))
            .gesture(touch(cell), isEnabled: onMove != nil && !isOnPage)
            .gesture(SpatialTapGesture().onEnded { if let target = touchedSquare(at: $0.location, cell) { tap(target) } }, isEnabled: onMove != nil && isOnPage)
        }
        .aspectRatio(1, contentMode: .fit)
        .onAppear {
            // Das Brett kommt fertig aufgestellt mit seiner Seite, die Figuren blenden nicht erst ein.
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { tracker = PieceTracker(placement) }
        }
        .onChange(of: placement) { _, new in
            exchange?.cancel()
            exchange = keepsPieces && !reduceMotion ? $tracker.exchangePawn(to: new, completion: onSettled) : nil
            if let selected, legalMoves(selected).isEmpty { self.selected = nil }
            guard exchange == nil else { return }
            // Ein Zug gleitet, eine ganz andere Stellung blendet über.
            let isJump = tracker.isJump(to: new)
            withAnimation(isJump ? .page : reduceMotion ? nil : .snappy(duration: 0.22)) {
                tracker.update(to: new, keepsPieces: keepsPieces && !reduceMotion)
            } completion: { onSettled() }
        }
        .onChange(of: drag != nil ? .dragged : selected != nil ? .chosen : BoardTouch.none) { onTouch($1) }
    }

    // MARK: - Ebenen

    /// Welche Seite in den eigenen Koordinaten unten liegt.
    private var base: Side { isTurned ? .white : bottom }

    /// Alles Sichtbare. Die Größe kommt aus `boardSide`, `cell` zählt nur für den Finger.
    private func layers(_ cell: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            ground.modifier(BoardLayer())
            // Blendet mit den Figuren, sonst wäre der nächste Zug markiert, bevor die Stellung wechselt.
            // Die Animation hängt am festen Stapel: Mit `.id` entsteht der Inhalt neu und kennt selbst keinen Wechsel.
            ZStack(alignment: .topLeading) { trace.modifier(BoardLayer()).id(lastMove).transition(.opacity) }
                .animation(.page, value: lastMove)
                .zIndex(0.5)
            pieces(cell)
            ZStack(alignment: .topLeading) { AnnotationLayer(annotation: annotation, bottom: base).modifier(BoardLayer()).id(annotation).transition(.opacity) }
                .animation(.easeOut(duration: 0.2), value: annotation)
                .allowsHitTesting(false)
                .zIndex(3)
        }
    }

    private var ground: some View {
        let targets = selected.map { legalMoves($0).map(\.to) } ?? []
        return Canvas { context, size in
            let cell = size.width / 8
            for square in Square.allCases {
                let rect = self.rect(square, cell)
                if square == selected {
                    context.fill(Path(rect), with: .color(style.selection))
                    // Auf Nussbaum ist das Grün so hell wie das Holz. Die Kante erkennt auch, wer die Farben nicht unterscheidet.
                    if style != .green { context.stroke(Path(rect.insetBy(dx: 1, dy: 1)), with: .color(.white.opacity(0.85)), lineWidth: 2) }
                }
                if square == checkedKing {
                    context.fill(Path(rect), with: .radialGradient(Gradient(colors: [Self.checkRed, Self.checkRed.opacity(0)]),
                                                                  center: rect.center, startRadius: cell * 0.1, endRadius: cell * 0.68))
                }
                if lit.contains(square) { Self.drawLED(context, rect, cell) }
            }
            for target in targets {
                let rect = self.rect(target, cell)
                let shape = placement[target] == nil
                    ? Path(ellipseIn: rect.insetBy(dx: cell * 0.35, dy: cell * 0.35))
                    : Path(ellipseIn: rect.insetBy(dx: cell * 0.05, dy: cell * 0.05)).strokedPath(.init(lineWidth: cell * 0.08))
                // Heller gingen sie auf Marmor und in der Maserung unter, besonders schräg in 3D.
                context.fill(shape, with: .color(.black.opacity(0.4)))
            }
        }
        .background { if hasSurface { BoardSurface() } }
        .accessibilityHidden(true)
    }

    /// Start und Ziel des letzten Zugs. Leuchtet dort eine LED, genügt sie.
    private var trace: some View {
        Canvas { context, size in
            Self.drawTrace(context, of: lastMove, except: lit, cell: size.width / 8, bottom: base)
        }
        .accessibilityHidden(true)
    }

    static func drawTrace(_ context: GraphicsContext, of move: ChessMove?, except lit: Set<Square>, cell: CGFloat, bottom: Side) {
        for square in [move?.from, move?.to].compactMap({ $0 }) where !lit.contains(square) {
            context.fill(Path(square.rect(cell: cell, bottom: bottom)), with: .color(Color(red: 0.96, green: 0.84, blue: 0.36).opacity(0.42)))
        }
    }

    /// Bernstein der LEDs, in der Mitte heller.
    static let led = Color(red: 1, green: 0.70, blue: 0.24), ledCore = Color(red: 1, green: 0.88, blue: 0.62)

    /// Wie die LED unter dem Feld: heller Kern, warmer Schein bis an den Rand.
    static func drawLED(_ context: GraphicsContext, _ rect: CGRect, _ cell: CGFloat) {
        context.fill(Path(rect), with: .radialGradient(
            Gradient(stops: [.init(color: ledCore, location: 0), .init(color: led, location: 0.45), .init(color: led.opacity(0.35), location: 1)]),
            center: rect.center, startRadius: 0, endRadius: cell * 0.66))
        context.stroke(Path(roundedRect: rect.insetBy(dx: 1.25, dy: 1.25), cornerRadius: 3), with: .color(led), lineWidth: 2.5)
    }

    private func pieces(_ cell: CGFloat) -> some View {
        ForEach(tracker.tokens) { token in
            let isDragged = drag?.id == token.id
            let finger = isDragged ? drag?.location : nil
            Image(token.piece.imageName)
                .resizable()
                .scaleEffect(isDragged ? 1.35 : 1)
                .modifier(Upright(isFixed: facesBoth, isFar: token.piece.side != base))
                .modifier(OnlyOnFlatBoard())
                .modifier(PiecePlace(center: finger.map { CGPoint(x: $0.x / cell, y: $0.y / cell) } ?? rect(token.square, 1).center))
                .modifier(OffBoard(token, at: rect(token.square, 1).center, onTable: false))
                // Über dem Grund: Verschwindende Figuren rutschen sonst darunter und sind sofort weg, statt auszublenden.
                .zIndex(isDragged || token.exchange != nil ? 2 : 1)
                .transition(.opacity)
        }
        .accessibilityHidden(true)
    }

    /// Unsichtbare Felder für VoiceOver und, wenn das Brett mit der Seite rollt, zum Anfassen der Figuren.
    private func fields(_ cell: CGFloat) -> some View {
        ForEach(Square.allCases, id: \.self) { square in
            Color.clear
                .frame(width: cell, height: cell)
                .contentShape(Rectangle())
                // Nur wer eine eigene Figur anfasst, zieht sie. Überall sonst rollt die Seite.
                .highPriorityGesture(touch(cell, minimumDistance: 6), isEnabled: isOnPage && onMove != nil)
                .allowsHitTesting(isOnPage && canMove(square))
                .position(rect(square, cell).center)
                .accessibilityElement()
                .accessibilityLabel(label(square))
                .accessibilityIdentifier("feld-\(square)")
                .accessibilityAddTraits(selected == square ? [.isButton, .isSelected] : .isButton)
                .accessibilityAction { tap(square) }
        }
    }

    private func label(_ square: Square) -> String {
        var text = "\(square), \(placement[square]?.germanName ?? "leer")"
        if lit.contains(square) { text += ", leuchtet" }
        return text
    }

    // MARK: - Eingabe

    private func canMove(_ square: Square) -> Bool { onMove != nil && placement[square] != nil && !legalMoves(square).isEmpty }

    private func touch(_ cell: CGFloat, minimumDistance: CGFloat = 0) -> some Gesture {
        DragGesture(minimumDistance: minimumDistance, coordinateSpace: .named(Self.space))
            .onChanged { value in
                if let drag { return hold(Drag(id: drag.id, from: drag.from, location: value.location), cell) }
                guard let from = touchedSquare(at: value.startLocation, cell), !legalMoves(from).isEmpty,
                      let token = tracker.tokens.first(where: { $0.square == from }),
                      hypot(value.translation.width, value.translation.height) > 6 else { return }
                selected = from
                hold(Drag(id: token.id, from: from, location: value.location), cell)
            }
            .onEnded { value in
                if let drag {
                    hold(nil, cell)
                    if let target = square(at: value.location, cell), target != drag.from { finish(drag.from, target) }
                } else if let from = touchedSquare(at: value.startLocation, cell), let field = square(at: value.location, cell), from != field,
                          hypot(value.translation.width, value.translation.height) > 6, placement[from] != nil, legalMoves(from).isEmpty {
                    // Eine Figur, die festhängt, lässt sich nicht mitnehmen. Gemeint war trotzdem der Zug.
                    onRefused(from, field)
                } else if let target = touchedSquare(at: value.location, cell) {
                    tap(target)
                }
            }
    }

    /// Auf dem Tisch ragen die Köpfe der hintersten Figuren über das Brett hinaus.
    private func touchArea(_ side: CGFloat) -> CGRect {
        let beyond = isOnTable ? side * 0.19 : 0
        return CGRect(x: 0, y: base == bottom ? -beyond : 0, width: side, height: side + beyond)
    }

    private func hold(_ new: Drag?, _ cell: CGFloat) {
        drag = new
        if isOnTable || new == nil { onLift(new.map { LiftedPiece(square: $0.from, point: onScreen($0.location, cell)) }) }
    }

    private func tap(_ square: Square) {
        guard onMove != nil else { return }
        if let from = selected, from != square, legalMoves(from).contains(where: { $0.to == square }) {
            finish(from, square)
        } else {
            if let from = selected, from != square { onRefused(from, square) }
            if placement[square] != nil, legalMoves(square).isEmpty { onRefused(square, nil) }
            selected = selected == square || legalMoves(square).isEmpty ? nil : square
        }
    }

    private func finish(_ from: Square, _ to: Square) {
        guard legalMoves(from).contains(where: { $0.to == to }) else { return onRefused(from, to) }
        selected = nil
        onMove?(from, to)
    }

    private func rect(_ square: Square, _ cell: CGFloat) -> CGRect { square.rect(cell: cell, bottom: base) }

    /// In Feldern, so wie das Brett auf dem Bildschirm liegt. Gedreht rechnet es selbst noch mit Weiß unten.
    private func onScreen(_ point: CGPoint, _ cell: CGFloat) -> CGPoint {
        let point = CGPoint(x: point.x / cell, y: point.y / cell)
        return base == bottom ? point : CGPoint(x: 8 - point.x, y: 8 - point.y)
    }

    /// Was der Finger meint: das Feld, auf dem Tisch auch die Figur, die davor in die Höhe ragt.
    private func touchedSquare(at point: CGPoint, _ cell: CGFloat) -> Square? {
        guard isOnTable else { return square(at: point, cell) }
        let targets = selected.map { legalMoves($0).map(\.to) } ?? []
        let pieces = placement.pieces.map(\.square).filter { targets.contains($0) || !legalMoves($0).isEmpty }
        return TableGeometry.square(at: onScreen(point, cell), bottom: bottom, placement: placement, pieces: Set(pieces))
    }

    private func square(at point: CGPoint, _ cell: CGFloat) -> Square? {
        guard point.x >= 0, point.y >= 0 else { return nil }
        let column = Int(point.x / cell), row = Int(point.y / cell)
        guard column < 8, row < 8 else { return nil }
        return base == .white ? Square(file: column, rank: 7 - row) : Square(file: 7 - column, rank: row)
    }
}

extension EnvironmentValues {
    /// Das Brett liegt auf einer Seite, die rollt. Wischen über leere Felder und fremde Figuren gehört dann ihr.
    @Entry var isBoardOnPage = false
    /// Größe, die das Brett in diesem Moment hat, auch mitten in der Bewegung.
    @Entry var boardSide: CGFloat = 0
    /// Breite des Rahmens, 0 ohne.
    @Entry fileprivate var boardRim: CGFloat = 0
    /// Das Brett dreht sich als Ganzes, siehe `turns(with:)`. Darin liegt Weiß immer unten.
    @Entry fileprivate var isBoardTurned = false
    /// Wie weit es gerade gedreht ist.
    @Entry fileprivate var boardAngle = Angle.zero
}

/// Hält alle Ebenen zusammen, während das Brett wächst oder schrumpft. SwiftUI bewegt sonst jede für sich zur neuen Größe,
/// und was unterwegs dazukommt, säße gleich am Ziel, neben seinem Feld.
/// Über die Umgebung, weil nur sie auch Figuren und Pfeile erreicht, die gerade ausblenden. Deren Werte ändern sich sonst nicht mehr.
private struct Resizing: ViewModifier, Animatable {
    var side: CGFloat

    nonisolated var animatableData: CGFloat {
        get { side }
        set { side = newValue }
    }

    func body(content: Content) -> some View {
        content
            .environment(\.boardSide, side)
            // Ohne Zuschnitt: Die Koordinaten liegen außerhalb im Rahmen, und bei einer Umwandlung gehen und kommen Figuren über ihn hinweg.
            .frame(width: side, height: side, alignment: .topLeading)
    }
}

extension View {
    /// Dreht das Brett samt Rahmen auf die andere Seite, wie auf dem Tisch. Die Figuren bleiben dabei aufrecht.
    func turns(with bottom: Side, isAnimated: Bool = true) -> some View { modifier(TurnsWithSide(bottom: bottom, isAnimated: isAnimated)) }
}

private struct TurnsWithSide: ViewModifier {
    var bottom: Side
    var isAnimated: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let degrees: Double = bottom == .white ? 0 : 180
        content
            .environment(\.isBoardTurned, true)
            .modifier(BoardAngle(degrees: degrees))
            .modifier(TurnEffect(degrees: degrees))
            .animation(reduceMotion || !isAnimated ? nil : .turnOver, value: bottom)
    }
}

/// Der Winkel geht über die Umgebung weiter, damit Figuren, Licht und Schatten in jedem Moment aufrecht bleiben.
private struct BoardAngle: ViewModifier, Animatable {
    var degrees: Double

    nonisolated var animatableData: Double {
        get { degrees }
        set { degrees = newValue }
    }

    func body(content: Content) -> some View { content.environment(\.boardAngle, .degrees(degrees)) }
}

/// Neben `BoardAngle` statt darin: Eine Drehung in dessen Inhalt liefe dem Winkel der Figuren hinterher.
private struct TurnEffect: GeometryEffect {
    var degrees: Double

    var animatableData: Double {
        get { degrees }
        set { degrees = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        // Übereck wäre es breiter als der Bildschirm. Zwischen 45 und 135 Grad bleibt es klein, sonst pumpte es.
        let angle = Angle.degrees(degrees).radians, tilt = Angle.degrees(min(degrees, 180 - degrees, 45)).radians
        let scale = 1 / (cos(tilt) + sin(tilt))
        return ProjectionTransform(CGAffineTransform(translationX: size.width / 2, y: size.height / 2)
            .rotated(by: angle).scaledBy(x: scale, y: scale).translatedBy(x: -size.width / 2, y: -size.height / 2))
    }
}

/// Hält eine Figur aufrecht, während sich das Brett unter ihr dreht. Fest steht sie wie auf dem Tisch und dreht sich mit ihm.
private struct Upright: ViewModifier {
    var isFixed: Bool
    /// Ihre Seite liegt in den eigenen Koordinaten des Bretts oben.
    var isFar: Bool
    @Environment(\.boardAngle) private var angle

    // Rückwärts wie `-angle`, sonst drehte sie sich beim Umschalten einmal um sich selbst.
    func body(content: Content) -> some View { content.rotationEffect(isFixed ? .degrees(isFar ? -180 : 0) : -angle) }
}

/// Zeilen und Linien im Rahmen, wie auf einem echten Brett. Auf den Feldern lägen sie unter den Figuren.
private struct Coordinates: View {
    var bottom: Side

    @Environment(\.boardSide) private var side
    @Environment(\.boardRim) private var rim
    @Environment(\.boardAngle) private var angle
    @Environment(\.isBoardTurned) private var isTurned
    @Environment(\.boardStyle) private var style

    var body: some View {
        // Um ein kleines Brett ist der Rahmen zu schmal, dort sucht auch niemand ein Feld.
        if rim >= BoardFrame.rim {
            // Dreht sich das Brett, fahren sie mit und wechseln auf halbem Weg die Seite. Dann sind sie gerade nicht zu sehen.
            let isOver = cos(angle.radians) < 0, bottom = isTurned ? isOver ? Side.black : .white : bottom, angle = angle, color = style.label
            Canvas { context, size in
                func draw(_ text: String, at point: CGPoint) {
                    var context = context
                    context.translateBy(x: isOver ? size.width - point.x : point.x, y: isOver ? size.height - point.y : point.y)
                    context.rotate(by: -angle)
                    context.draw(Self.label(text, color), at: .zero)
                }
                for step in 0..<8 {
                    let index = bottom == .white ? step : 7 - step, middle = rim + (CGFloat(step) + 0.5) * side / 8
                    draw(String("abcdefgh".dropFirst(index).prefix(1)), at: CGPoint(x: middle, y: side + rim * 1.5))
                    draw("\(index + 1)", at: CGPoint(x: rim / 2, y: side + 2 * rim - middle))
                }
            }
            .frame(width: side + 2 * rim, height: side + 2 * rim)
            .position(x: side / 2, y: side / 2)
            .opacity(abs(cos(angle.radians)))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private nonisolated static func label(_ text: String, _ color: Color) -> Text {
        Text(text).font(.system(size: 9, weight: .semibold)).foregroundStyle(color.opacity(0.8))
    }
}

/// Ebene, die das ganze Brett bedeckt.
private struct BoardLayer: ViewModifier {
    @Environment(\.boardSide) private var side

    // Mit fester Mitte: Eine ausblendende Ebene richtet niemand mehr aus, sie verrutschte sonst, sobald sich ihre Größe ändert.
    func body(content: Content) -> some View { content.frame(width: side, height: side).clipShape(.rect(cornerRadius: 6)).position(x: side / 2, y: side / 2) }
}

/// Platz einer Figur, gemessen in Feldern. So gleitet sie über das Brett, auch während es seine Größe ändert.
private struct PiecePlace: ViewModifier, Animatable {
    var center: CGPoint

    @Environment(\.boardSide) private var side

    nonisolated var animatableData: CGPoint.AnimatableData {
        get { center.animatableData }
        set { center.animatableData = newValue }
    }

    func body(content: Content) -> some View {
        content.frame(width: side / 8, height: side / 8).position(x: center.x * side / 8, y: center.y * side / 8)
    }
}

extension Square {
    func rect(cell: CGFloat, bottom: Side) -> CGRect {
        let column = bottom == .white ? file : 7 - file, row = bottom == .white ? 7 - rank : rank
        return CGRect(x: CGFloat(column) * cell, y: CGFloat(row) * cell, width: cell, height: cell)
    }
}

extension CGRect {
    var center: CGPoint { CGPoint(x: midX, y: midY) }
}
