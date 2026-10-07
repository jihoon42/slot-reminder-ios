import APIClient
import Foundation
import Testing

@testable import SlotRemind

/// The feed types (docs/app-ios.md §4): the conversion from the generated schema, the `webcal` link, and the words.
@Suite("Feed model")
struct FeedModelTests {
    @Test("a feed converts with every flag, and a missing flag takes the spec's default")
    func conversion() throws {
        let feeds = try Fixtures.decode([Components.Schemas.Feed].self, from: "feeds").map(
            Feed.init)
        #expect(feeds.map(\.id) == [11, 12])
        #expect(
            feeds[0].includesEvaluations && feeds[0].includesSlots && !feeds[0].includesTimetable
                && !feeds[0].includesPersonal)
        #expect(
            feeds[1].includesEvaluations && !feeds[1].includesSlots && feeds[1].includesTimetable
                && feeds[1].includesPersonal)
        #expect(feeds[0].lastFetchedAt != nil && feeds[1].lastFetchedAt == nil)

        let bare = Feed(
            Components.Schemas.Feed(
                value1: .init(), value2: .init(id: 1, created_at: Date(timeIntervalSince1970: 0), last_fetched_at: nil))
        )
        #expect(bare.includesEvaluations && bare.includesSlots && !bare.includesTimetable && !bare.includesPersonal)
    }

    @Test("the input sends every flag, and a feed of nothing is known as such")
    func input() {
        let input = FeedInput(
            includeEvaluations: false, includeSlots: true, includeTimetable: false, includePersonal: true)
        let schema = Components.Schemas.FeedInput(input)
        #expect(schema.include_evaluations == false && schema.include_slots == true)
        #expect(schema.include_timetable == false && schema.include_personal == true)
        #expect(FeedInput().includesSomething)
        #expect(!FeedInput(includeEvaluations: false, includeSlots: false).includesSomething)
    }

    @Test("the created feed carries its URL once; a URL that is not one is refused")
    func created() throws {
        let schema = try Fixtures.decode(Components.Schemas.FeedCreated.self, from: "feed-created")
        let created = try #require(FeedCreated(schema))
        #expect(created.feed.id == 13)
        #expect(created.url.absoluteString == "https://api.example.com/v1/feeds/fixture-feed-token.ics")
        #expect(FeedCreated(.init(feed: schema.feed, url: "")) == nil)
    }

    static let webcalCases: [(url: String, expected: String?)] = [
        ("https://api.slotremind.com/v1/feeds/abc_-123.ics", "webcal://api.slotremind.com/v1/feeds/abc_-123.ics"),
        ("http://localhost:8080/v1/feeds/t.ics", "webcal://localhost:8080/v1/feeds/t.ics"),
        ("HTTPS://Example.com/x.ics", "webcal://Example.com/x.ics"),
        ("ftp://example.com/x.ics", nil),
        ("slotreminder://auth?code=x", nil),
    ]

    @Test("https becomes webcal, which iOS opens as a calendar subscription", arguments: webcalCases)
    func webcal(url: String, expected: String?) throws {
        let link = FeedLinks.webcal(from: try #require(URL(string: url)))
        #expect(link?.absoluteString == expected)
    }

    @Test("the row names what a feed includes, when it was made and when it was last read")
    func words() throws {
        let en = Locale(identifier: "en_US")
        let feeds = try Fixtures.decode([Components.Schemas.Feed].self, from: "feeds").map(
            Feed.init)
        #expect(FeedText.includes(feeds[0], locale: en) == "Evaluations, Open slots")
        #expect(FeedText.includes(feeds[1], locale: en) == "Evaluations, Classes, Events")
        let nothing = Feed(
            id: 1, createdAt: feeds[0].createdAt, lastFetchedAt: nil, includesEvaluations: false, includesSlots: false,
            includesTimetable: false, includesPersonal: false)
        #expect(FeedText.includes(nothing, locale: en) == "Nothing")
        #expect(FeedText.created(feeds[0].createdAt, locale: en) == "Created Sep 20, 2026")
        let now = Date(timeIntervalSince1970: 1_791_342_000)  // 2026-10-07T03:00:00Z
        #expect(FeedText.lastFetched(feeds[0].lastFetchedAt, now: now, locale: en) == "Last read 20 minutes ago")
        #expect(FeedText.lastFetched(nil, now: now, locale: en) == "Not read by a calendar yet")
        #expect(FeedCreateForm.message(for: .serviceUnavailable) == "This server does not provide calendar feeds.")
        #expect(
            FeedCreateForm.message(for: .validation(["feeds": "x"])) == "You already have 20 feeds. Revoke one first.")
        #expect(FeedCreateForm.message(for: .network) == APIFailure.network.message)
    }
}
