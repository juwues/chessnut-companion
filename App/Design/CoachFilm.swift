import ImageIO
import SwiftUI

/// Die gerenderten Filme von Jess aus `scripts/coach-figure.py`. Jeder beginnt beim selben Bild mit geschlossenen Augen und endet in
/// seiner Miene. So geht jede Miene mit einem Blinzeln in jede andere über. `glance` lässt beim Überlegen den Blick wandern.
enum CoachFilm: String, CaseIterable, Sendable {
    case calm, thinking, pleased, concerned, surprised, glance

    /// Bilder je Sekunde.
    static let rate = 30.0
    /// Größe eines Bildes, steht auch im Skript. Der Kreis ist so breit wie das Bild, darüber ist Platz für die Ohren.
    static let frame = CGSize(width: 288, height: 346)

    /// Alle Bilder in ihrer Reihenfolge, beim ersten Mal wenige Millisekunden Arbeit.
    @MainActor var frames: [CGImage] {
        if let known = Self.cache.object(forKey: rawValue as NSString) { return known.images }
        guard let url = Bundle.main.url(forResource: "jess-\(rawValue)", withExtension: "heic"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let strip = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        else {
            assertionFailure("Film \(rawValue) fehlt")
            return []
        }
        let width = Int(Self.frame.width)
        let images = (0..<strip.width / width).compactMap { strip.cropping(to: CGRect(x: $0 * width, y: 0, width: width, height: strip.height)) }
        Self.cache.setObject(Strip(images), forKey: rawValue as NSString, cost: strip.bytesPerRow * strip.height)
        return images
    }

    private final class Strip {
        let images: [CGImage]
        init(_ images: [CGImage]) { self.images = images }
    }

    /// Gibt von selbst Speicher frei, wenn iOS ihn braucht.
    @MainActor private static let cache = NSCache<NSString, Strip>()
}

/// Ein einzelnes Bild aus einem Film.
struct CoachShot: Equatable, Sendable {
    var film: CoachFilm
    var index: Int

    /// Das letzte Bild, die fertige Miene.
    @MainActor static func rest(_ mood: CoachMood) -> CoachShot { CoachShot(film: mood.film, index: mood.film.frames.count - 1) }

    /// Der Weg von hier in eine andere Miene: in drei Bildern die Augen zu, dann der Film der neuen. Ist es schon ihr Film, läuft er nur zu Ende.
    @MainActor func path(to mood: CoachMood) -> [CoachShot] {
        let film = mood.film, last = film.frames.count - 1
        guard self.film != film else { return index < last ? (index + 1...last).map { CoachShot(film: film, index: $0) } : [] }
        // Die Blicke enden in derselben Haltung wie das Überlegen, dort geht es weiter.
        let own = self.film == .glance ? CoachFilm.thinking : self.film
        if own == film { return stride(from: index - 1, through: 1, by: -1).map { CoachShot(film: .glance, index: $0) } + [.rest(mood)] }
        // Ist der Blick gerade woanders, spränge er bei offenen Augen zurück. Dann schließt das Lid sofort und verdeckt es.
        let steps = self.film != .glance ? [5, 3, 1].filter { $0 < index } : index > 2 ? [1] : [5, 3, 1]
        let closing = steps.map { CoachShot(film: own, index: $0) }
        // Einen Takt länger zu, sonst nimmt man das Blinzeln kaum wahr.
        return closing + [CoachShot(film: film, index: 0)] + (0...max(last, 0)).map { CoachShot(film: film, index: $0) }
    }
}

/// Jess auf rundem Grund. Unten schneidet der Kreis die Figur ab, oben ragen nur die Ohren heraus.
struct CoachPortrait: View {
    var shot: CoachShot
    var size: CGFloat

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isOnMain) private var isOnMain

    /// Zart abgesetzt auf hellem Grund.
    private static let light = LinearGradient(colors: [Color(red: 0xE6 / 255, green: 0xE4 / 255, blue: 0xDE / 255),
                                                       Color(red: 0xD2 / 255, green: 0xCF / 255, blue: 0xC7 / 255)],
                                              startPoint: .top, endPoint: .bottom)
    /// Gedämpft auf dunklem Grund. Klar dunkler als das Gesicht, dazwischen verschwimmen beide.
    private static let dimmed = LinearGradient(colors: [Color(red: 0xA0 / 255, green: 0x9B / 255, blue: 0x90 / 255),
                                                        Color(red: 0x88 / 255, green: 0x83 / 255, blue: 0x7A / 255)],
                                               startPoint: .top, endPoint: .bottom)

    var body: some View {
        Circle()
            // Die Hauptaktion ist im Dunkeln hell und im Hellen dunkel.
            .fill((colorScheme == .dark) != isOnMain ? Self.dimmed : Self.light)
            .frame(width: size, height: size)
            .overlay(alignment: .bottom) {
                let frames = shot.film.frames
                if frames.indices.contains(shot.index) {
                    Image(decorative: frames[shot.index], scale: 1)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: size, height: size * CoachFilm.frame.height / CoachFilm.frame.width)
                        .clipShape(Window())
                }
            }
            // Als ein Bild, sonst schiene beim Überblenden der Grund durch die Figur.
            .compositingGroup()
    }

    /// Obere Hälfte offen, untere Hälfte rund.
    private struct Window: Shape {
        func path(in rect: CGRect) -> Path {
            Path {
                $0.addRect(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height - rect.width / 2))
                $0.addArc(center: CGPoint(x: rect.midX, y: rect.maxY - rect.width / 2), radius: rect.width / 2,
                          startAngle: .zero, endAngle: .degrees(180), clockwise: false)
            }
        }
    }
}
