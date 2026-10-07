import Foundation
import Testing

@testable import SlotRemind

/// Which server locale the device's language becomes (docs/app-ios.md §8).
@Suite("LocaleSync")
struct LocaleSyncTests {
    static let mappingCases: [(languages: [String], expected: ServerLocale?)] = [
        (["ko-KR"], .ko),
        (["ko"], .ko),
        (["fr-CA", "en-US"], .fr),
        (["en-GB"], .en),
        (["pt-BR"], .pt),
        (["pt_PT"], .pt),
        (["FR-fr"], .fr),
        (["zh-Hans-CN", "ko-KR"], nil),
        (["de-DE"], nil),
        ([], nil),
        ([" ja-JP "], nil),
        (["  en "], .en),
    ]

    @Test("the first preferred language decides: its language code, if the server has it", arguments: mappingCases)
    func mapping(languages: [String], expected: ServerLocale?) {
        #expect(LocaleSync.serverLocale(forPreferredLanguages: languages) == expected)
    }

    @Test("updateMe is wanted only when the device's language is one the server has and not the one in use")
    func wanted() {
        let user = User(
            id: 1, login: "student", displayName: nil, imageURL: nil, campusID: 78, timeZoneIdentifier: "Asia/Seoul",
            locale: .ko, isDemo: false, createdAt: Date(timeIntervalSince1970: 0))
        #expect(LocaleSync.wanted(for: user, preferredLanguages: ["fr-FR"]) == .fr)
        #expect(LocaleSync.wanted(for: user, preferredLanguages: ["ko-KR"]) == nil, "already ko")
        #expect(LocaleSync.wanted(for: user, preferredLanguages: ["de-DE"]) == nil, "the server has no German")
        #expect(LocaleSync.wanted(for: user, preferredLanguages: []) == nil)
    }
}
