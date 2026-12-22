import Foundation
import MigratorCore

/// Progress reported while scanning or moving.
struct EngineProgress: Sendable, Equatable {
    var completed: Int
    var total: Int
    var message: String

    var fraction: Double { total > 0 ? Double(completed) / Double(total) : 0 }
}

/// Builds the plan and carries it out. All work happens off the main actor;
/// progress is reported through a closure.
struct MigrationEngine: Sendable {
    private let library = PhotoLibraryService()
    private let copier = AssetCopier()

    // MARK: Scan

    /// Looks at every item in the source album and decides what to do with it.
    ///
    /// - Parameters:
    ///   - sourceAlbumID: the old shared album.
    ///   - destinationAlbumIDs: albums whose items count as "already moved":
    ///     the destination itself and, optionally, a new-format shared album to check.
    func scan(
        sourceAlbumID: String,
        destinationAlbumIDs: [String],
        options: PlanOptions,
        progress: @escaping @Sendable (EngineProgress) -> Void
    ) async throws -> [PlanItem] {
        progress(EngineProgress(completed: 0, total: 0, message: "Reading the shared album…"))
        let sources = library.fingerprints(inAlbum: sourceAlbumID)

        progress(EngineProgress(completed: 0, total: sources.count, message: "Reading the destination…"))
        var destination: [AssetFingerprint] = []
        for id in Set(destinationAlbumIDs) {
            destination.append(contentsOf: library.fingerprints(inAlbum: id))
        }

        let planner = MigrationPlanner(options: options)
        let window = options.originalTolerance.dateSeconds + 1
        var usedOriginals = Set<String>()
        var items: [PlanItem] = []
        items.reserveCapacity(sources.count)

        for (index, source) in sources.enumerated() {
            try Task.checkCancellation()
            let candidates: [AssetFingerprint]
            if options.preferOriginals, let date = source.creationDate {
                candidates = library.libraryCandidates(near: date, window: window)
            } else {
                candidates = []
            }
            let item = planner.plan(
                source: source,
                libraryCandidates: candidates,
                destination: destination,
                alreadyPlannedOriginals: usedOriginals
            )
            if case .useOriginal(let originalID, _, _, _) = item.action {
                usedOriginals.insert(originalID)
            }
            items.append(item)
            if index % 10 == 0 || index == sources.count - 1 {
                progress(EngineProgress(completed: index + 1, total: sources.count, message: "Looking for originals…"))
            }
        }
        return items
    }

    // MARK: Run

    /// Moves the included items into the destination album.
    func run(
        items: [PlanItem],
        destinationAlbumID: String,
        report initialReport: MigrationReport,
        progress: @escaping @Sendable (EngineProgress) -> Void
    ) async -> MigrationReport {
        var report = initialReport
        var outcomes: [String: ItemOutcome] = [:]

        // Items that aren't being moved get their outcome right away.
        for item in items where !item.isIncluded || !item.action.isTransfer {
            switch item.action {
            case .skipDuplicate: outcomes[item.id] = .skippedDuplicate
            case .unsupported(let reason): outcomes[item.id] = item.isIncluded ? .failed(reason: reason) : .leftOut
            default: outcomes[item.id] = .leftOut
            }
        }

        let transfers = items.filter { $0.isIncluded && $0.action.isTransfer }
        let total = transfers.count
        var completed = 0
        progress(EngineProgress(completed: 0, total: total, message: "Starting…"))

        // 1. Library items: add in batches, which is fast and needs no download.
        let originals = transfers.compactMap { item -> (PlanItem, String, Bool)? in
            if case .useOriginal(let id, _, _, let larger) = item.action { return (item, id, larger) }
            return nil
        }
        let batchSize = 100
        var start = 0
        while start < originals.count {
            if Task.isCancelled { break }
            let batch = Array(originals[start ..< min(start + batchSize, originals.count)])
            do {
                try await library.add(assetIDs: batch.map(\.1), toAlbum: destinationAlbumID)
                for (item, _, larger) in batch {
                    outcomes[item.id] = larger ? .addedOriginal : .addedLibraryItem
                }
            } catch {
                // Retry one at a time so one bad item doesn't sink the batch.
                for (item, originalID, larger) in batch {
                    do {
                        try await library.add(assetIDs: [originalID], toAlbum: destinationAlbumID)
                        outcomes[item.id] = larger ? .addedOriginal : .addedLibraryItem
                    } catch {
                        outcomes[item.id] = .failed(reason: error.localizedDescription)
                    }
                }
            }
            completed += batch.count
            progress(EngineProgress(completed: completed, total: total, message: "Adding originals from your library…"))
            start += batchSize
        }

        // 2. Shared copies: download and import one at a time.
        let copies = transfers.filter { $0.action == .copySharedVersion }
        for item in copies {
            if Task.isCancelled { break }
            progress(EngineProgress(completed: completed, total: total, message: "Copying from the shared album…"))
            do {
                try await copier.copy(sharedAssetID: item.source.id, intoAlbum: destinationAlbumID)
                outcomes[item.id] = .addedSharedCopy
            } catch {
                outcomes[item.id] = .failed(reason: error.localizedDescription)
            }
            completed += 1
        }

        report.wasCancelled = Task.isCancelled
        report.entries = items.map { item in
            ReportEntry(
                sourceID: item.id,
                kind: item.source.kind,
                creationDate: item.source.creationDate,
                outcome: outcomes[item.id] ?? .failed(reason: "Stopped before this item.")
            )
        }
        report.finishedAt = Date()
        progress(EngineProgress(completed: completed, total: total, message: report.wasCancelled ? "Stopped" : "Done"))
        return report
    }
}
