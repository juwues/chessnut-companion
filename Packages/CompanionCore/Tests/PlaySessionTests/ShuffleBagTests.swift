import PlaySession
import Testing

@Suite struct ShuffleBagTests {
    @Test func everythingComesOnceBeforeAnythingRepeats() {
        var bag = ShuffleBag([1, 2, 3, 4])
        for _ in 0..<50 { #expect(Set((0..<4).compactMap { _ in bag.next() }) == [1, 2, 3, 4]) }
    }

    @Test func nothingComesTwiceInARow() {
        var bag = ShuffleBag([1, 2, 3])
        var last: Int?
        for _ in 0..<300 {
            let next = bag.next()
            #expect(next != nil && next != last)
            last = next
        }
    }

    @Test func orderVaries() {
        let orders = Set((0..<60).map { _ in
            var bag = ShuffleBag([1, 2, 3])
            return (0..<3).compactMap { _ in bag.next() }
        })
        #expect(orders.count > 1)
    }

    @Test func fewElements() {
        var empty = ShuffleBag<Int>([]), single = ShuffleBag([7])
        #expect(empty.next() == nil)
        #expect(single.next() == 7)
        #expect(single.next() == 7)
    }
}
