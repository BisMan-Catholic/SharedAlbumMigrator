import Foundation
import MigratorCore
import Photos

/// One album in a queue of moves.
struct QueueEntry: Identifiable, Equatable {
    enum Status: Equatable {
        case waiting
        case scanning
        case moving
        case done(MigrationReport)
        case stopped
        case failed(String)
    }

    let album: AlbumInfo
    var status: Status = .waiting
    var id: String { album.id }
}

extension MigrationModel {
    // MARK: Queue

    /// Moves several albums one after another, each into its own library
    /// album ("<title> (to share)"), or into the one an unfinished move of it
    /// was using. Uses the quality options from the Destination screen, and
    /// leaves out matches to check when `queueLeavesOutChecks` is on.
    func startQueue(_ albums: [AlbumInfo]) {
        guard !albums.isEmpty else { return }
        cancelWork()
        errorMessage = nil
        queue = albums.map { QueueEntry(album: $0) }
        isQueueRunning = true
        isWorking = true

        var planOptions = options
        if useRelaxedDates { planOptions.originalTolerance = .relaxed }
        let options = planOptions
        let leaveOutChecks = queueLeavesOutChecks

        workTask = Task { [weak self] in
            for album in albums {
                guard let self else { return }
                if Task.isCancelled {
                    self.setQueueStatus(.stopped, for: album.id)
                    continue
                }
                do {
                    self.setQueueStatus(.scanning, for: album.id)
                    let staging = try await self.stagingAlbum(for: album)
                    var items = try await self.detachedScan(sourceID: album.id, checkIDs: [staging.id], options: options)
                    if leaveOutChecks {
                        for i in items.indices where items[i].needsReview { items[i].isIncluded = false }
                    }
                    self.setQueueStatus(.moving, for: album.id)
                    self.records.startRun(source: album, staging: staging, total: PlanItem.countToMove(items))
                    let initial = MigrationReport(sourceAlbumTitle: album.title, destinationTitle: staging.title)
                    let result = await self.detachedRun(items: items, destinationID: staging.id, report: initial)
                    self.records.finishRun(source: album, staging: staging, report: result)
                    self.applyAutoMark(source: album, destination: staging, report: result)
                    self.setQueueStatus(result.wasCancelled ? .stopped : .done(result), for: album.id)
                } catch is CancellationError {
                    self.setQueueStatus(.stopped, for: album.id)
                } catch {
                    self.setQueueStatus(.failed(error.localizedDescription), for: album.id)
                }
            }
            self?.isWorking = false
            self?.isQueueRunning = false
            await self?.loadAlbums()
        }
    }

    /// Updates one album's line in the queue, if it's still there.
    private func setQueueStatus(_ status: QueueEntry.Status, for albumID: String) {
        guard let index = queue.firstIndex(where: { $0.id == albumID }) else { return }
        queue[index].status = status
    }

    /// The library album to gather an album's items in: the one an unfinished
    /// move was using, or a new "<title> (to share)".
    func stagingAlbum(for album: AlbumInfo) async throws -> AlbumInfo {
        if let id = records.record(for: album.id)?.stagingAlbumID, let existing = library.libraryAlbum(id: id) {
            return existing
        }
        return try await library.createLibraryAlbum(title: "\(album.title) (to share)")
    }

    func detachedScan(sourceID: String, checkIDs: [String], options: PlanOptions) async throws -> [PlanItem] {
        let engine = self.engine
        let inner = Task.detached(priority: .userInitiated) { [weak self] in
            try await engine.scan(sourceAlbumID: sourceID, destinationAlbumIDs: checkIDs, options: options) { update in
                Task { @MainActor in self?.progress = update }
            }
        }
        return try await withTaskCancellationHandler {
            try await inner.value
        } onCancel: {
            inner.cancel()
        }
    }

    func detachedRun(items: [PlanItem], destinationID: String, report: MigrationReport) async -> MigrationReport {
        let engine = self.engine
        let inner = Task.detached(priority: .userInitiated) { [weak self] in
            await engine.run(items: items, destinationAlbumID: destinationID, report: report) { update in
                Task { @MainActor in self?.progress = update }
            }
        }
        return await withTaskCancellationHandler {
            await inner.value
        } onCancel: {
            inner.cancel()
        }
    }

    // MARK: Finishing in Photos

    /// Compares the library album an album was gathered in with the new shared
    /// album, to see whether everything has been added there.
    func checkFinished(stagingAlbumID: String, sharedAlbumID: String) async -> FinishCheck.Result {
        let library = self.library
        return await Task.detached(priority: .userInitiated) {
            FinishCheck.compare(
                gathered: library.fingerprints(inAlbum: stagingAlbumID),
                shared: library.fingerprints(inAlbum: sharedAlbumID)
            )
        }.value
    }

    /// Deletes the library album an album was gathered in. The photos and
    /// videos stay in the library; only the album goes. Returns true when it
    /// was deleted.
    @discardableResult
    func deleteStagingAlbum(for source: AlbumInfo) async -> Bool {
        guard let id = records.record(for: source.id)?.stagingAlbumID else { return false }
        do {
            try await library.deleteAlbum(id: id)
            records.clearStagingAlbum(for: source.id)
            if case .existing(let album) = destinationChoice, album.id == id { destinationChoice = .newLibraryAlbum }
            await loadAlbums()
            return true
        } catch let error as PHPhotosError where error.code == .userCancelled {
            return false
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
