import Foundation
import Testing
@testable import MigratorCore

private let base = Date(timeIntervalSince1970: 1_750_000_000)

private func shared(_ id: String, offset: TimeInterval = 0, w: Int = 2048, h: Int = 1536, kind: MediaKind = .photo,
                    duration: TimeInterval = 0, lat: Double? = nil, lon: Double? = nil) -> AssetFingerprint {
    AssetFingerprint(id: id, kind: kind, creationDate: base.addingTimeInterval(offset), pixelWidth: w, pixelHeight: h,
                     duration: duration, latitude: lat, longitude: lon)
}

private func original(_ id: String, offset: TimeInterval = 0, w: Int = 4032, h: Int = 3024, kind: MediaKind = .photo,
                      duration: TimeInterval = 0, lat: Double? = 46.8, lon: Double? = -100.78) -> AssetFingerprint {
    AssetFingerprint(id: id, kind: kind, creationDate: base.addingTimeInterval(offset), pixelWidth: w, pixelHeight: h,
                     duration: duration, latitude: lat, longitude: lon)
}

@Suite("AssetMatcher")
struct AssetMatcherTests {
    let matcher = AssetMatcher()

    @Test func findsOriginalForReducedCopy() {
        let result = matcher.bestMatch(for: shared("s"), among: [original("o")])
        #expect(result?.best.candidateID == "o")
        #expect(result?.isAmbiguous == false)
    }

    @Test func rejectsDifferentTime() {
        #expect(matcher.bestMatch(for: shared("s"), among: [original("o", offset: 30)]) == nil)
    }

    @Test func rejectsSmallerCandidate() {
        #expect(matcher.bestMatch(for: shared("s", w: 4032, h: 3024), among: [original("o", w: 2048, h: 1536)]) == nil)
    }

    @Test func rejectsDifferentShape() {
        #expect(matcher.bestMatch(for: shared("s", w: 2048, h: 2048), among: [original("o")]) == nil)
    }

    @Test func acceptsRotatedShape() {
        let result = matcher.bestMatch(for: shared("s", w: 1536, h: 2048), among: [original("o")])
        #expect(result?.best.candidateID == "o")
    }

    @Test func rejectsFarAwayLocation() {
        let source = shared("s", lat: 40.0, lon: -74.0)
        #expect(matcher.bestMatch(for: source, among: [original("o")]) == nil)
    }

    @Test func stillMatchesLivePhoto() {
        let result = matcher.bestMatch(for: shared("s"), among: [original("o", kind: .livePhoto)])
        #expect(result?.best.candidateID == "o")
    }

    @Test func videoNeedsSameLength() {
        let source = shared("s", w: 1280, h: 720, kind: .video, duration: 12)
        #expect(matcher.bestMatch(for: source, among: [original("o", w: 3840, h: 2160, kind: .video, duration: 12.4)])?.best.candidateID == "o")
        #expect(matcher.bestMatch(for: source, among: [original("o", w: 3840, h: 2160, kind: .video, duration: 20)]) == nil)
    }

    @Test func burstIsFlaggedForReview() {
        let result = matcher.bestMatch(for: shared("s"), among: [original("a"), original("b")])
        #expect(result != nil)
        #expect(result?.isAmbiguous == true)
    }

    @Test func prefersCloserTime() {
        let result = matcher.bestMatch(for: shared("s"), among: [original("far", offset: 1.8), original("near", offset: 0.1)])
        #expect(result?.best.candidateID == "near")
    }

    @Test func missingDateNeverMatches() {
        var source = shared("s")
        source.creationDate = nil
        #expect(matcher.bestMatch(for: source, among: [original("o")]) == nil)
    }
}

@Suite("MigrationPlanner")
struct MigrationPlannerTests {
    let planner = MigrationPlanner()

    @Test func usesOriginalWhenFound() {
        let item = planner.plan(source: shared("s"), libraryCandidates: [original("o")], destination: [])
        guard case .useOriginal(let id, _, let review, let larger) = item.action else {
            Issue.record("expected useOriginal, got \(item.action)")
            return
        }
        #expect(id == "o")
        #expect(!review)
        #expect(larger)
        #expect(item.isIncluded)
    }

    @Test func sameSizeLibraryItemIsNotCalledHigherResolution() {
        let item = planner.plan(source: shared("s"), libraryCandidates: [original("o", w: 2048, h: 1536)], destination: [])
        guard case .useOriginal(_, _, _, let larger) = item.action else {
            Issue.record("expected useOriginal, got \(item.action)")
            return
        }
        #expect(!larger)
    }

    @Test func copiesWhenNoOriginal() {
        let item = planner.plan(source: shared("s"), libraryCandidates: [], destination: [])
        #expect(item.action == .copySharedVersion)
    }

    @Test func skipsWhenOriginalAlreadyInDestination() {
        let item = planner.plan(source: shared("s"), libraryCandidates: [original("o")], destination: [original("o")])
        #expect(item.action == .skipDuplicate(matchingID: "o"))
        #expect(!item.isIncluded)
    }

    @Test func skipsLookalikeInDestination() {
        let item = planner.plan(source: shared("s"), libraryCandidates: [], destination: [shared("d", w: 4032, h: 3024)])
        #expect(item.action == .skipDuplicate(matchingID: "d"))
    }

    @Test func doesNotReuseAnOriginal() {
        let item = planner.plan(source: shared("s"), libraryCandidates: [original("o")], destination: [], alreadyPlannedOriginals: ["o"])
        #expect(item.action == .copySharedVersion)
    }

    @Test func videosCanBeTurnedOff() {
        let planner = MigrationPlanner(options: PlanOptions(includeVideos: false))
        let item = planner.plan(source: shared("v", kind: .video, duration: 5), libraryCandidates: [], destination: [])
        #expect(!item.isIncluded)
    }

    @Test func summaryCounts() {
        let items = [
            planner.plan(source: shared("a"), libraryCandidates: [original("o")], destination: []),
            planner.plan(source: shared("b", offset: 100), libraryCandidates: [], destination: []),
            planner.plan(source: shared("c", offset: 200), libraryCandidates: [], destination: [shared("d", offset: 200)]),
        ]
        let summary = PlanSummary(items: items)
        #expect(summary.total == 3)
        #expect(summary.originals == 1)
        #expect(summary.sharedCopies == 1)
        #expect(summary.duplicates == 1)
        #expect(summary.included == 2)
    }
}

@Suite("MigrationReport")
struct MigrationReportTests {
    @Test func textListsFailuresAndLimits() {
        var report = MigrationReport(sourceAlbumTitle: "Family 2019", destinationTitle: "Family")
        report.entries = [
            ReportEntry(sourceID: "1", kind: .photo, creationDate: base, outcome: .addedOriginal),
            ReportEntry(sourceID: "2", kind: .video, creationDate: base, outcome: .failed(reason: "download failed")),
        ]
        let text = report.plainText()
        #expect(text.contains("Full-resolution originals added: 1"))
        #expect(text.contains("download failed"))
        #expect(text.contains("Comments and likes"))
    }

    @Test func csvEscapesCommas() {
        var report = MigrationReport(sourceAlbumTitle: "A", destinationTitle: "B")
        report.entries = [ReportEntry(sourceID: "x", kind: .photo, creationDate: nil, outcome: .failed(reason: "a, b"))]
        #expect(report.csv().contains("\"Not moved: a, b\""))
    }
}
