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

    // MARK: Marking by itself after a move

    private func report(added: Int = 0, skipped: Int = 0, failed: Int = 0, leftOut: Int = 0, cancelled: Bool = false) -> MigrationReport {
        var entries: [ReportEntry] = []
        for i in 0..<added { entries.append(ReportEntry(sourceID: "a\(i)", kind: .photo, creationDate: when, outcome: .addedOriginal)) }
        for i in 0..<skipped { entries.append(ReportEntry(sourceID: "s\(i)", kind: .photo, creationDate: when, outcome: .skippedDuplicate)) }
        for i in 0..<failed { entries.append(ReportEntry(sourceID: "f\(i)", kind: .video, creationDate: when, outcome: .failed(reason: "Download failed"))) }
        for i in 0..<leftOut { entries.append(ReportEntry(sourceID: "l\(i)", kind: .photo, creationDate: when, outcome: .leftOut)) }
        return MigrationReport(sourceAlbumTitle: "Lake Trip", destinationTitle: "Lake Trip (to share)", startedAt: when, entries: entries, wasCancelled: cancelled)
    }

    @Test func marksAfterACompleteMoveIntoALibraryAlbum() {
        let decision = AutoMarkDecision(report: report(added: 5, skipped: 2, leftOut: 1), destinationIsLibraryAlbum: true, enabled: true)
        #expect(decision == .mark)
        #expect(decision.shouldMark)
    }

    @Test func everythingAlreadyThereStillMarks() {
        #expect(AutoMarkDecision(report: report(skipped: 4), destinationIsLibraryAlbum: true, enabled: true) == .mark)
    }

    @Test func doesNotMarkWhenTurnedOff() {
        #expect(AutoMarkDecision(report: report(added: 5), destinationIsLibraryAlbum: true, enabled: false) == .turnedOff)
    }

    @Test func doesNotMarkOutsideTheLibrary() {
        #expect(AutoMarkDecision(report: report(added: 5), destinationIsLibraryAlbum: false, enabled: true) == .notLibraryAlbum)
    }

    @Test func doesNotMarkAStoppedMove() {
        #expect(AutoMarkDecision(report: report(added: 5, cancelled: true), destinationIsLibraryAlbum: true, enabled: true) == .stopped)
    }

    @Test func doesNotMarkWhenItemsFailed() {
        let decision = AutoMarkDecision(report: report(added: 5, failed: 2), destinationIsLibraryAlbum: true, enabled: true)
        #expect(decision == .someNotMoved(2))
        #expect(!decision.shouldMark)
    }

    @Test func doesNotMarkWhenNothingMoved() {
        #expect(AutoMarkDecision(report: report(leftOut: 3), destinationIsLibraryAlbum: true, enabled: true) == .nothingMoved)
    }
}
