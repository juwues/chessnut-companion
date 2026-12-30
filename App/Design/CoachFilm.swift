import ImageIO
import SwiftUI

/// Die gerenderten Filme von Jess aus `scripts/coach-figure.py`. Jeder beginnt beim selben Bild mit geschlossenen Augen und endet in
/// seiner Miene. So geht jede Miene mit einem Blinzeln in jede andere über. `glance` lässt beim Überlegen den Blick wandern.
/// Die übrigen sind kleine Szenen, die ruhig beginnen und enden, siehe `CoachScene`.
enum CoachFilm: String, CaseIterable, Sendable {
    case calm, thinking, pleased, concerned, surprised, glance
    case look, wink, brows, breath, snort, water, pawn, shades

    /// Bilder je Sekunde.
    static let rate = 30.0
    /// Größe eines Bildes, steht auch im Skript. Der Kreis ist so breit wie das Bild, darüber ist Platz für die Ohren.
    static let frame = CGSize(width: 288, height: 346)

    /// Alle Bilder in ihrer Reihenfolge, beim ersten Mal wenige Millisekunden Arbeit. In der letzten von mehreren Zeilen können leere folgen.
    @MainActor var frames: [CGImage] {
        if let known = Self.cache.object(forKey: rawValue as NSString) { return known.images }
        guard let sheet = Self.sheet(rawValue) else {
            assertionFailure("Film \(rawValue) fehlt")
            return []
        }
        return keep(sheet)
    }

    /// Lädt einen langen Film abseits der Oberfläche, bevor er beginnt.
    @MainActor func prepare() async {
        guard Self.cache.object(forKey: rawValue as NSString) == nil, let sheet = await Self.sheetInBackground(rawValue) else { return }
        _ = keep(sheet)
    }

    private nonisolated static func sheet(_ name: String) -> CGImage? {
        guard let url = Bundle.main.url(forResource: "jess-\(name)", withExtension: "heic"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }

    private nonisolated static func sheetInBackground(_ name: String) async -> sending CGImage? { sheet(name) }

    @MainActor private func keep(_ sheet: CGImage) -> [CGImage] {
        let width = Int(Self.frame.width), height = Int(Self.frame.height)
        let images = (0..<sheet.height / height).flatMap { row in
            (0..<sheet.width / width).compactMap { sheet.cropping(to: CGRect(x: $0 * width, y: row * height, width: width, height: height)) }
        }
        Self.cache.setObject(Strip(images), forKey: rawValue as NSString, cost: sheet.bytesPerRow * sheet.height)
        return images
    }

    private final class Strip {
        let images: [CGImage]
        init(_ images: [CGImage]) { self.images = images }
    }

    /// Gibt von selbst Speicher frei, wenn iOS ihn braucht.
    @MainActor private static let cache = {
        let cache = NSCache<NSString, Strip>()
        // Reicht für alle Mienen und zwei, drei Szenen.
        cache.totalCostLimit = 100_000_000
        return cache
    }()
}

/// Ein einzelnes Bild aus einem Film.
struct CoachShot: Equatable, Sendable {
    var film: CoachFilm
    var index: Int

    /// Das letzte Bild, die fertige Miene. Nur für Filme, die eine Miene zeigen.
    @MainActor static func rest(_ mood: CoachMood) -> CoachShot { CoachShot(film: mood.film, index: mood.film.frames.count - 1) }

    /// Der Weg von hier in eine andere Miene: in drei Bildern die Augen zu, dann der Film der neuen. Ist es schon ihr Film, läuft er nur zu Ende.
    @MainActor func path(to mood: CoachMood) -> [CoachShot] {
        let film = mood.film, last = film.frames.count - 1
        guard self.film != film else { return index < last ? (index + 1...last).map { CoachShot(film: film, index: $0) } : [] }
        // Eine Regung läuft ohne Pausen zum näheren Ende, denn beide Enden sind die ruhige Miene.
        if film == .calm, let habit = CoachScene.habits.first(where: { $0.film == self.film }), let end = habit.beats.last?.to {
            let way = end > index && end - index < index ? Array(index...end) : Array((0...index).reversed())
            return way.dropFirst().map { CoachShot(film: self.film, index: $0) } + [.rest(mood)]
        }
        // Mitten aus einer Überraschung gibt es keinen Rückweg. Dann schließt das Lid sofort und verdeckt den Sprung.
        if CoachScene.films.contains(self.film) { return [CoachShot(film: film, index: 1)] + (0...max(last, 0)).map { CoachShot(film: film, index: $0) } }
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

/// Eine kleine Szene auf der eigenen Seite von Jess. Sie beginnt und endet mit der ruhigen Miene, die selbst nicht im Film ist.
struct CoachScene: Equatable, Sendable {
    /// Bilder am Stück, danach bleibt das letzte so lange stehen.
    struct Beat: Equatable, Sendable {
        var from: Int
        var to: Int
        var pause = 0.0
    }

    var film: CoachFilm
    var beats: [Beat]
    /// Dieses Bild zeigt die Szene mit „Bewegung reduzieren“.
    var still: Int

    /// Regungen, die in Abständen von selbst kommen.
    static let habits = [
        CoachScene(film: .look, beats: [Beat(from: 0, to: 8, pause: 0.9), Beat(from: 9, to: 19, pause: 1.1), Beat(from: 20, to: 28)], still: 8),
        CoachScene(film: .wink, beats: [Beat(from: 0, to: 6, pause: 0.3), Beat(from: 5, to: 0)], still: 6),
        CoachScene(film: .brows, beats: [Beat(from: 0, to: 4, pause: 0.07), Beat(from: 3, to: 1), Beat(from: 2, to: 4, pause: 0.4), Beat(from: 3, to: 0)], still: 4),
        CoachScene(film: .breath, beats: [Beat(from: 0, to: 8, pause: 0.2), Beat(from: 9, to: 26)], still: 17),
    ]

    /// Was beim Antippen kommt.
    static let surprises = [
        CoachScene(film: .snort, beats: [Beat(from: 0, to: 8, pause: 0.2), Beat(from: 9, to: 34)], still: 17),
        CoachScene(film: .water, beats: [Beat(from: 0, to: 13, pause: 0.4), Beat(from: 14, to: 50, pause: 0.3), Beat(from: 51, to: 70)], still: 30),
        // Geknabbert wird mehrmals, erst danach fällt Jess auf, dass jemand zusieht.
        CoachScene(film: .pawn, beats: [Beat(from: 0, to: 13, pause: 0.3), Beat(from: 14, to: 23, pause: 0.6), Beat(from: 24, to: 50), Beat(from: 45, to: 50), Beat(from: 45, to: 50),
                                        Beat(from: 51, to: 58, pause: 0.8), Beat(from: 59, to: 71, pause: 0.5), Beat(from: 72, to: 85)], still: 57),
        CoachScene(film: .shades, beats: [Beat(from: 0, to: 19, pause: 0.6), Beat(from: 20, to: 24, pause: 0.2), Beat(from: 25, to: 29, pause: 0.4), Beat(from: 30, to: 43)], still: 19),
    ]

    static let films = Set((habits + surprises).map(\.film))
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
