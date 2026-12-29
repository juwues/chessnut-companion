import ChessDomain
import PlaySession
import RealityKit
import UIKit

/// Brett und Figuren als 3D-Szene auf dem Filztisch, ein Feld ist eine Einheit breit.
/// Zeigt ein Bild aus `MoveReel` und weiß nicht, ob es auf dem Bildschirm oder in einem Video landet.
@MainActor final class BoardScene {
    /// Alles, was gezeichnet wird, samt Licht und Kamera.
    let root = Entity()
    let camera = PerspectiveCamera()

    private let board = Entity()
    private let shapes: Shapes
    private var actors: [Int: (holder: Entity, model: ModelEntity, piece: Piece)] = [:]
    private var traces: [ModelEntity] = []
    private let glow: ModelEntity
    /// Breite durch Höhe des Bildes.
    private let aspect: Double

    static let fieldOfView = 24.0

    /// Die Modelle werden einmal geladen und von allen Szenen geteilt.
    struct Shapes {
        var pieces: [PieceKind: MeshResource] = [:]
        var light: MeshResource, dark: MeshResource, frame: MeshResource
        var wood: TextureResource
        var surroundings: EnvironmentResource

        private static var loaded: Shapes?

        @MainActor static func load() async throws -> Shapes {
            if let loaded { return loaded }
            guard let models = Bundle.main.url(forResource: "board", withExtension: "usdc"), let wood = Bundle.main.url(forResource: "wood", withExtension: "jpg") else {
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
            let result = Shapes(pieces: pieces, light: try mesh("light"), dark: try mesh("dark"), frame: try mesh("frame"),
                                wood: try await TextureResource(contentsOf: wood), surroundings: try await EnvironmentResource(equirectangular: studio()))
            loaded = result
            return result
        }

        /// Weiches Fensterlicht von oben links, damit der Lack der Figuren etwas zu spiegeln hat.
        private static func studio() -> CGImage {
            let size = CGSize(width: 512, height: 256)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            return UIGraphicsImageRenderer(size: size, format: format).image { context in
                let colors = [UIColor(white: 0.95, alpha: 1).cgColor, UIColor(red: 0.62, green: 0.58, blue: 0.52, alpha: 1).cgColor, UIColor(red: 0.16, green: 0.19, blue: 0.15, alpha: 1).cgColor]
                let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: [0, 0.5, 1])
                if let gradient { context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: []) }
                UIColor.white.setFill()
                UIBezierPath(roundedRect: CGRect(x: 70, y: 40, width: 90, height: 60), cornerRadius: 14).fill()
            }.cgImage!
        }
    }

    init(bottom: Side, aspect: Double, shapes: Shapes) {
        self.shapes = shapes
        self.aspect = aspect
        func paint(_ color: UInt32, _ roughness: Float, coat: Float = 0) -> PhysicallyBasedMaterial {
            var material = PhysicallyBasedMaterial()
            material.baseColor = .init(tint: UIColor(rgb: color))
            material.roughness = .init(floatLiteral: roughness)
            material.metallic = 0
            if coat > 0 { material.clearcoat = .init(floatLiteral: coat); material.clearcoatRoughness = 0.25 }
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
        glow = marker(0xD9634F, 0.85)
        glow.isEnabled = false
        glow.position.y = 0.024
        traces = [marker(0xF5D65C, 0.42), marker(0xF5D65C, 0.42)]
        for trace in traces { trace.position.y = 0.018; trace.isEnabled = false; board.addChild(trace) }
        board.addChild(glow)
        for (mesh, material) in [(shapes.light, paint(0xE9E4D4, 0.6)), (shapes.dark, paint(0x7A9270, 0.6)), (shapes.frame, wood)] {
            board.addChild(ModelEntity(mesh: mesh, materials: [material]))
        }
        // Wer Schwarz spielte, sieht seine Seite vorn. Das Licht bleibt dabei stehen.
        if bottom == .black { board.orientation = simd_quatf(angle: .pi, axis: [0, 1, 0]) }

        let table = ModelEntity(mesh: .generatePlane(width: 90, depth: 90), materials: [paint(0x33503B, 1)])
        table.position.y = -0.43
        let sun = DirectionalLight()
        sun.light.intensity = 2600
        sun.light.color = UIColor(red: 1, green: 0.96, blue: 0.9, alpha: 1)
        sun.shadow = .init(maximumDistance: 60, depthBias: 1)
        sun.look(at: .zero, from: [-9, 14, 5], relativeTo: nil)
        camera.camera.fieldOfViewInDegrees = Float(Self.fieldOfView)
        for part in [board, table, sun, camera] { root.addChild(part) }
        root.components.set(ImageBasedLightComponent(source: .single(shapes.surroundings), intensityExponent: 0))
        root.components.set(ImageBasedLightReceiverComponent(imageBasedLight: root))
    }

    private let whitePaint: PhysicallyBasedMaterial, blackPaint: PhysicallyBasedMaterial

    // MARK: - Ein Bild

    func show(_ frame: MoveReel.Frame) {
        place(frame.camera)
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

    private func place(_ actor: MoveReel.Actor) {
        if actors[actor.id]?.piece != actor.piece {
            actors[actor.id]?.holder.removeFromParent()
            guard let mesh = shapes.pieces[actor.piece.kind] else { return }
            let model = ModelEntity(mesh: mesh, materials: [actor.piece.side == .white ? whitePaint : blackPaint])
            // Springer blicken schräg zum Gegner, genau von vorn wären sie nur ein schmaler Strich.
            let turn: Float = actor.piece.kind == .knight ? 55 : 0
            model.orientation = simd_quatf(angle: (turn + (actor.piece.side == .black ? 180 : 0)) * .pi / 180, axis: [0, 1, 0])
            let holder = Entity()
            holder.addChild(model)
            board.addChild(holder)
            actors[actor.id] = (holder, model, actor.piece)
        }
        guard let holder = actors[actor.id]?.holder else { return }
        let (x, z) = Self.spot(actor.file, actor.rank)
        var place = Transform(translation: [x, Float(actor.lift) + 0.012, z])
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

    /// Abstand so, dass das Brett in jedem Winkel ganz und möglichst groß im Bild steht.
    private func place(_ view: MoveReel.Camera) {
        let turn = view.turn * .pi / 180, tilt = view.tilt * .pi / 180
        let toward = SIMD3(sin(turn) * cos(tilt), sin(tilt), cos(turn) * cos(tilt))
        let right = SIMD3(cos(turn), 0, -sin(turn))
        let reach = tan(Self.fieldOfView / 2 * .pi / 180) * aspect * 0.95
        let distance = [(-4.5, -4.5), (-4.5, 4.5), (4.5, -4.5), (4.5, 4.5)].map { x, z in
            let corner = SIMD3(x, 0, z)
            return abs(simd_dot(corner, right)) / reach + simd_dot(corner, toward)
        }.max() ?? 40
        // Etwas unter der Mitte des Bretts, damit unten mehr Platz für den Text bleibt.
        let target = SIMD3(0, 0, 0.9)
        camera.look(at: SIMD3<Float>(target), from: SIMD3<Float>(target + toward * distance), relativeTo: nil)
    }
}

private extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(red: CGFloat(rgb >> 16 & 0xFF) / 255, green: CGFloat(rgb >> 8 & 0xFF) / 255, blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
    }
}
