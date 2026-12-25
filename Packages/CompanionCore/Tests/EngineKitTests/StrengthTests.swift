import EngineKit
import Testing

@Suite struct StrengthTests {
    /// Die vier Stufen der Einführung tragen vier verschiedene Namen.
    @Test(arguments: [(600, StrengthLevel.beginner), (800, .beginner), (999, .beginner), (1000, .casual), (1200, .casual), (1500, .hobby),
                      (1600, .hobby), (2000, .club), (2200, .tournament), (2600, .tournament), (2601, .grandmaster), (3190, .grandmaster)])
    func names(elo: Int, level: StrengthLevel) { #expect(StrengthLevel(elo: elo) == level) }

    @Test func endsOfTheSlider() {
        #expect(StrengthLevel(elo: StrengthScale.maia.value(at: StrengthScale.maia.positions.lowerBound)) == .beginner)
        #expect(StrengthLevel(elo: StrengthScale.maia.value(at: StrengthScale.maia.positions.upperBound)) == .tournament)
        #expect(StrengthScale.stockfish.value(at: StrengthScale.stockfish.positions.lowerBound) == 1320)
        #expect(StrengthScale.stockfish.value(at: StrengthScale.stockfish.positions.upperBound) == nil)
    }

    @Test func snapsToHundreds() {
        #expect(StrengthScale.maia.value(at: 1437) == 1400)
        #expect(StrengthScale.stockfish.value(at: 1330) == 1320)
        #expect(StrengthScale.stockfish.value(at: 1370) == 1400)
        #expect(StrengthScale.stockfish.value(at: 3140) == 3100)
        #expect(StrengthScale.stockfish.value(at: 3160) == nil)
    }

    /// Von Hand eingegebene Werte bleiben genau so stehen.
    @Test func keepsTypedValues() {
        #expect(StrengthScale.maia.clamped(1437) == 1437)
        #expect(StrengthScale.maia.position(of: 1437) == 1437)
        #expect(StrengthScale.stockfish.clamped(3190) == 3190)
    }

    @Test func outsideTheRange() {
        #expect(StrengthScale.maia.clamped(100) == 600)
        #expect(StrengthScale.maia.clamped(2900) == 2600)
        #expect(StrengthScale.maia.clamped(nil) == 2600)
        #expect(StrengthScale.stockfish.clamped(800) == 1320)
        #expect(StrengthScale.stockfish.clamped(nil) == nil)
    }

    @Test func stepsThroughTheWholeRange() {
        for scale in [StrengthScale.maia, .stockfish] {
            var value: Int? = scale.elo.lowerBound, up = [value]
            while scale.stronger(than: value) != value { value = scale.stronger(than: value); up.append(value) }
            var down = [value]
            while scale.weaker(than: value) != value { value = scale.weaker(than: value); down.append(value) }
            #expect(up == down.reversed())
            #expect(value == scale.elo.lowerBound)
        }
        #expect(StrengthScale.maia.stronger(than: 1437) == 1500)
    }
}
