import CoreText
import PlaySession
import RealityKit
import UIKit

/// Ein Wort aus einzelnen Buchstaben, lackiert wie die weißen Figuren. Im Schlussbild schießt es unter dem Brett hervor
/// und bleibt davor auf dem Filz liegen. Als Gegenstand in der Szene bekommt es dasselbe Licht und denselben Schatten wie das Brett.
@MainActor final class Lettering {
    let root = Entity()

    private var letters: [(entity: ModelEntity, place: SIMD3<Float>)] = []

    /// So breit wie das Brett, kurze Wörter nur so hoch, dass darunter Platz für den Text bleibt. In Feldern.
    private static let width = 8.9, capHeight = 1.95, depth: Float = 0.34, gap = 0.28
    /// So weit rückt jeder Buchstabe vor. Vorher liegt er ganz unter dem Brett.
    private static let way: Float = 3.8

    /// `ground`: Höhe des Tischs.
    init(_ word: String, paint: any Material, ground: Float) throws {
        let (glyphs, capHeight, points) = Self.layout(word)
        let baseline = 4.5 + Self.gap + capHeight
        var options = MeshResource.ShapeExtrusionOptions()
        options.extrusionMethod = .linear(depth: Self.depth)
        options.boundaryResolution = .uniformSegmentsPerSpan(segmentCount: 12)
        options.chamferMode = .front
        options.chamferRadius = 0.045
        options.chamferResolution = .uniformSegmentsPerSpan(segmentCount: 4)
        for glyph in glyphs {
            var text = AttributedString(glyph.character)
            text.uiKit.font = Self.font(points)
            let mesh = try MeshResource(extruding: text, extrusionOptions: options), bounds = mesh.bounds
            let letter = ModelEntity(mesh: mesh, materials: Array(repeating: paint, count: max(mesh.expectedMaterialCount, 1)))
            // Wo der Nullpunkt des Netzes liegt, sagt Apple nicht. Deshalb kommt die Mitte des Netzes auf die Mitte des Zeichens.
            letter.position = -bounds.center
            let holder = ModelEntity()
            holder.addChild(letter)
            holder.orientation = simd_quatf(angle: -.pi / 2, axis: [1, 0, 0])
            root.addChild(holder)
            letters.append((holder, [Float(glyph.center.x - Self.width / 2), ground + bounds.extents.z / 2, Float(baseline - glyph.center.y)]))
        }
        show(0)
    }

    /// `time`: Sekunden seit Beginn des Schlussbilds.
    func show(_ time: Double) {
        root.isEnabled = time > 0
        for (index, letter) in letters.enumerated() {
            let left = Float(1 - Self.arrive((time - Double(index) * 0.28 / Double(letters.count)) / 0.5))
            letter.entity.position = letter.place - [0, 0, left * Self.way]
        }
    }

    /// Schnell heran, ein wenig zu weit und zurück an den Platz.
    private static func arrive(_ value: Double) -> Double {
        let t = min(max(value, 0), 1) - 1, swing = 1.2
        return t * t * ((swing + 1) * t + swing) + 1
    }

    // MARK: - Satz

    /// RealityKit macht aus 72 Punkten einen Meter, und ein Meter ist hier ein Feld.
    private static let pointsPerSquare = 72.0

    private static func font(_ points: Double) -> UIFont { .systemFont(ofSize: points, weight: .black, width: .condensed) }

    /// Mitte jedes Zeichens in Feldern, von der linken Kante und der Grundlinie aus, dazu die Höhe der Großbuchstaben und die Schriftgröße.
    /// Leerzeichen fehlen, sie haben keine Form.
    private static func layout(_ word: String) -> (glyphs: [(character: String, center: CGPoint)], capHeight: Double, points: Double) {
        let trial = 100.0, ink = inkBoxes(word, font(trial))
        let bounds = ink.reduce(CGRect.null) { $0.union($1.box) }
        guard !bounds.isNull, bounds.width > 0 else { return ([], 0, trial) }
        let scale = min(width * pointsPerSquare / bounds.width, capHeight * pointsPerSquare / font(trial).capHeight)
        let glyphs = ink.map { (character: $0.character, center: CGPoint(x: ($0.box.midX - bounds.minX) * scale / pointsPerSquare, y: $0.box.midY * scale / pointsPerSquare)) }
        return (glyphs, font(trial).capHeight * scale / pointsPerSquare, trial * scale)
    }

    /// Umriss jedes sichtbaren Zeichens in Punkten, mit den Abständen der fertig gesetzten Zeile.
    private static func inkBoxes(_ word: String, _ font: UIFont) -> [(character: String, box: CGRect)] {
        // Ohne Ligaturen gehört zu jedem Zeichen genau eine Form.
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: word, attributes: [.font: font, .ligature: 0]))
        let text = word as NSString
        var result: [(String, CGRect)] = []
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let count = CTRunGetGlyphCount(run), all = CFRange(location: 0, length: 0)
            var glyphs = [CGGlyph](repeating: 0, count: count), places = [CGPoint](repeating: .zero, count: count), indices = [CFIndex](repeating: 0, count: count)
            CTRunGetGlyphs(run, all, &glyphs)
            CTRunGetPositions(run, all, &places)
            CTRunGetStringIndices(run, all, &indices)
            var boxes = [CGRect](repeating: .zero, count: count)
            CTFontGetBoundingRectsForGlyphs(font, .horizontal, &glyphs, &boxes, count)
            for index in 0..<count where boxes[index].width > 0 {
                let character = text.substring(with: text.rangeOfComposedCharacterSequence(at: indices[index]))
                result.append((character, boxes[index].offsetBy(dx: places[index].x, dy: places[index].y)))
            }
        }
        return result
    }
}
