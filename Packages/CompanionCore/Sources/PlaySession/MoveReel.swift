import ChessDomain
import Foundation

/// Spielt die Züge einer Partie im Zeitraffer ab, den Höhepunkt in Zeitlupe, mit ruhiger Kamerafahrt.
/// Kennt nur Figuren, Zeit und Kamera. Wer es zeigt und was daneben steht, ist Sache des Aufrufers.
/// Jeder Zeitpunkt lässt sich für sich abfragen, damit Vorschau und Video genau gleich aussehen.
public struct MoveReel: Sendable {
    public struct Actor: Identifiable, Equatable, Sendable {
        public let id: Int
        public var piece: Piece
        /// Linie und Reihe, 0...7, unterwegs auch dazwischen.
        public var file: Double
        public var rank: Double
        /// Höhe über dem Brett in Feldern.
        public var lift = 0.0
        public var opacity = 1.0
        /// Der geschlagene König kippt um: 0 steht, 1 liegt, in Richtung `fallFile`, `fallRank`.
        public var fall = 0.0
        public var fallFile = 0.0
        public var fallRank = 0.0
    }

    /// `turn` und `tilt` in Grad: `turn` 0 blickt gerade von der Seite `bottom`, `tilt` 90 senkrecht von oben.
    public struct Camera: Equatable, Sendable {
        public var turn: Double
        public var tilt: Double
        /// Wie viel der Bildbreite das Brett einnimmt.
        public var width: Double
        /// Auf welcher Höhe die Mitte des Bretts steht, von -1 am unteren bis 1 am oberen Bildrand.
        public var middle: Double

        public init(turn: Double, tilt: Double, width: Double = 0.95, middle: Double = -0.03) {
            (self.turn, self.tilt, self.width, self.middle) = (turn, tilt, width, middle)
        }

        func moved(to other: Camera, by progress: Double) -> Camera {
            func mix(_ path: KeyPath<Camera, Double>) -> Double { self[keyPath: path] + (other[keyPath: path] - self[keyPath: path]) * progress }
            return Camera(turn: mix(\.turn), tilt: mix(\.tilt), width: mix(\.width), middle: mix(\.middle))
        }
    }

    public struct Style: Sendable {
        /// Ruhe vor dem ersten und nach dem letzten Zug. Vorn nur ein Atemzug: Wer in einem Chat zusieht, will gleich etwas sehen.
        public var opening = 0.45, closing = 4.4
        /// Dauer des Zeitraffers. Nur sehr lange Partien bekommen etwas mehr, höchstens `longestRun`.
        public var run = 7.0, longestRun = 10.0
        /// Mittleres Tempo je Halbzug, damit kurze Partien nicht hetzen.
        public var step = 0.24
        /// Um wie viel länger der erste Halbzug dauert als einer in der Mitte.
        public var easing = 1.1
        /// Die beiden Halbzüge vor der Zeitlupe bremsen ab.
        public var braking = [0.42, 0.75]
        public var slowMotion = 1.9
        /// Bewusst klein: Die Bewegung gibt Tiefe, soll aber nicht von den Zügen ablenken.
        /// Das Brett steht über der Mitte, sonst ist oben viel Luft und unten wird es am Text eng.
        public var from = Camera(turn: 28, tilt: 38, middle: 0.09), to = Camera(turn: 17, tilt: 48, middle: 0.09)
        /// Zum Schluss etwas steiler, damit sich die Figuren weniger verdecken, und höher, damit darunter Platz für das Ergebnis ist.
        /// So gedreht, dass nur die vordere rechte Ecke in dessen Fläche ragt.
        public var final = Camera(turn: 16, tilt: 53, width: 0.93, middle: 0.15)
        /// Nach dem letzten Zug: wann der König zu kippen beginnt und wann das Schlussbild.
        public var fall = 0.45, finale = 0.75
        public init() {}
    }

    public struct Frame: Equatable, Sendable {
        public var actors: [Actor]
        public var lastMove: ChessMove?
        /// Zugnummer wie auf dem Formular, 0 vor dem ersten Zug.
        public var number: Int
        /// König im Matt und wie stark sein Feld leuchtet.
        public var matedKing: Square?
        public var glow: Double
        public var camera: Camera
        /// Sekunden seit Beginn des Schlussbilds, davor 0, danach höchstens `finaleLength`.
        public var finale: Double
    }

    /// Danach steht alles still.
    public static let finaleLength = 1.5

    private struct Glide { var start: Double, duration: Double, from: Square, to: Square, becomes: Piece, height: Double }
    private struct Track { var id: Int, piece: Piece, home: Square, glides: [Glide] = [], leaves: Double? = nil, vanishes = 0.0 }

    public let bottom: Side
    public let style: Style
    /// Wann der Höhepunkt beginnt und wann das letzte Bild der Partie steht.
    public let climax: Double
    public let settled: Double
    public let duration: Double
    /// Ab hier ist das ganze Schlussbild zu sehen und bewegt sich nicht mehr.
    public var still: Double { settled + style.finale + Self.finaleLength }

    private var tracks: [Track]
    private let beats: [(start: Double, move: ChessMove, number: Int)]
    private let king: (id: Int, square: Square, file: Double, rank: Double, isMated: Bool)?

    /// `highlight`: Index des Halbzugs in Zeitlupe, ohne Angabe der letzte. `falls`: Dieser König kippt am Ende um.
    public init(game: ChessGame, bottom: Side = .white, highlight: Int? = nil, falls: Side? = nil, style: Style = Style()) {
        self.bottom = bottom
        self.style = style
        let plies = game.moves
        let peak = min(max(highlight ?? plies.count - 1, 0), max(plies.count - 1, 0))

        // Zeiten: ruhig los, in der Mitte am schnellsten, zwei Züge zum Abbremsen, Zeitlupe, danach zügig zu Ende.
        let approach = min(2, peak), early = peak - approach
        let run = min(style.step * Double(early), style.run + 0.04 * Double(max(early - 30, 0)), style.longestRun)
        let weights = (0..<early).map { 1 + style.easing * (1 - Self.smooth(Double($0) / Double(max(early - 1, 1)) / 0.4)) }
        let unit = run / max(weights.reduce(0, +), 1), rest = plies.count - peak - 1
        let after = min(style.step, 3 / Double(max(rest, 1)))
        var clock = style.opening, starts: [Double] = [], glides: [Double] = []
        for ply in plies.indices {
            switch ply {
            case ..<early:
                let step = unit * weights[ply]
                starts.append(clock); glides.append(max(step * 0.85, 0.2)); clock += step
            case ..<peak:
                let step = style.braking[ply == peak - 1 ? 1 : 0]
                starts.append(clock); glides.append(step * 0.75); clock += step
            case peak: starts.append(clock); glides.append(style.slowMotion); clock += style.slowMotion + (rest > 0 ? 0.5 : 0)
            default: starts.append(clock); glides.append(max(after * 0.85, 0.2)); clock += after
            }
        }
        climax = plies.isEmpty ? style.opening : starts[peak]
        settled = zip(starts, glides).map { $0 + $1 }.max() ?? style.opening
        duration = settled + style.closing

        // Wege: Jede Figur bekommt ihre Strecken, geschlagene den Zeitpunkt, zu dem sie verschwindet.
        var tracker = PieceTracker(Placement(fen: game.startFEN) ?? .empty)
        var tracks = tracker.tokens.map { Track(id: $0.id, piece: $0.piece, home: $0.square) }
        for (ply, move) in plies.enumerated() {
            let before = tracker.tokens
            tracker.update(to: Placement(fen: move.fenAfter) ?? .empty)
            let after = Dictionary(uniqueKeysWithValues: tracker.tokens.map { ($0.id, $0) })
            let isCastling = before.contains { $0.piece.kind == .king && abs($0.square.file - (after[$0.id]?.square.file ?? $0.square.file)) == 2 }
            for token in before {
                guard let index = tracks.firstIndex(where: { $0.id == token.id }) else { continue }
                guard let now = after[token.id] else {
                    tracks[index].leaves = starts[ply] + glides[ply] * 0.55
                    tracks[index].vanishes = max(glides[ply] * 0.35, 0.08)
                    continue
                }
                guard now.square != token.square else { continue }
                if let last = tracks[index].glides.indices.last {
                    // Zieht dieselbe Figur gleich wieder, muss sie vorher angekommen sein.
                    let room = starts[ply] - tracks[index].glides[last].start
                    tracks[index].glides[last].duration = min(tracks[index].glides[last].duration, room)
                }
                let height = Self.height(of: token.piece.kind, isCastling: isCastling, isSlow: ply == peak)
                tracks[index].glides.append(Glide(start: starts[ply], duration: glides[ply], from: token.square, to: now.square, becomes: now.piece, height: height))
            }
        }
        self.tracks = tracks
        beats = zip(starts, plies).map { ($0, $1.move, $1.number) }

        if let falls, let token = tracker.tokens.first(where: { $0.piece == Piece(falls, .king) }) {
            let direction = Self.freeDirection(around: token.square, in: Set(tracker.tokens.map(\.square)))
            let isMated = game.checkedKing == token.square && game.outcome?.winner == falls.opposite
            king = (token.id, token.square, direction?.file ?? 0, direction?.rank ?? 0, isMated)
        } else {
            king = nil
        }
    }

    public func frame(at time: Double) -> Frame {
        let current = beats.last { $0.start <= time }
        var actors = tracks.compactMap { actor($0, at: time) }
        var glow = 0.0
        if let king {
            glow = king.isMated ? Self.smooth((time - settled) / 0.3) : 0
            if king.file != 0 || king.rank != 0, let index = actors.firstIndex(where: { $0.id == king.id }) {
                actors[index].fall = Self.topple((time - settled - style.fall) / 0.6)
                (actors[index].fallFile, actors[index].fallRank) = (king.file, king.rank)
            }
        }
        return Frame(actors: actors, lastMove: current?.move, number: current?.number ?? 0, matedKing: king?.isMated == true ? king?.square : nil, glow: glow, camera: camera(at: time),
                     finale: min(max(time - settled - style.finale, 0), Self.finaleLength))
    }

    /// Fährt von Anfang an, steht in der Zeitlupe und macht mit dem kippenden König Platz für das Schlussbild.
    private func camera(at time: Double) -> Camera {
        style.from.moved(to: style.to, by: Self.smooth(time / max(climax, 0.01)))
            .moved(to: style.final, by: Self.smooth(time - settled - style.finale + 0.25))
    }

    private func actor(_ track: Track, at time: Double) -> Actor? {
        var actor = Actor(id: track.id, piece: track.piece, file: Double(track.home.file), rank: Double(track.home.rank))
        if let leaves = track.leaves {
            actor.opacity = 1 - min(max((time - leaves) / track.vanishes, 0), 1)
            if actor.opacity == 0 { return nil }
        }
        guard let glide = track.glides.last(where: { $0.start <= time }) else { return actor }
        let progress = Self.smooth((time - glide.start) / max(glide.duration, 0.001))
        actor.file = Double(glide.from.file) + Double(glide.to.file - glide.from.file) * progress
        actor.rank = Double(glide.from.rank) + Double(glide.to.rank - glide.from.rank) * progress
        actor.lift = glide.height * sin(.pi * progress)
        // Umgewandelt wird erst auf dem Zielfeld.
        if progress >= 1 { actor.piece = glide.becomes } else if let before = track.glides.last(where: { $0.start < glide.start }) { actor.piece = before.becomes }
        return actor
    }

    /// Springer heben über andere hinweg, bei der Rochade der Turm über den König. Alle anderen streifen fast das Brett.
    private static func height(of kind: PieceKind, isCastling: Bool, isSlow: Bool) -> Double {
        if kind == .rook, isCastling { return 1.9 }
        return kind == .knight ? 1.2 : isSlow ? 0.5 : 0.15
    }

    /// Wohin der König fallen kann, ohne eine andere Figur zu treffen. Er ist fast zwei Felder lang.
    private static func freeDirection(around square: Square, in occupied: Set<Square>) -> (file: Double, rank: Double)? {
        func isFree(_ file: Int, _ rank: Int) -> Bool { Square(file: file, rank: rank).map { !occupied.contains($0) } ?? false }
        let directions = [(1, 0), (-1, 0), (1, 1), (-1, 1), (1, -1), (-1, -1), (0, 1), (0, -1)]
        let free = directions.filter { isFree(square.file + $0.0, square.rank + $0.1) }
        let best = free.first { isFree(square.file + 2 * $0.0, square.rank + 2 * $0.1) } ?? free.first { $0.0 != 0 && $0.1 != 0 }
        return best.map { (file, rank) in
            let length = Double(file * file + rank * rank).squareRoot()
            return (Double(file) / length, Double(rank) / length)
        }
    }

    static func smooth(_ value: Double) -> Double {
        let t = min(max(value, 0), 1)
        return t * t * t * (t * (6 * t - 15) + 10)
    }

    /// Kippt erst langsam, dann schnell, und federt einmal kurz nach.
    static func topple(_ value: Double) -> Double {
        let t = min(max(value, 0), 1)
        return t < 0.72 ? (t / 0.72) * (t / 0.72) : 1 - 0.05 * sin(.pi * (t - 0.72) / 0.28)
    }
}
