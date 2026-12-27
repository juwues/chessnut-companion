import SwiftUI

/// Gesichtsausdruck des Coachs in Zahlen, in den Einheiten der Zeichnung. So geht eine Miene in die andere über,
/// statt dass zwei Bilder überblenden und das Gesicht dazwischen doppelt zu sehen ist.
struct CoachFace: Equatable, Sendable {
    /// Kubische Kurve mit zwei Kontrollpunkten.
    struct Curve: Equatable, Sendable {
        var start, first, second, end: CGPoint

        init(_ start: CGPoint, _ first: CGPoint, _ second: CGPoint, _ end: CGPoint) {
            (self.start, self.first, self.second, self.end) = (start, first, second, end)
        }
    }

    /// Wohin die Ohrspitze gegenüber der ruhigen Haltung zeigt: gespitzt nach oben, angelegt nach hinten.
    var ear: CGPoint
    var eyeLeft, eyeRight: CGPoint
    /// Rückt die Kontrollpunkte beider Lider zur Mitte.
    var lidInset: CGFloat
    /// Wölbung der Lider. Beide gleich heißt: Das Auge ist zu.
    var upperLid, lowerLid: CGFloat
    var pupil: CGPoint
    var brow: Curve
    var browOpacity: CGFloat
    /// Oberlippe von links nach rechts, die Unterlippe führt über ihre zwei Kontrollpunkte zurück.
    var mouth: Curve
    var lowerLipRight, lowerLipLeft: CGPoint
    var mouthWidth: CGFloat
}

extension CoachFace {
    static let calm = CoachFace(
        ear: .zero,
        eyeLeft: CGPoint(x: 53, y: 36), eyeRight: CGPoint(x: 69, y: 36), lidInset: 0, upperLid: -10.7, lowerLid: 10.7,
        pupil: CGPoint(x: 63.5, y: 36.5),
        brow: Curve(CGPoint(x: 56, y: 27), CGPoint(x: 60, y: 25.5), CGPoint(x: 64, y: 25.5), CGPoint(x: 67, y: 27)), browOpacity: 0,
        mouth: Curve(CGPoint(x: 70, y: 57), CGPoint(x: 75, y: 58.5), CGPoint(x: 79, y: 57.5), CGPoint(x: 82, y: 55.5)),
        lowerLipRight: CGPoint(x: 79, y: 57.5), lowerLipLeft: CGPoint(x: 75, y: 58.5), mouthWidth: 3)

    static let thinking = CoachFace(
        ear: CGPoint(x: -2, y: 1),
        eyeLeft: CGPoint(x: 53, y: 37), eyeRight: CGPoint(x: 69, y: 37), lidInset: 0, upperLid: -10.7, lowerLid: 10.7,
        pupil: CGPoint(x: 63.5, y: 34),
        brow: Curve(CGPoint(x: 57, y: 25.5), CGPoint(x: 61, y: 23), CGPoint(x: 66, y: 23.5), CGPoint(x: 69, y: 26.5)), browOpacity: 1,
        mouth: Curve(CGPoint(x: 74, y: 57), CGPoint(x: 76, y: 56.7), CGPoint(x: 79, y: 56.3), CGPoint(x: 81, y: 56)),
        lowerLipRight: CGPoint(x: 79, y: 56.3), lowerLipLeft: CGPoint(x: 76, y: 56.7), mouthWidth: 3)

    static let pleased = CoachFace(
        ear: CGPoint(x: 2, y: -3),
        eyeLeft: CGPoint(x: 54, y: 37), eyeRight: CGPoint(x: 68, y: 37), lidInset: 2, upperLid: -6.5, lowerLid: -6.5,
        pupil: CGPoint(x: 63.5, y: 34),
        brow: Curve(CGPoint(x: 56, y: 25), CGPoint(x: 60, y: 23), CGPoint(x: 64, y: 23), CGPoint(x: 67, y: 25)), browOpacity: 0,
        mouth: Curve(CGPoint(x: 69, y: 55), CGPoint(x: 73, y: 57), CGPoint(x: 79, y: 56.5), CGPoint(x: 83, y: 54.5)),
        lowerLipRight: CGPoint(x: 82, y: 61), lowerLipLeft: CGPoint(x: 73, y: 62.5), mouthWidth: 2.4)

    static let concerned = CoachFace(
        ear: CGPoint(x: -6, y: 2.5),
        eyeLeft: CGPoint(x: 53, y: 37), eyeRight: CGPoint(x: 69, y: 37), lidInset: 0, upperLid: -10.7, lowerLid: 10.7,
        pupil: CGPoint(x: 63.5, y: 38.5),
        brow: Curve(CGPoint(x: 53, y: 27.5), CGPoint(x: 57, y: 26.5), CGPoint(x: 62, y: 24), CGPoint(x: 65, y: 21.5)), browOpacity: 1,
        mouth: Curve(CGPoint(x: 71, y: 58.5), CGPoint(x: 74, y: 55.8), CGPoint(x: 78, y: 55.5), CGPoint(x: 82, y: 57)),
        lowerLipRight: CGPoint(x: 78, y: 55.5), lowerLipLeft: CGPoint(x: 74, y: 55.8), mouthWidth: 3)

    /// Dieselbe Miene mit gesenkten Lidern.
    var blinking: CoachFace {
        var face = self
        face.eyeLeft.y += 1
        face.eyeRight.y += 1
        (face.lidInset, face.upperLid, face.lowerLid) = (1, 2, 2)
        return face
    }

    func looking(to pupil: CGPoint) -> CoachFace {
        var face = self
        face.pupil = pupil
        return face
    }
}

extension CoachFace: VectorArithmetic {
    static let zero = CoachFace.calm.map { _ in 0 }

    static func + (lhs: CoachFace, rhs: CoachFace) -> CoachFace { lhs.combined(with: rhs, +) }
    static func - (lhs: CoachFace, rhs: CoachFace) -> CoachFace { lhs.combined(with: rhs, -) }

    mutating func scale(by factor: Double) { self = map { $0 * factor } }

    var magnitudeSquared: Double {
        var sum = 0.0
        _ = map { sum += $0 * $0; return $0 }
        return sum
    }

    private func map(_ transform: (CGFloat) -> CGFloat) -> CoachFace { combined(with: self) { value, _ in transform(value) } }

    private func combined(with other: CoachFace, _ join: (CGFloat, CGFloat) -> CGFloat) -> CoachFace {
        func point(_ path: KeyPath<CoachFace, CGPoint>) -> CGPoint { Self.join(self[keyPath: path], other[keyPath: path], join) }
        func curve(_ path: KeyPath<CoachFace, Curve>) -> Curve {
            let (own, others) = (self[keyPath: path], other[keyPath: path])
            return Curve(Self.join(own.start, others.start, join), Self.join(own.first, others.first, join),
                         Self.join(own.second, others.second, join), Self.join(own.end, others.end, join))
        }
        return CoachFace(
            ear: point(\.ear), eyeLeft: point(\.eyeLeft), eyeRight: point(\.eyeRight),
            lidInset: join(lidInset, other.lidInset), upperLid: join(upperLid, other.upperLid), lowerLid: join(lowerLid, other.lowerLid),
            pupil: point(\.pupil), brow: curve(\.brow), browOpacity: join(browOpacity, other.browOpacity),
            mouth: curve(\.mouth), lowerLipRight: point(\.lowerLipRight), lowerLipLeft: point(\.lowerLipLeft),
            mouthWidth: join(mouthWidth, other.mouthWidth))
    }

    private static func join(_ lhs: CGPoint, _ rhs: CGPoint, _ join: (CGFloat, CGFloat) -> CGFloat) -> CGPoint {
        CGPoint(x: join(lhs.x, rhs.x), y: join(lhs.y, rhs.y))
    }
}

/// Der Springer auf seinem runden Grund. Unten schneidet der Kreis ihn ab, oben ragt nur das Ohr heraus.
struct CoachDrawing: View, Animatable {
    var face: CoachFace

    nonisolated var animatableData: CoachFace {
        get { face }
        set { face = newValue }
    }

    /// Der Kreis in den Einheiten der Zeichnung.
    private static let circle = CGRect(x: 3, y: 11.5, width: 97, height: 97)
    /// Platz über dem Kreis für das Ohr, als Anteil am Durchmesser. Zählt nicht zur Größe der Figur.
    private static let headroom: CGFloat = 0.2

    // Auf eigenem Grund sieht die Figur hell und dunkel gleich aus.
    private static let ground = Color(red: 0xE2 / 255, green: 0xC7 / 255, blue: 0x9A / 255)
    private static let line = Color(red: 0x1C / 255, green: 0x1B / 255, blue: 0x19 / 255)
    private static let cream = Color(red: 0xF7 / 255, green: 0xEF / 255, blue: 0xDC / 255)
    private static let mane = Color(red: 0x5F / 255, green: 0x85 / 255, blue: 0x56 / 255)
    private static let innerEar = Color(red: 0x3F / 255, green: 0x62 / 255, blue: 0x39 / 255)

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size.width
            Canvas { context, canvas in draw(in: &context, size: canvas) }
                .frame(width: size, height: size * (1 + Self.headroom))
                .offset(y: -size * Self.headroom)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let circle = Self.circle, scale = size.width / circle.width
        context.translateBy(x: 0, y: size.height - size.width)
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -circle.minX, y: -circle.minY)
        context.fill(Path(ellipseIn: circle), with: .color(Self.ground))

        // Obere Hälfte offen, untere Hälfte rund.
        let above = Path(CGRect(x: circle.minX, y: circle.minY - circle.height, width: circle.width, height: circle.height * 1.5))
        context.clip(to: above.union(Path(ellipseIn: circle)))

        let ink = GraphicsContext.Shading.color(Self.line)
        func outline(_ path: Path, fill: Color) {
            context.fill(path, with: .color(fill))
            context.stroke(path, with: ink, style: Self.stroke(3.6))
        }
        outline(Self.manePath, fill: Self.mane)
        outline(head, fill: Self.cream)
        context.fill(inside, with: .color(Self.innerEar))
        context.fill(Self.dot(CGPoint(x: 83, y: 51), radius: 1.9), with: ink)

        context.fill(eye, with: .color(.white))
        context.drawLayer { layer in
            layer.clip(to: eye)
            layer.fill(Self.dot(face.pupil, radius: 3.8), with: ink)
            layer.fill(Self.dot(CGPoint(x: face.pupil.x + 1.5, y: face.pupil.y - 1.5), radius: 1.3), with: .color(.white))
        }
        context.stroke(eye, with: ink, style: Self.stroke(3))

        var mouth = Self.path(face.mouth)
        mouth.addCurve(to: face.mouth.start, control1: face.lowerLipRight, control2: face.lowerLipLeft)
        mouth.closeSubpath()
        context.fill(mouth, with: ink)
        context.stroke(mouth, with: ink, style: Self.stroke(face.mouthWidth))

        context.opacity = min(max(face.browOpacity, 0), 1)
        context.stroke(Self.path(face.brow), with: ink, style: Self.stroke(3))
    }

    private static func stroke(_ width: CGFloat) -> StrokeStyle { StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round) }

    private static func dot(_ center: CGPoint, radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
    }

    private static func path(_ curve: CoachFace.Curve) -> Path {
        Path {
            $0.move(to: curve.start)
            $0.addCurve(to: curve.end, control1: curve.first, control2: curve.second)
        }
    }

    private var eye: Path {
        let (left, right, inset) = (face.eyeLeft, face.eyeRight, face.lidInset)
        return Path {
            $0.move(to: left)
            $0.addCurve(to: right, control1: CGPoint(x: left.x + inset, y: left.y + face.upperLid), control2: CGPoint(x: right.x - inset, y: right.y + face.upperLid))
            $0.addCurve(to: left, control1: CGPoint(x: right.x - inset, y: right.y + face.lowerLid), control2: CGPoint(x: left.x + inset, y: left.y + face.lowerLid))
            $0.closeSubpath()
        }
    }

    /// Punkt am Ohr. `share` sagt, wie weit er der Ohrspitze folgt.
    private func ear(_ x: CGFloat, _ y: CGFloat, _ share: CGFloat) -> CGPoint {
        CGPoint(x: x + face.ear.x * share, y: y + face.ear.y * share)
    }

    private var head: Path {
        Path {
            $0.move(to: CGPoint(x: 31, y: 112))
            $0.addCurve(to: CGPoint(x: 36, y: 46), control1: CGPoint(x: 30, y: 72), control2: CGPoint(x: 36, y: 60))
            $0.addCurve(to: CGPoint(x: 45, y: 21), control1: CGPoint(x: 36, y: 34), control2: CGPoint(x: 38, y: 26))
            $0.addCurve(to: ear(50, 5, 1), control1: ear(44, 14, 0.6), control2: ear(46, 8, 1))
            $0.addCurve(to: CGPoint(x: 59, y: 17), control1: ear(55, 8, 0.8), control2: ear(58, 12, 0.3))
            $0.addCurve(to: CGPoint(x: 78, y: 34), control1: CGPoint(x: 68, y: 19), control2: CGPoint(x: 74, y: 26))
            $0.addLine(to: CGPoint(x: 88, y: 46))
            $0.addCurve(to: CGPoint(x: 81, y: 63), control1: CGPoint(x: 93, y: 52), control2: CGPoint(x: 90, y: 62))
            $0.addCurve(to: CGPoint(x: 64, y: 63), control1: CGPoint(x: 74, y: 64), control2: CGPoint(x: 69, y: 62))
            $0.addCurve(to: CGPoint(x: 73, y: 112), control1: CGPoint(x: 62, y: 72), control2: CGPoint(x: 70, y: 84))
            $0.closeSubpath()
        }
    }

    private var inside: Path {
        Path {
            $0.move(to: ear(50, 11, 0.9))
            $0.addCurve(to: CGPoint(x: 55, y: 18.5), control1: ear(53, 13, 0.75), control2: ear(54.5, 15.5, 0.45))
            $0.addLine(to: CGPoint(x: 48.5, y: 19.5))
            $0.addCurve(to: ear(50, 11, 0.9), control1: ear(48, 16.5, 0.45), control2: ear(48.5, 13.5, 0.7))
            $0.closeSubpath()
        }
    }

    private static let manePath = Path {
        $0.move(to: CGPoint(x: 44, y: 13))
        $0.addCurve(to: CGPoint(x: 19, y: 36), control1: CGPoint(x: 30, y: 12), control2: CGPoint(x: 17, y: 24))
        $0.addCurve(to: CGPoint(x: 18, y: 55), control1: CGPoint(x: 12, y: 41), control2: CGPoint(x: 12, y: 51))
        $0.addCurve(to: CGPoint(x: 21, y: 73), control1: CGPoint(x: 13, y: 61), control2: CGPoint(x: 15, y: 70))
        $0.addCurve(to: CGPoint(x: 24, y: 112), control1: CGPoint(x: 17, y: 80), control2: CGPoint(x: 20, y: 94))
        $0.addLine(to: CGPoint(x: 46, y: 112))
        $0.addLine(to: CGPoint(x: 52, y: 30))
        $0.closeSubpath()
    }
}
