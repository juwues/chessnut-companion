import AVFoundation
import UIKit
import XCTest

/// Nur zum Messen auf diesem Branch: schneidet aus einem Film jede Bewegung der Kopfleiste als Bogen aus Einzelbildern.
/// Pfad über die Umgebung: TEST_RUNNER_FILM=/voller/pfad/film.mp4
@MainActor
final class FilmFramesTests: XCTestCase {
    func testFrames() async throws {
        let path = try XCTUnwrap(ProcessInfo.processInfo.environment["FILM"])
        let asset = AVURLAsset(url: URL(fileURLWithPath: path))
        let seconds = try await asset.load(.duration).seconds
        let generator = AVAssetImageGenerator(asset: asset)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        generator.maximumSize = CGSize(width: 375, height: 0)

        var previous: [UInt8]?, run: [(Double, CGImage)] = [], still = 0, count = 0
        for step in 0..<Int(seconds * 30) {
            let time = Double(step) / 30
            guard let frame = try? generator.copyCGImage(at: CMTime(seconds: time, preferredTimescale: 600), actualTime: nil),
                  let strip = frame.cropping(to: CGRect(x: 0, y: 0, width: frame.width, height: 150)) else { continue }
            let pixels = gray(strip)
            defer { previous = pixels }
            guard let previous else { continue }
            let change = zip(pixels, previous).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
            if Double(change) / Double(pixels.count) > 0.4 { run.append((time, strip)); still = 0 } else { still += 1 }
            if still == 5, !run.isEmpty {
                if run.count > 3 { count += 1; attach(run, number: count) }
                run = []
            }
        }
        XCTAssertGreaterThan(count, 0)
    }

    private func gray(_ image: CGImage) -> [UInt8] {
        let width = 94, height = 38
        var data = [UInt8](repeating: 0, count: width * height)
        data.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return data
    }

    private func attach(_ run: [(Double, CGImage)], number: Int) {
        let frames = run.count <= 24 ? run : (0..<24).map { run[$0 * (run.count - 1) / 23] }
        let size = CGSize(width: 380 * 3, height: 172 * CGFloat((frames.count + 2) / 3))
        let sheet = UIGraphicsImageRenderer(size: size).image { _ in
            UIColor.magenta.setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            for (index, frame) in frames.enumerated() {
                let origin = CGPoint(x: 380 * CGFloat(index % 3), y: 172 * CGFloat(index / 3))
                UIImage(cgImage: frame.1).draw(at: CGPoint(x: origin.x, y: origin.y + 20))
                (String(format: "%.2f s", frame.0) as NSString).draw(at: origin, withAttributes: [.font: UIFont.boldSystemFont(ofSize: 15), .foregroundColor: UIColor.white])
            }
        }
        let attachment = XCTAttachment(image: sheet)
        attachment.name = String(format: "bewegung-%02d", number)
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
