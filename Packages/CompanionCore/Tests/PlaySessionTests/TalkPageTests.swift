import Testing
@testable import PlaySession

struct TalkPageTests {
    @Test func everythingStaysWhileItFits() {
        var page = TalkPage()
        for count in 0...4 { page.update(count: count, fits: true) }
        #expect(page.first == 0)
    }

    @Test func onlyTheNewestStaysWhenTheBoardWouldLeave() {
        var page = TalkPage()
        page.update(count: 2, fits: true)
        page.update(count: 3, fits: false)
        #expect(page.first == 2)
    }

    /// Auch wenn wieder Platz ist, etwa weil die Fragen darunter weg sind.
    @Test func olderMessagesDoNotComeBack() {
        var page = TalkPage()
        page.update(count: 3, fits: false)
        page.update(count: 3, fits: true)
        #expect(page.first == 2)
        page.update(count: 4, fits: true)
        #expect(page.first == 2, "Die nächste kommt darunter, solange beide passen")
        page.update(count: 5, fits: false)
        #expect(page.first == 4)
    }

    /// Bei sehr großer Schrift passt auch eine Nachricht allein nicht. Sie bleibt trotzdem stehen.
    @Test func theNewestNeverLeaves() {
        var page = TalkPage()
        for _ in 0..<3 { page.update(count: 1, fits: false) }
        #expect(page.first == 0)
        for _ in 0..<3 { page.update(count: 2, fits: false) }
        #expect(page.first == 1)
    }

    @Test func aNewTalkStartsFromTheBeginning() {
        var page = TalkPage()
        page.update(count: 4, fits: false)
        page.update(count: 0, fits: true)
        #expect(page.first == 0)
        page.update(count: 4, fits: false)
        page.update(count: 1, fits: true)
        #expect(page.first == 0)
    }
}
