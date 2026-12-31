import Foundation
import Testing
@testable import PlaySession

private func release(_ version: String, teaser: String? = nil) -> Release {
    Release(version: AppVersion(version)!, teaser: teaser, highlights: teaser == nil ? [] : [.init(feature: .film, title: "Film", text: "Ein Satz.")])
}

/// P24: was die App nach einem Update meldet.
@Suite struct ReleaseTests {
    private let releases = [
        release("1.2", teaser: "etwas"), release("1.1.1"), release("1.1", teaser: "der Film"), release("1.0"),
    ]
    private let calendar = Calendar(identifier: .gregorian)
    private let monday = Date(timeIntervalSince1970: 1_797_600_000)

    private func version(_ text: String) -> AppVersion { AppVersion(text)! }
    private func day(_ number: Int) -> Date { calendar.date(byAdding: .day, value: number, to: monday)! }

    private func news(_ news: ReleaseNews, installed: String, day number: Int = 0) -> String? {
        news.release(for: version(installed), on: day(number), in: releases, calendar: calendar)?.version.description
    }

    // MARK: - Versionsnummer

    @Test func readsAndComparesVersions() {
        #expect(version("0.2") == version("0.2.0"))
        #expect(version("1.9") < version("1.10"))
        #expect(version("1.1") < version("1.1.1"))
        #expect(version("1.1.9") < version("2.0"))
        #expect(version("0.2.0").description == "0.2")
        #expect(version("1.0.1").description == "1.0.1")
        for text in ["", "1.", "1.a", "1.2.3.4", "-1.0"] { #expect(AppVersion(text) == nil) }
    }

    // MARK: - Wann die Startseite etwas meldet

    @Test func nothingIsNewAfterInstalling() {
        #expect(news(ReleaseNews(settled: version("1.1")), installed: "1.1") == nil)
    }

    @Test func updateIsAnnounced() {
        #expect(news(ReleaseNews(settled: version("1.0")), installed: "1.1") == "1.1")
    }

    /// Wer von einer Fassung kommt, die sich noch nichts gemerkt hat.
    @Test func updateFromTheTimeBefore() {
        #expect(news(ReleaseNews(settled: nil), installed: "1.1") == "1.1")
    }

    @Test func fixesStaySilent() {
        #expect(news(ReleaseNews(settled: version("1.1")), installed: "1.1.1") == nil)
    }

    /// 1.1 übersprungen und gleich 1.1.1 geladen.
    @Test func skippedVersionIsStillAnnounced() {
        #expect(news(ReleaseNews(settled: version("1.0")), installed: "1.1.1") == "1.1")
    }

    @Test func onlyTheLatestOfSeveral() {
        #expect(news(ReleaseNews(settled: version("1.0")), installed: "1.2") == "1.2")
    }

    /// Der Text zur nächsten Version darf vorher schon dastehen.
    @Test func neverAnnouncesWhatIsNotInstalled() {
        #expect(news(ReleaseNews(settled: version("1.0")), installed: "1.0") == nil)
    }

    // MARK: - Wann sie wieder geht

    @Test func settledNewsAreOver() {
        var state = ReleaseNews(settled: version("1.0"))
        state.settle(version("1.1.1"))
        #expect(news(state, installed: "1.1.1") == nil)
        #expect(news(state, installed: "1.2") == "1.2")
        #expect(!state.knowsPlace)
    }

    @Test func dismissingTellsThePlaceOnce() {
        var state = ReleaseNews(settled: version("1.0"))
        state.dismiss(version("1.1"))
        #expect(news(state, installed: "1.1") == nil)
        #expect(state.knowsPlace)
    }

    /// Es zählen Tage, an denen man die Zeile sah, nicht Tage seit dem Update.
    @Test func goesAfterThreeDaysOfSeeingIt() throws {
        var state = ReleaseNews(settled: version("1.0"))
        for number in [0, 0, 5, 9] {
            let release = try #require(state.release(for: version("1.1"), on: day(number), in: releases, calendar: calendar))
            state.saw(release, on: day(number), calendar: calendar)
        }
        // Am dritten Tag bleibt sie bis zum Abend.
        #expect(news(state, installed: "1.1", day: 9) == "1.1")
        #expect(news(state, installed: "1.1", day: 10) == nil)
        // Die nächste Version fängt von vorn an.
        #expect(news(state, installed: "1.2", day: 10) == "1.2")
    }

    @Test func survivesRestart() throws {
        var state = ReleaseNews(settled: version("1.0"))
        state.saw(releases[2], on: monday, calendar: calendar)
        #expect(try JSONDecoder().decode(ReleaseNews.self, from: JSONEncoder().encode(state)) == state)
    }

    // MARK: - Texte

    /// Keine Version ohne Text: Er fehlte sonst in der App, und niemand merkte es.
    @Test func currentVersionHasText() throws {
        var root = URL(filePath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        let config = try String(contentsOf: root.appending(path: "Config/App.xcconfig"), encoding: .utf8)
        let line = try #require(config.split(separator: "\n").first { $0.hasPrefix("MARKETING_VERSION") })
        let current = try #require(AppVersion(line.split(separator: "=")[1].trimmingCharacters(in: .whitespaces)))
        #expect(Release.all.contains { $0.version == current }, "Zu Version \(current) fehlt der Eintrag in Release.all")
    }

    @Test func textsAreShortAndComplete() {
        #expect(Release.all.map(\.version) == Release.all.map(\.version).sorted(by: >))
        for release in Release.all {
            #expect(release.highlights.count <= 3)
            #expect((release.teaser == nil) == release.highlights.isEmpty)
            #expect(!release.highlights.isEmpty || !release.others.isEmpty)
            for text in release.highlights.map(\.text) + release.others { #expect(text.hasSuffix(".") && text.count <= 140) }
        }
    }

    @Test func countsFurtherNews() {
        var release = releases[0]
        #expect(release.furtherNews == nil)
        release.highlights += release.highlights
        #expect(release.furtherNews == "und eine weitere Neuerung")
        release.highlights.append(release.highlights[0])
        #expect(release.furtherNews == "und zwei weitere Neuerungen")
    }
}
