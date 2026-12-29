import Foundation
import Testing
@testable import PlaySession

struct BoardSizingTests {
    /// iPhone 13 mini zwischen Kopfleiste und Werkzeugen.
    private let small = CGSize(width: 375, height: 606)

    @Test func playingAlwaysTakesTheFullWidth() {
        #expect(BoardSizing.playing.width(in: small, beside: 100) == 367)
        #expect(BoardSizing.playing.width(in: small, beside: 500) == 367)
    }

    /// Nur das Gerät entscheidet, nicht die Länge des Textes.
    @Test func talkingKeepsItsSize() {
        let large = CGSize(width: 440, height: 746)
        for taken in [100, 300, 600] as [CGFloat] {
            #expect(abs(BoardSizing.talking.width(in: small, beside: taken) - 256.9) < 0.01)
            #expect(BoardSizing.talking.width(in: large, beside: taken) == 432)
        }
    }

    @Test func sharingKnowsOnlyTwoSizes() {
        let widths = stride(from: 0, through: 600, by: 20).map { BoardSizing.sharing.width(in: small, beside: CGFloat($0)) }
        #expect(Set(widths.map { ($0 * 10).rounded() }) == [3670, 2569])
        // Mehr Text macht das Brett nie wieder größer.
        #expect(widths == widths.sorted(by: >))
    }

    @Test func aShortHintLeavesTheBoardAsItIs() {
        #expect(BoardSizing.sharing.width(in: small, beside: 180) == 367)
    }

    @Test func atTheBoardItFillsWhatTheHeadlineLeaves() {
        #expect(BoardSizing.atBoard.width(in: small, beside: 0) == 367 * 0.8)
        #expect(BoardSizing.atBoard.width(in: small, beside: 356) == 250)
        #expect(BoardSizing.atBoard.width(in: small, beside: 600) == 367 * 0.5)
    }

    @Test func theFinalPositionIsAsWideAsTheButtons() {
        #expect(BoardSizing.over.width(in: small, beside: 200) == 343)
        #expect(BoardSizing.over.width(in: small, beside: 306) == 300)
    }
}
