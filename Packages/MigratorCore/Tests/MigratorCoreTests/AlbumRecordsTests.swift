import Foundation
import Testing
@testable import MigratorCore

@Suite("Album records")
struct AlbumRecordsTests {
    private let when = Date(timeIntervalSince1970: 1_766_400_000)

    private func report(added: Int = 0, copies: Int = 0, skipped: Int = 0, failed: Int = 0, leftOut: Int = 0, cancelled: Bool = false) -> MigrationReport {
        var entries: [ReportEntry] = []
        func add(_ count: Int, _ outcome: ItemOutcome, _ prefix: String) {
            for i in 0..<count { entries.append(ReportEntry(sourceID: "\(prefix)\(i)", kind: .photo, creationDate: when, outcome: outcome)) }
        }
        add(added, .addedOriginal, "o")
        add(copies, .addedSharedCopy, "c")
        add(skipped, .skippedDuplicate, "s")
        add(failed, .failed(reason: "Download failed"), "f")
        add(leftOut, .leftOut, "l")
        return MigrationReport(sourceAlbumTitle: "Lake Trip", destinationTitle: "Lake Trip (to share)", startedAt: when, entries: entries, wasCancelled: cancelled)
    }

    @Test func aStartedMoveCanBeResumed() {
        var list = AlbumRecordList()
        list.startRun(albumID: "a", title: "Lake Trip", stagingAlbumID: "lib", stagingAlbumTitle: "Lake Trip (to share)", total: 10, at: when)
        let record = list.record(for: "a")
        #expect(record?.state == .running)
        #expect(record?.canResume == true)
        #expect(record?.progressText == "0 of 10 moved")
    }

    @Test func aStoppedMoveCountsWhatItDid() {
        var list = AlbumRecordList()
        list.finishRun(albumID: "a", report: report(added: 3, copies: 2, failed: 0, leftOut: 1, cancelled: true),
                       stagingAlbumID: "lib", stagingAlbumTitle: "Lake Trip (to share)", at: when)
        let record = list.record(for: "a")
        #expect(record?.moved == 5)
        #expect(record?.total == 5)
        #expect(record?.state == .stopped)
        #expect(record?.canResume == true)
    }

    @Test func aResumedMoveKeepsTheEarlierSharedSizeCount() {
        var list = AlbumRecordList()
        list.finishRun(albumID: "a", report: report(added: 3, copies: 2, cancelled: true), stagingAlbumID: "lib", stagingAlbumTitle: "L", at: when)
        // The second move finds the first five already there.
        list.startRun(albumID: "a", title: "Lake Trip", stagingAlbumID: "lib", stagingAlbumTitle: "L", total: 9, at: when)
        list.finishRun(albumID: "a", report: report(added: 1, copies: 3, skipped: 5), stagingAlbumID: "lib", stagingAlbumTitle: "L", at: when)
        let record = list.record(for: "a")
        #expect(record?.moved == 9)
        #expect(record?.total == 9)
        #expect(record?.atSharedSize == 5)
        #expect(record?.state == .finished)
        #expect(record?.canResume == false)
        #expect(record?.progressText == "9 of 9 moved")
    }

    @Test func aNewLibraryAlbumStartsTheCountAgain() {
        var list = AlbumRecordList()
        list.finishRun(albumID: "a", report: report(copies: 4), stagingAlbumID: "lib", stagingAlbumTitle: "L", at: when)
        list.startRun(albumID: "a", title: "Lake Trip", stagingAlbumID: "other", stagingAlbumTitle: "O", total: 4, at: when)
        #expect(list.record(for: "a")?.moved == 0)
        #expect(list.record(for: "a")?.atSharedSize == 0)
    }

    @Test func itemsAStoppedMoveDidntReachArentFailures() {
        var list = AlbumRecordList()
        list.finishRun(albumID: "a", report: report(added: 2, failed: 3, cancelled: true), stagingAlbumID: "lib", stagingAlbumTitle: "L", at: when)
        #expect(list.record(for: "a")?.notMoved == 0)
        #expect(list.record(for: "a")?.progressText == "2 of 5 moved")
    }

    @Test func failuresLeaveItResumable() {
        var list = AlbumRecordList()
        list.finishRun(albumID: "a", report: report(added: 4, failed: 1), stagingAlbumID: "lib", stagingAlbumTitle: "L", at: when)
        #expect(list.record(for: "a")?.canResume == true)
    }

    @Test func notesAreTrimmedAndClearedWhenEmpty() {
        var list = AlbumRecordList()
        list.setNote("  Went into Family 2027 ", for: "a", title: "Lake Trip")
        #expect(list.record(for: "a")?.note == "Went into Family 2027")
        list.setNote("   ", for: "a", title: "Lake Trip")
        #expect(list.record(for: "a")?.note == nil)
    }

    @Test func roundTripsThroughData() throws {
        var list = AlbumRecordList()
        list.finishRun(albumID: "a", report: report(added: 2), stagingAlbumID: "lib", stagingAlbumTitle: "L", at: when)
        list.setNote("Went into Family", for: "a", title: "Lake Trip")
        #expect(AlbumRecordList(data: try list.encoded()) == list)
        #expect(AlbumRecordList(data: Data("nope".utf8)).isEmpty)
    }

    @Test func countToMoveMatchesTheReport() {
        let items = [
            PlanItem(source: photo("1", second: 0), action: .copySharedVersion),
            PlanItem(source: photo("2", second: 10), action: .copySharedVersion, isIncluded: false),
            PlanItem(source: photo("3", second: 20), action: .skipDuplicate(matchingID: "x")),
            PlanItem(source: photo("4", second: 30), action: .unsupported(reason: "No")),
        ]
        #expect(PlanItem.countToMove(items) == 2)
    }

    // MARK: Finish check

    private func photo(_ id: String, second: TimeInterval?, width: Int = 2048, height: Int = 1536) -> AssetFingerprint {
        AssetFingerprint(id: id, kind: .photo, creationDate: second.map { when + $0 }, pixelWidth: width, pixelHeight: height)
    }

    @Test func finishCheckFindsWhatIsntThereYet() {
        let gathered = [photo("g1", second: 0), photo("g2", second: 60), photo("g3", second: 120), photo("g4", second: nil)]
        // Full-size copies in the new shared album, a second off.
        let shared = [photo("s1", second: 1, width: 4032, height: 3024), photo("s3", second: 120, width: 4032, height: 3024)]
        let result = FinishCheck.compare(gathered: gathered, shared: shared)
        #expect(result.missing.map(\.id) == ["g2"])
        #expect(result.unchecked == 1)
        #expect(result.checked == 3)
        #expect(!result.allThere)
    }

    @Test func eachSharedItemMatchesOnce() {
        let gathered = [photo("g1", second: 0), photo("g2", second: 0)]
        let shared = [photo("s1", second: 0)]
        #expect(FinishCheck.compare(gathered: gathered, shared: shared).missing.count == 1)
    }

    @Test func sharedSizeEntriesAreTheCopies() {
        #expect(report(added: 2, copies: 3).sharedSizeEntries.count == 3)
    }
}
