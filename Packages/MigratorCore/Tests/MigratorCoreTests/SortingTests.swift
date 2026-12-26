import Foundation
import Testing
@testable import MigratorCore

@Suite("Sorting")
struct SortingTests {
    private struct Album {
        let key: AlbumSortKey
        var title: String { key.title }
    }

    private let day: TimeInterval = 86_400
    private let base = Date(timeIntervalSince1970: 1_560_000_000)

    private var albums: [Album] {
        [
            Album(key: AlbumSortKey(title: "lake trip", itemCount: 192, newestItemDate: base + 9 * day, oldestItemDate: base + 7 * day)),
            Album(key: AlbumSortKey(title: "Christmas", itemCount: 248, newestItemDate: base + 200 * day, oldestItemDate: base + 199 * day)),
            Album(key: AlbumSortKey(title: "Album 10", itemCount: 12)),
            Album(key: AlbumSortKey(title: "Album 9", itemCount: 12, newestItemDate: base, oldestItemDate: base - 400 * day)),
        ]
    }

    private func titles(_ order: AlbumSortOrder) -> [String] {
        order.sorted(albums, key: \.key).map(\.title)
    }

    @Test func byNameIgnoresCaseAndOrdersNumbersNaturally() {
        #expect(titles(.name) == ["Album 9", "Album 10", "Christmas", "lake trip"])
    }

    @Test func byItemCountBreaksTiesByName() {
        #expect(titles(.mostItems) == ["Christmas", "lake trip", "Album 9", "Album 10"])
        #expect(titles(.fewestItems) == ["Album 9", "Album 10", "lake trip", "Christmas"])
    }

    @Test func byDatePutsUndatedAlbumsLast() {
        #expect(titles(.newestPhotos) == ["Christmas", "lake trip", "Album 9", "Album 10"])
        #expect(titles(.oldestPhotos) == ["Album 9", "lake trip", "Christmas", "Album 10"])
    }

    @Test func unknownSavedValueFallsBackToName() {
        #expect(AlbumSortOrder(saved: "mostItems") == .mostItems)
        #expect(AlbumSortOrder(saved: "nonsense") == .name)
    }

    private func item(_ id: String, day offset: Double?, _ action: PlannedAction) -> PlanItem {
        let date = offset.map { base + $0 * day }
        return PlanItem(source: AssetFingerprint(id: id, kind: .photo, creationDate: date, pixelWidth: 2048, pixelHeight: 1536), action: action)
    }

    private var planItems: [PlanItem] {
        [
            item("copy", day: 1, .copySharedVersion),
            item("undated", day: nil, .copySharedVersion),
            item("original", day: 3, .useOriginal(originalID: "o", confidence: 0.9, needsReview: false, isHigherResolution: true)),
            item("check", day: 5, .useOriginal(originalID: "c", confidence: 0.6, needsReview: true, isHigherResolution: true)),
            item("skipped", day: 0, .skipDuplicate(matchingID: "d")),
        ]
    }

    @Test func reviewListByDate() {
        #expect(PlanSortOrder.oldestFirst.sorted(planItems).map(\.id) == ["skipped", "copy", "original", "check", "undated"])
        #expect(PlanSortOrder.newestFirst.sorted(planItems).map(\.id) == ["check", "original", "copy", "skipped", "undated"])
    }

    @Test func reviewListByStatusPutsMatchesToCheckFirst() {
        #expect(PlanSortOrder.status.sorted(planItems).map(\.id) == ["check", "original", "copy", "undated", "skipped"])
    }
}
