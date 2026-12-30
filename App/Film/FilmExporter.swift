import AVFoundation
import Metal
import PlaySession
import RealityKit
import SwiftUI

/// Schreibt einen `GameFilm` als Video. Zeichnet dieselbe Szene und denselben Text wie die Vorschau, nur nicht in Echtzeit.
@MainActor final class FilmExporter {
    enum Failure: Error { case noGraphics, writing(String) }

    static let size = CGSize(width: 1080, height: 1350)
    #if DEBUG
    static let framesPerSecond = Demo.savesFrames ? 2 : 30
    #else
    static let framesPerSecond = 30
    #endif

    private let film: GameFilm
    private let scene: TableScene
    private let renderer: RealityRenderer
    private var textures: CVMetalTextureCache
    private var card: (moment: FilmCard.Moment, image: CGImage)?
    #if DEBUG
    /// Wofür die Zeit draufgeht.
    private(set) var cost = (scene: Duration.zero, text: Duration.zero)
    #endif

    init(film: GameFilm) async throws {
        self.film = film
        scene = TableScene(reel: film.reel, aspect: Self.size.width / Self.size.height, shapes: try await .load(), panel: FilmCard.panel(for: film))
        renderer = try scene.makeRenderer()
        guard let device = MTLCreateSystemDefaultDevice() else { throw Failure.noGraphics }
        var cache: CVMetalTextureCache?
        CVMetalTextureCacheCreate(nil, nil, device, nil, &cache)
        guard let cache else { throw Failure.noGraphics }
        textures = cache
    }

    /// Ein einzelnes Bild. Am Ende des Films ist es zugleich das Bild zum Teilen.
    func still(at time: Double) async throws -> CGImage {
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, Int(Self.size.width), Int(Self.size.height), kCVPixelFormatType_32BGRA, Self.bufferAttributes as CFDictionary, &buffer)
        guard let buffer else { throw Failure.noGraphics }
        try await draw(film.reel.frame(at: time), at: time, into: buffer)
        guard let image = context(for: buffer)?.makeImage() else { throw Failure.noGraphics }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        return image
    }

    func write(to url: URL, progress: (Double) -> Void) async throws {
        #if DEBUG
        if Demo.filmFails {
            // Sofort zu scheitern wäre zu schnell: „Video entsteht“ wäre weg, bevor der Test hinsieht.
            try await Task.sleep(for: .seconds(10))
            throw Failure.writing("-film-scheitert")
        }
        #endif
        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        // So kann ein Chat schon abspielen, während er noch lädt.
        writer.shouldOptimizeForNetworkUse = true
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Self.size.width, AVVideoHeightKey: Self.size.height,
            AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                                        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 3_500_000, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel],
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: Self.bufferAttributes)
        writer.add(input)
        guard writer.startWriting() else { throw Failure.writing("\(String(describing: writer.error))") }
        writer.startSession(atSourceTime: .zero)
        #if DEBUG
        cost = (.zero, .zero)
        #endif
        do {
            let count = Int(film.reel.duration * Double(Self.framesPerSecond))
            for index in 0..<count {
                try Task.checkCancellation()
                while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(2)) }
                var buffer: CVPixelBuffer?
                if let pool = adaptor.pixelBufferPool { CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) }
                guard let buffer else { throw Failure.noGraphics }
                let time = Double(index) / Double(Self.framesPerSecond)
                try await draw(film.reel.frame(at: time), at: time, into: buffer)
                guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: CMTimeScale(Self.framesPerSecond))) else {
                    throw Failure.writing("\(String(describing: writer.error))")
                }
                #if DEBUG
                if Demo.filmIsSlow { try await Task.sleep(for: .milliseconds(400)) }
                #endif
                progress(Double(index + 1) / Double(count))
            }
            input.markAsFinished()
            await writer.finishWriting()
            guard writer.status == .completed else { throw Failure.writing("\(String(describing: writer.error))") }
        } catch {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    private static let bufferAttributes: [String: Any] = [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: Int(size.width), kCVPixelBufferHeightKey as String: Int(size.height),
        kCVPixelBufferMetalCompatibilityKey as String: true, kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
    ]

    private func draw(_ frame: MoveReel.Frame, at time: Double, into buffer: CVPixelBuffer) async throws {
        #if DEBUG
        let start = ContinuousClock.now
        #endif
        scene.show(frame)
        var wrapped: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(nil, textures, buffer, nil, TableScene.pixelFormat, Int(Self.size.width), Int(Self.size.height), 0, &wrapped)
        guard let texture = wrapped.flatMap(CVMetalTextureGetTexture) else { throw Failure.noGraphics }
        let output = try RealityRenderer.CameraOutput(.singleProjection(colorTexture: texture))
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            do {
                try renderer.updateAndRender(deltaTime: 1 / Double(Self.framesPerSecond), cameraOutput: output, onComplete: { _ in done.resume() })
            } catch { done.resume(throwing: error) }
        }
        #if DEBUG
        let drawn = ContinuousClock.now
        cost.scene += drawn - start
        defer { cost.text += ContinuousClock.now - drawn }
        #endif
        guard let context = context(for: buffer) else { throw Failure.noGraphics }
        if let text = text(at: time) { context.draw(text, in: CGRect(origin: .zero, size: Self.size)) }
        CVPixelBufferUnlockBaseAddress(buffer, [])
    }

    /// Lässt den Puffer gesperrt, bis der Aufrufer fertig gezeichnet hat.
    private func context(for buffer: CVPixelBuffer) -> CGContext? {
        CVPixelBufferLockBaseAddress(buffer, [])
        return CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: Int(Self.size.width), height: Int(Self.size.height), bitsPerComponent: 8,
                         bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpace(name: CGColorSpace.sRGB)!,
                         bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    }

    private func text(at time: Double) -> CGImage? {
        let moment = FilmCard.Moment(film: film, time: time)
        if card?.moment != moment {
            let picture = ImageRenderer(content: FilmCard(film: film, moment: moment))
            picture.scale = Self.size.width / FilmCard.size.width
            card = picture.cgImage.map { (moment, $0) }
        }
        return card?.image
    }
}
