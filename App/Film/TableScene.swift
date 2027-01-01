import ChessDomain
import Metal
import PlaySession
import RealityKit
import UIKit

/// Brett und Figuren als 3D-Szene auf demselben Grün und unter demselben Licht wie die Bilder der Einführung (`scripts/intro-pictures/`), ein Feld ist eine Einheit breit.
/// Zeigt ein Bild aus `MoveReel` und weiß nicht, ob es auf dem Bildschirm oder in einem Video landet.
@MainActor final class TableScene {
    /// Alles, was gezeichnet wird, samt Licht und Kamera.
    let root = Entity()
    let camera = PerspectiveCamera()

    private let board = Entity()
    private let shapes: Shapes
    private var actors: [Int: (holder: Entity, model: ModelEntity, piece: Piece)] = [:]
    private var traces: [ModelEntity] = []
    private let glow: ModelEntity
    /// Die Fläche für das Ergebnis im Schlussbild, ihr Platz und die Richtung zum Brett.
    private var panel: (sheet: ModelEntity, place: SIMD3<Float>, back: SIMD3<Float>)?
    /// Breite durch Höhe des Bildes.
    private let aspect: Double

    static let fieldOfView = 24.0
    /// Die Unterlage. Das Brett ist so dick, seine Felder liegen auf 0.
    private static let ground: Float = -0.43
    nonisolated private static let shadeSize: Float = 14

    /// Die Modelle werden einmal geladen und von allen Szenen geteilt.
    struct Shapes {
        var pieces: [PieceKind: MeshResource] = [:]
        var light: MeshResource, dark: MeshResource, frame: MeshResource
        /// Die Netze liegen auf der Seite, in der Datei richtet sie erst ihr Elternobjekt auf.
        var upright: simd_quatf
        var wood: TextureResource
        var backdrop: TextureResource, shade: TextureResource
        var surroundings: EnvironmentResource

        @MainActor private static var loading: Task<Shapes, Error>?

        /// Vorschau und Video fragen gleichzeitig, geladen wird trotzdem nur einmal.
        @MainActor static func load() async throws -> Shapes {
            let task = loading ?? Task { try await read() }
            loading = task
            do { return try await task.value } catch {
                loading = nil
                throw error
            }
        }

        @MainActor private static func read() async throws -> Shapes {
            guard let models = Bundle.main.url(forResource: "board", withExtension: "usdc"), let wood = Bundle.main.url(forResource: "wood", withExtension: "jpg").flatMap({ UIImage(contentsOfFile: $0.path(percentEncoded: false))?.cgImage?.unconverted }),
                  let backdrop = UIImage(resource: .introFilm).cgImage?.unconverted, let shade = shade() else {
                throw CocoaError(.fileNoSuchFile)
            }
            let scene = try await Entity(contentsOf: models)
            func mesh(_ name: String) throws -> MeshResource {
                var queue = [scene.findEntity(named: name)].compactMap { $0 }
                while let next = queue.popLast() {
                    if let mesh = next.components[ModelComponent.self]?.mesh { return mesh }
                    queue += next.children
                }
                throw CocoaError(.fileReadCorruptFile)
            }
            var pieces: [PieceKind: MeshResource] = [:]
            for (name, kind) in [("P", PieceKind.pawn), ("N", .knight), ("B", .bishop), ("R", .rook), ("Q", .queen), ("K", .king)] { pieces[kind] = try mesh(name) }
            return Shapes(pieces: pieces, light: try mesh("light"), dark: try mesh("dark"), frame: try mesh("frame"),
                          upright: scene.findEntity(named: "frame")?.orientation(relativeTo: nil) ?? simd_quatf(angle: -.pi / 2, axis: [1, 0, 0]),
                          wood: try await TextureResource(image: wood, options: .init(semantic: .color, mipmapsMode: .allocateAndGenerateAll)),
                          backdrop: try await TextureResource(image: backdrop, options: .init(semantic: .color, mipmapsMode: .allocateAndGenerateAll)),
                          shade: try await TextureResource(image: shade, options: .init(semantic: .raw)), surroundings: try await EnvironmentResource(equirectangular: studio()))
        }

        /// Deckkraft des Schattens, den das Brett auf den Grund wirft: nach rechts vorn, weich wie von einer großen Lampe, dazu ein zarter Saum ringsum.
        /// Maße an einem gerenderten Bild der Einführung abgenommen. Der Grund selbst kann keinen Schatten auffangen, er ist ein fertiges Bild.
        private static func shade() -> CGImage? {
            let count = 512
            /// Abstand zum Umriss des Bretts, innen negativ.
            func distance(_ x: Float, _ z: Float) -> Float {
                let corner: Float = 0.5, x = abs(x) - 4.5 + corner, z = abs(z) - 4.5 + corner
                return simd_length(simd_max(SIMD2(x, z), .zero)) + min(max(x, z), 0) - corner
            }
            var pixels = [UInt8](repeating: 0, count: count * count)
            for row in 0..<count { for column in 0..<count {
                let x = (Float(column) + 0.5) / Float(count) * shadeSize - shadeSize / 2, z = (Float(row) + 0.5) / Float(count) * shadeSize - shadeSize / 2
                let cast = 0.56 * (1 - simd_smoothstep(-0.28, 0.28, distance(x - 0.26, z - 0.1)))
                let seam = 0.1 * exp(-max(distance(x, z), 0) / 0.6)
                // RealityKit mischt in linearem Licht, dort wirkt Schwarz schwächer als in den Bildern der Einführung.
                pixels[row * count + column] = UInt8(255 * (1 - pow((1 - cast) * (1 - seam), 2.2)))
            } }
            return CGDataProvider(data: Data(pixels) as CFData).flatMap {
                CGImage(width: count, height: count, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: count, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [], provider: $0,
                        decode: nil, shouldInterpolate: true, intent: .defaultIntent)
            }
        }

        /// Weiches Licht von hinten links oben, damit der Lack der Figuren etwas zu spiegeln hat, und grüner Widerschein von unten.
        private static func studio() -> CGImage {
            let size = CGSize(width: 512, height: 256)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            return UIGraphicsImageRenderer(size: size, format: format).image { context in
                let colors = [UIColor(white: 0.95, alpha: 1).cgColor, UIColor(red: 0.8, green: 0.78, blue: 0.75, alpha: 1).cgColor, UIColor(red: 0.27, green: 0.42, blue: 0.27, alpha: 1).cgColor]
                let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: [0, 0.5, 1])
                if let gradient { context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: []) }
                UIColor.white.setFill()
                UIBezierPath(roundedRect: CGRect(x: 125, y: 40, width: 90, height: 60), cornerRadius: 14).fill()
            }.cgImage!.unconverted
        }
    }

    /// `panel`: wo im Schlussbild die Fläche für das Ergebnis erscheint, von oben links in Anteilen des Bildes.
    init(reel: MoveReel, aspect: Double, shapes: Shapes, panel: CGRect? = nil) {
        self.shapes = shapes
        self.aspect = aspect
        func paint(_ color: UInt32, _ roughness: Float, coat: Float = 0) -> PhysicallyBasedMaterial {
            var material = PhysicallyBasedMaterial()
            material.baseColor = .init(tint: UIColor(rgb: color))
            material.roughness = .init(floatLiteral: roughness)
            material.metallic = .init(floatLiteral: 0)
            // Die Zinnen des Turms sind innen offen.
            material.faceCulling = .none
            if coat > 0 { material.clearcoat = .init(floatLiteral: coat); material.clearcoatRoughness = .init(floatLiteral: 0.25) }
            return material
        }
        whitePaint = paint(0xF1EADA, 0.42, coat: 0.25)
        blackPaint = paint(0x2B2A2B, 0.38, coat: 0.35)
        var wood = paint(0xFFFFFF, 0.45, coat: 0.3)
        wood.baseColor = .init(tint: .white, texture: .init(shapes.wood))

        func marker(_ color: UInt32, _ opacity: Float) -> ModelEntity {
            var material = UnlitMaterial(color: UIColor(rgb: color))
            material.blending = .transparent(opacity: .init(floatLiteral: opacity))
            return ModelEntity(mesh: .generatePlane(width: 1, depth: 1), materials: [material])
        }
        glow = marker(0xE0301E, 0.9)
        glow.isEnabled = false
        glow.position.y = 0.024
        traces = [marker(0xF5D65C, 0.42), marker(0xF5D65C, 0.42)]
        for trace in traces { trace.position.y = 0.018; trace.isEnabled = false; board.addChild(trace) }
        board.addChild(glow)
        for (mesh, material) in [(shapes.light, paint(0xE9E4D4, 0.6)), (shapes.dark, paint(0x7A9270, 0.6)), (shapes.frame, wood)] {
            let part = ModelEntity(mesh: mesh, materials: [material])
            part.orientation = shapes.upright
            board.addChild(part)
        }
        // Wer Schwarz spielte, sieht seine Seite vorn. Licht und Schatten bleiben dabei stehen.
        if reel.bottom == .black { board.orientation = simd_quatf(angle: .pi, axis: [0, 1, 0]) }

        // Die Koordinaten drehen sich nicht mit dem Brett, sie stehen immer vorn.
        if let coordinates = Self.coordinates(bottom: reel.bottom) { root.addChild(coordinates) }

        // Der Grund hängt fest hinter allem und füllt das Bild, wie bei der Einführung. Nur das Brett bewegt sich.
        var picture = UnlitMaterial(applyPostProcessToneMap: false)
        picture.color = .init(tint: .white, texture: .init(shapes.backdrop))
        let far: Float = 200, height = 2 * far * Float(Self.slope)
        let backdrop = ModelEntity(mesh: .generatePlane(width: height * Float(aspect), height: height), materials: [picture])
        backdrop.position.z = -far
        backdrop.components.set(DynamicLightShadowComponent(castsShadow: false))
        camera.addChild(backdrop)
        var dim = UnlitMaterial(color: .black)
        dim.blending = .transparent(opacity: .init(scale: 1, texture: .init(shapes.shade)))
        let shade = ModelEntity(mesh: .generatePlane(width: Self.shadeSize, depth: Self.shadeSize), materials: [dim])
        shade.position.y = Self.ground + 0.01
        // Dieselbe Lampe wie in der Einführung, gesehen im Schlussbild: hinten links oben. Im Film dreht sich die Kamera so wenig, dass es überall passt.
        let turn = Float(reel.style.final.turn * .pi / 180)
        let sun = DirectionalLight()
        sun.light.intensity = 2900
        sun.light.color = UIColor(rgb: 0xFFF2DE)
        sun.shadow = .init(maximumDistance: 60, depthBias: 1)
        sun.look(at: .zero, from: simd_quatf(angle: turn, axis: [0, 1, 0]).act([-9, 15, -5]), relativeTo: nil)
        camera.camera.fieldOfViewInDegrees = Float(Self.fieldOfView)
        for part in [board, shade, sun, camera] { root.addChild(part) }
        root.components.set(ImageBasedLightComponent(source: .single(shapes.surroundings), intensityExponent: 0))
        root.components.set(ImageBasedLightReceiverComponent(imageBasedLight: root))
        if let panel, let sheet = self.sheet(panel, seenFrom: reel.style.final) {
            self.panel = (sheet, sheet.position, [-sin(turn), 0, -cos(turn)])
            root.addChild(sheet)
        }
    }

    /// Zeilen und Linien, wie auf den Rahmen gedruckt: eine durchsichtige Folie über dem ganzen Brett, auf die auch Licht und Schatten fallen.
    private static func coordinates(bottom: Side) -> ModelEntity? {
        let pixels = 160.0, width = 9.0
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: CGSize(width: width * pixels, height: width * pixels), format: format).image { context in
            UIColor.black.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width * pixels, height: width * pixels))
            let style: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: TableCoordinates.fontSize * pixels, weight: .semibold), .foregroundColor: UIColor(white: 0.8, alpha: 1)]
            for (text, place) in TableCoordinates.marks(bottom: bottom) {
                let size = text.size(withAttributes: style)
                // Der Rahmen beginnt ein halbes Feld vor den Feldern.
                text.draw(at: CGPoint(x: (place.x + 0.5) * pixels - size.width / 2, y: (place.y + 0.5) * pixels - size.height / 2), withAttributes: style)
            }
        }.cgImage
        guard let image, let texture = try? TextureResource(image: image, options: .init(semantic: .raw, mipmapsMode: .allocateAndGenerateAll)) else { return nil }
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: UIColor(rgb: 0xF2E0BD))
        material.roughness = .init(floatLiteral: 0.6)
        material.metallic = .init(floatLiteral: 0)
        material.blending = .transparent(opacity: .init(scale: 1, texture: .init(texture)))
        let sheet = ModelEntity(mesh: .generatePlane(width: Float(width), depth: Float(width)), materials: [material])
        // Knapp über dem Rahmen, unter den Markierungen der Felder.
        sheet.position.y = 0.015
        // Sonst läge das ganze Brett im Schatten der Folie.
        sheet.components.set(DynamicLightShadowComponent(castsShadow: false))
        return sheet
    }

    /// Eine dunkle, durchsichtige Fläche mit runden Ecken. Sie liegt auf dem Tisch, damit das Brett mit seiner Ecke darüber ragt,
    /// und ist so verzerrt, dass sie aus dem Blickwinkel `view` genau das Rechteck `frame` füllt.
    private func sheet(_ frame: CGRect, seenFrom view: MoveReel.Camera) -> ModelEntity? {
        let sight = self.sight(view), slope = Self.slope, height = Double(Self.ground) + 0.03, steps = 24
        var points: [SIMD3<Float>] = [], places: [SIMD2<Float>] = [], corners: [UInt32] = []
        for row in 0...steps { for column in 0...steps {
            let across = Double(column) / Double(steps), down = Double(row) / Double(steps)
            let x = Double(frame.minX + frame.width * across) * 2 - 1, y = 1 - Double(frame.minY + frame.height * down) * 2
            let ray = sight.right * (x * slope * aspect) + sight.up * (y * slope) - sight.toward
            let point = sight.eye + ray * ((height - sight.eye.y) / ray.y)
            points.append(SIMD3<Float>(point))
            places.append([Float(across), Float(1 - down)])
        } }
        let line = steps + 1
        for row in 0..<steps { for column in 0..<steps {
            let first = row * line + column
            corners += [first, first + line, first + 1, first + 1, first + line, first + line + 1].map(UInt32.init)
        } }
        // Durchsichtiges sortiert RealityKit nach der Mitte.
        let middle = points[points.count / 2]
        var shape = MeshDescriptor()
        shape.positions = MeshBuffers.Positions(points.map { $0 - middle })
        shape.textureCoordinates = MeshBuffers.TextureCoordinates(places)
        shape.primitives = .triangles(corners)
        let size = CGSize(width: 1328, height: 1328 * frame.height / (frame.width * aspect))
        guard let mesh = try? MeshResource.generate(from: [shape]), let image = Self.panelImage(size),
              let texture = try? TextureResource(image: image, options: .init(semantic: .raw)) else { return nil }
        var material = UnlitMaterial(color: .black)
        material.faceCulling = .none
        material.blending = .transparent(opacity: .init(scale: 1, texture: .init(texture)))
        let sheet = ModelEntity(mesh: mesh, materials: [material])
        sheet.position = middle
        sheet.isEnabled = false
        return sheet
    }

    /// Deckkraft der Fläche. RealityKit mischt in linearem Licht, dort wirkt Schwarz schwächer als in SwiftUI.
    private static func panelImage(_ size: CGSize) -> CGImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.black.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor(white: 0.28, alpha: 1).setFill()
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 30 * size.width / 338).fill()
        }.cgImage
    }

    private let whitePaint: PhysicallyBasedMaterial, blackPaint: PhysicallyBasedMaterial

    static let pixelFormat = MTLPixelFormat.bgra8Unorm_srgb

    /// Für Bildschirm und Video dieselben Einstellungen.
    func makeRenderer() throws -> RealityRenderer {
        let renderer = try RealityRenderer()
        renderer.entities.append(root)
        renderer.activeCamera = camera
        renderer.cameraSettings.antialiasing = .multisample4X
        return renderer
    }

    // MARK: - Ein Bild

    func show(_ frame: MoveReel.Frame) {
        place(frame.camera)
        slidePanel(frame.finale)
        for (trace, square) in zip(traces, [frame.lastMove?.from, frame.lastMove?.to]) {
            trace.isEnabled = square != nil
            if let square { (trace.position.x, trace.position.z) = Self.spot(Double(square.file), Double(square.rank)) }
        }
        glow.isEnabled = frame.glow > 0
        glow.components.set(OpacityComponent(opacity: Float(frame.glow)))
        if let king = frame.matedKing { (glow.position.x, glow.position.z) = Self.spot(Double(king.file), Double(king.rank)) }

        let present = Set(frame.actors.map(\.id))
        for (id, actor) in actors { actor.holder.isEnabled = present.contains(id) }
        for actor in frame.actors { place(actor) }
    }

    /// Die Fläche gleitet unter dem Brett hervor, anfangs schmaler als das Brett, damit sie nirgends zu früh herausschaut.
    private func slidePanel(_ time: Double) {
        guard let panel else { return }
        panel.sheet.isEnabled = time > 0
        // Schnell heran, eine Spur zu weit und zurück.
        let rest = min(time / 0.55, 1) - 1, swing = 0.9, left = Float(-rest * rest * ((swing + 1) * rest + swing))
        panel.sheet.position = panel.place + panel.back * (left * 3.4)
        panel.sheet.scale = SIMD3(repeating: 1 - 0.45 * max(left, 0))
        panel.sheet.components.set(OpacityComponent(opacity: Float(min(time / 0.15, 1))))
    }

    private func place(_ actor: MoveReel.Actor) {
        if actors[actor.id]?.piece != actor.piece {
            actors[actor.id]?.holder.removeFromParent()
            guard let mesh = shapes.pieces[actor.piece.kind] else { return }
            let model = ModelEntity(mesh: mesh, materials: [actor.piece.side == .white ? whitePaint : blackPaint])
            // Springer blicken schräg zum Gegner, genau von vorn wären sie nur ein schmaler Strich.
            let turn: Float = actor.piece.kind == .knight ? 55 : 0
            model.orientation = simd_quatf(angle: (turn + (actor.piece.side == .black ? 180 : 0)) * .pi / 180, axis: [0, 1, 0]) * shapes.upright
            let holder = Entity()
            holder.addChild(model)
            board.addChild(holder)
            actors[actor.id] = (holder, model, actor.piece)
        }
        guard let holder = actors[actor.id]?.holder else { return }
        let (x, z) = Self.spot(actor.file, actor.rank)
        var place = Transform(translation: [x, Float(actor.lift) + 0.02, z])
        if actor.fall > 0 {
            // Er kippt über den Rand seines Fußes und liegt dann auf Fuß und Kragen.
            let away = SIMD3<Float>(Float(actor.fallFile), 0, -Float(actor.fallRank)), edge = away * 0.36
            let turn = simd_quatf(angle: Float(actor.fall) * 95 * .pi / 180, axis: simd_cross([0, 1, 0], away))
            place.rotation = turn
            place.translation += edge - turn.act(edge)
        }
        holder.transform = place
        holder.components.set(OpacityComponent(opacity: Float(actor.opacity)))
    }

    private static func spot(_ file: Double, _ rank: Double) -> (Float, Float) { (Float(file - 3.5), Float(3.5 - rank)) }

    /// Abstand so, dass das Brett in jedem Winkel ganz und möglichst groß im Bild steht. Seine Mitte steht auf der Höhe,
    /// die `MoveReel` vorgibt.
    private func place(_ view: MoveReel.Camera) {
        let sight = self.sight(view)
        camera.look(at: SIMD3<Float>(sight.eye - sight.toward), from: SIMD3<Float>(sight.eye), relativeTo: nil)
    }

    /// Halbe Bildhöhe im Abstand 1.
    private static let slope = tan(fieldOfView / 2 * .pi / 180)

    private func sight(_ view: MoveReel.Camera) -> (eye: SIMD3<Double>, toward: SIMD3<Double>, right: SIMD3<Double>, up: SIMD3<Double>) {
        let turn = view.turn * .pi / 180, tilt = view.tilt * .pi / 180
        let toward = SIMD3(sin(turn) * cos(tilt), sin(tilt), cos(turn) * cos(tilt))
        let right = SIMD3(cos(turn), 0, -sin(turn)), up = simd_cross(toward, right)
        let slope = Self.slope, corners = [(-4.5, -4.5), (-4.5, 4.5), (4.5, -4.5), (4.5, 4.5)]
        let distance = corners.map { x, z in abs(simd_dot([x, 0, z], right)) / (slope * aspect * view.width) + simd_dot([x, 0, z], toward) }.max() ?? 40
        // Unterkante des Rahmens und Kopf der hintersten Figuren.
        func height(_ point: SIMD3<Double>, from eye: SIMD3<Double>) -> Double { simd_dot(point - eye, up) / simd_dot(eye - point, toward) / slope }
        var target = SIMD3<Double>.zero
        for _ in 0..<3 {
            let eye = target + toward * distance
            let low = corners.map { height([$0, Double(Self.ground), $1], from: eye) }.min() ?? 0
            let high = [(-3.5, -3.5), (3.5, -3.5), (-3.5, 3.5), (3.5, 3.5)].map { height([$0, 1.6, $1], from: eye) }.max() ?? 0
            target += up * ((low + high) / 2 - view.middle) * slope * distance
        }
        return (target + toward * distance, toward, right, up)
    }
}

// RealityKit rechnet und liefert in Display P3, Bildschirm und Video lesen die Werte als sRGB. Umgerechnet kämen alle Farben blasser an.
// Deshalb gelten sie hier von Anfang an als P3: Dann bleiben die Zahlen, wie sie sind.

private extension CGImage {
    var unconverted: CGImage { CGColorSpace(name: CGColorSpace.displayP3).flatMap { copy(colorSpace: $0) } ?? self }
}

private extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(displayP3Red: CGFloat(rgb >> 16 & 0xFF) / 255, green: CGFloat(rgb >> 8 & 0xFF) / 255, blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
    }
}
