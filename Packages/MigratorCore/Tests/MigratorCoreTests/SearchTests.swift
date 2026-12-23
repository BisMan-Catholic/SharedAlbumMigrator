import Foundation
import Testing
@testable import MigratorCore

@Suite("Search")
struct SearchTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }
    private let locale = Locale(identifier: "en_US")

    /// July 4, 2019 at noon UTC.
    private let july4 = Date(timeIntervalSince1970: 1_562_241_600)

    private func item(_ id: String, kind: MediaKind = .photo, action: PlannedAction = .copySharedVersion, date: Date? = nil) -> PlanItem {
        PlanItem(
            source: AssetFingerprint(id: id, kind: kind, creationDate: date ?? july4, pixelWidth: 2048, pixelHeight: 1536),
            action: action
        )
    }

    @Test func emptyQueryMatchesEverything() {
        #expect(SearchQuery("   ").isEmpty)
        #expect(SearchQuery("").matches("anything"))
    }

    @Test func matchesWordPrefixesIgnoringCaseAndAccents() {
        let query = SearchQuery("FAM cafe")
        #expect(query.matches("Family at the Café"))
        #expect(!query.matches("Family dinner"))
    }

    @Test func doesNotMatchInsideWords() {
        #expect(!SearchQuery("ily").matches("Family"))
    }

    @Test func findsByMonthAndYear() {
        let items = [item("a"), item("b", date: Date(timeIntervalSince1970: 1_600_000_000))]
        let found = PlanSearchIndex.filter(items, query: SearchQuery("jul 2019"), calendar: calendar, locale: locale)
        #expect(found.map(\.id) == ["a"])
    }

    @Test func findsByKind() {
        let items = [item("p"), item("v", kind: .video), item("l", kind: .livePhoto)]
        let found = PlanSearchIndex.filter(items, query: SearchQuery("video"), calendar: calendar, locale: locale)
        #expect(found.map(\.id) == ["v"])
        let live = PlanSearchIndex.filter(items, query: SearchQuery("live"), calendar: calendar, locale: locale)
        #expect(live.map(\.id) == ["l"])
    }

    @Test func findsByStatus() {
        let items = [
            item("orig", action: .useOriginal(originalID: "o", confidence: 0.9, needsReview: false, isHigherResolution: true)),
            item("check", action: .useOriginal(originalID: "o2", confidence: 0.7, needsReview: true, isHigherResolution: true)),
            item("copy"),
            item("dup", action: .skipDuplicate(matchingID: "d")),
        ]
        func ids(_ text: String) -> [String] {
            PlanSearchIndex.filter(items, query: SearchQuery(text), calendar: calendar, locale: locale).map(\.id)
        }
        #expect(ids("full res") == ["orig", "check"])
        #expect(ids("check") == ["check"])
        #expect(ids("shared copy") == ["copy"])
        #expect(ids("duplicate") == ["dup"])
    }

    @Test func combinesDateAndKind() {
        let items = [item("a"), item("b", kind: .video)]
        let found = PlanSearchIndex.filter(items, query: SearchQuery("video july"), calendar: calendar, locale: locale)
        #expect(found.map(\.id) == ["b"])
    }
}
