import Metal
import PlaySession
import QuartzCore
import RealityKit
import SwiftUI

/// Zeigt eine `TableScene` auf dem Bildschirm. Zeichnet mit `RealityRenderer` wie das Video:
/// Eine `RealityView` bleibt leer, sobald in der App vorher ein `RealityRenderer` gelaufen ist.
struct FilmCanvas: UIViewRepresentable {
    var scene: TableScene
    var frame: MoveReel.Frame

    func makeUIView(context: Context) -> Canvas { Canvas(scene: scene) }
    func updateUIView(_ canvas: Canvas, context: Context) { canvas.show(frame) }

    final class Canvas: UIView {
        override class var layerClass: AnyClass { CAMetalLayer.self }

        private let scene: TableScene
        private let renderer: RealityRenderer?
        private var frameShown: MoveReel.Frame?
        /// Steht der Film still, kommt kein weiteres Bild. Dieses muss es dann auch noch schaffen, wenn die Fläche erst danach ihre Größe bekommt.
        private var frameWanted: MoveReel.Frame?
        /// Bilder, an denen die Grafik noch arbeitet. Warten würde die Oberfläche anhalten, also fällt dann eines aus.
        private var pending = 0

        init(scene: TableScene) {
            self.scene = scene
            renderer = try? scene.makeRenderer()
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            guard let surface = layer as? CAMetalLayer else { return }
            surface.device = MTLCreateSystemDefaultDevice()
            surface.pixelFormat = TableScene.pixelFormat
            surface.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
            surface.framebufferOnly = false
        }

        @available(*, unavailable) required init?(coder: NSCoder) { nil }

        func show(_ frame: MoveReel.Frame) {
            frameWanted = frame
            guard frame != frameShown else { return }
            if draw(frame) { frameShown = frame }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard let surface = layer as? CAMetalLayer else { return }
            let scale = traitCollection.displayScale, size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
            guard size != surface.drawableSize else { return }
            surface.contentsScale = scale
            surface.drawableSize = size
            if let frameWanted, draw(frameWanted) { frameShown = frameWanted }
        }

        private func draw(_ frame: MoveReel.Frame) -> Bool {
            guard let renderer, let surface = layer as? CAMetalLayer, surface.drawableSize.width > 0, pending < 2, let drawable = surface.nextDrawable() else { return false }
            scene.show(frame)
            // Gezeigt wird das Bild erst, wenn es fertig ist, und danach fasst es niemand mehr an.
            nonisolated(unsafe) let picture = drawable
            do {
                let output = try RealityRenderer.CameraOutput(.singleProjection(colorTexture: drawable.texture))
                pending += 1
                try renderer.updateAndRender(deltaTime: 1 / 60, cameraOutput: output, onComplete: { @Sendable [weak self] _ in
                    picture.present()
                    Task { @MainActor in
                        guard let self else { return }
                        self.pending -= 1
                        // Fiel ausgerechnet das letzte Bild aus, bevor der Film stehen blieb, wird es nachgeholt.
                        if let wanted = self.frameWanted { self.show(wanted) }
                    }
                })
                return true
            } catch {
                pending = max(pending - 1, 0)
                return false
            }
        }
    }
}
