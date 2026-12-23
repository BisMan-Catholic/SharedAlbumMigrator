import Foundation
import Testing
@testable import MigratorCore

@Suite("Migrated albums")
struct MigratedAlbumsTests {
    private let when = Date(timeIntervalSince1970: 1_766_400_000)

    @Test func markAndUnmark() {
        var list = MigratedAlbumList()
        #expect(!list.contains("a"))
        list.mark(MigratedAlbum(id: "a", title: "Lake Trip", markedAt: when))
        #expect(list.contains("a"))
        #expect(list.record(for: "a")?.title == "Lake Trip")
        list.unmark("a")
        #expect(list.isEmpty)
    }

    @Test func markingAgainReplacesTheRecord() {
        var list = MigratedAlbumList()
        list.mark(MigratedAlbum(id: "a", title: "Old name", markedAt: when))
        list.mark(MigratedAlbum(id: "a", title: "New name", markedAt: when, itemsMoved: 3))
        #expect(list.count == 1)
        #expect(list.record(for: "a")?.title == "New name")
        #expect(list.record(for: "a")?.itemsMoved == 3)
    }

    @Test func roundTripsThroughData() throws {
        var list = MigratedAlbumList()
        list.mark(MigratedAlbum(id: "a", title: "Lake Trip", markedAt: when, destinationTitle: "Lake Trip (to share)", itemsMoved: 12))
        list.mark(MigratedAlbum(id: "b", title: "Christmas", markedAt: when))
        let restored = MigratedAlbumList(data: try list.encoded())
        #expect(restored == list)
    }

    @Test func damagedOrMissingDataGivesEmptyList() {
        #expect(MigratedAlbumList(data: nil).isEmpty)
        #expect(MigratedAlbumList(data: Data("not json".utf8)).isEmpty)
    }

    @Test func hidesMarkedAlbumsOnlyWhenAsked() {
        var list = MigratedAlbumList()
        list.mark(MigratedAlbum(id: "b", title: "B", markedAt: when))
        let ids = ["a", "b", "c"]
        #expect(list.filter(ids, id: { $0 }, hidingMigrated: false) == ids)
        #expect(list.filter(ids, id: { $0 }, hidingMigrated: true) == ["a", "c"])
        #expect(list.countMarked(among: ids) == 1)
    }

    @Test func splitPutsMigratedLastInOrder() {
        var list = MigratedAlbumList()
        list.mark(MigratedAlbum(id: "a", title: "A", markedAt: when))
        list.mark(MigratedAlbum(id: "c", title: "C", markedAt: when))
        let parts = list.split(["a", "b", "c", "d"], id: { $0 })
        #expect(parts.remaining == ["b", "d"])
        #expect(parts.migrated == ["a", "c"])
    }

    @Test func recordFromReportCountsAddedItems() {
        var report = MigrationReport(sourceAlbumTitle: "Lake Trip", destinationTitle: "Lake Trip (to share)")
        report.entries = [
            ReportEntry(sourceID: "1", kind: .photo, creationDate: nil, outcome: .addedOriginal),
            ReportEntry(sourceID: "2", kind: .photo, creationDate: nil, outcome: .addedLibraryItem),
            ReportEntry(sourceID: "3", kind: .video, creationDate: nil, outcome: .addedSharedCopy),
            ReportEntry(sourceID: "4", kind: .photo, creationDate: nil, outcome: .skippedDuplicate),
            ReportEntry(sourceID: "5", kind: .photo, creationDate: nil, outcome: .failed(reason: "x")),
        ]
        let record = MigratedAlbum(albumID: "album", report: report, markedAt: when)
        #expect(record.id == "album")
        #expect(record.title == "Lake Trip")
        #expect(record.destinationTitle == "Lake Trip (to share)")
        #expect(record.itemsMoved == 3)
    }
}
