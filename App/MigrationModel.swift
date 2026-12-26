import Foundation
import MigratorCore
import Observation
import Photos

/// Where the moved items go.
enum DestinationChoice: Hashable {
    /// A new regular album in the person's library, shared from Photos afterwards.
    case newLibraryAlbum
    /// An existing album: a library album, or a shared album that accepts app adds.
    case existing(AlbumInfo)
}

/// App state for the whole flow.
@MainActor
@Observable
final class MigrationModel {
    enum Step: Hashable {
        case access
        case source
        case destination
        case plan
        case running
        case report
        case queue
    }

    /// Navigation stack shown by `RootView`.
    var path: [Step] = []

    // Access
    var authorization: PHAuthorizationStatus = PhotoLibraryService.authorizationStatus()

    // Albums
    var sharedAlbums: [AlbumInfo] = []
    var libraryAlbums: [AlbumInfo] = []
    var isLoadingAlbums = false

    // Choices
    var source: AlbumInfo?
    var destinationChoice: DestinationChoice = .newLibraryAlbum
    var newAlbumTitle = ""
    /// A new-format shared album to check, so items already shared aren't added again.
    var duplicateCheckAlbum: AlbumInfo?
    var options = PlanOptions()
    var useRelaxedDates = false

    // Plan and run
    var planItems: [PlanItem] = []
    var progress = EngineProgress(completed: 0, total: 0, message: "")
    var isWorking = false
    var report: MigrationReport?
    var resolvedDestination: AlbumInfo?
    var errorMessage: String?

    /// Mark the source album as migrated by itself when every item went into
    /// an album in the library. Remembered between launches.
    private(set) var autoMarkMigrated = true
    /// What the last move decided about marking its album, for the report.
    var lastAutoMark: AutoMarkDecision?

    /// Albums marked as migrated, saved on this device.
    let migrated: MigratedAlbumStore
    /// Each album's progress, library album and note, saved on this device.
    let records: AlbumRecordStore

    // Queue
    var queue: [QueueEntry] = []
    /// In a queue, leave out matches to check rather than guess.
    var queueLeavesOutChecks = true
    var isQueueRunning = false

    /// A shared album being deleted, while Photos works.
    var deletingAlbumID: String?

    static let autoMarkKey = "autoMarkMigrated"
    @ObservationIgnored private let defaults: UserDefaults

    @ObservationIgnored var workTask: Task<Void, Never>?
    @ObservationIgnored let library = PhotoLibraryService()
    @ObservationIgnored let engine = MigrationEngine()

    init(defaults: UserDefaults? = nil) {
        let defaults = defaults ?? (ScreenshotMode.isActive ? ScreenshotMode.defaults : .standard)
        self.defaults = defaults
        migrated = MigratedAlbumStore(defaults: defaults)
        records = AlbumRecordStore(defaults: defaults)
        autoMarkMigrated = defaults.object(forKey: Self.autoMarkKey) as? Bool ?? true
        if ScreenshotMode.isActive {
            ScreenshotMode.seed(self)
        }
    }

    func setAutoMarkMigrated(_ on: Bool) {
        autoMarkMigrated = on
        defaults.set(on, forKey: Self.autoMarkKey)
    }

    var hasFullAccess: Bool { authorization == .authorized }
    var summary: PlanSummary { PlanSummary(items: planItems) }

    /// Shared albums that PhotoKit lets this app add to (none for old-format albums).
    var writableSharedAlbums: [AlbumInfo] { sharedAlbums.filter(\.acceptsAppAdds) }

    /// The destination finishes in Photos when it is a library album, because
    /// apps can't add to shared albums.
    var destinationNeedsPhotosStep: Bool {
        switch destinationChoice {
        case .newLibraryAlbum: return true
        case .existing(let album): return album.kind == .library
        }
    }

    // MARK: Access

    func requestAccess() async {
        authorization = await PhotoLibraryService.requestAuthorization()
        if hasFullAccess { await loadAlbums() }
    }

    // MARK: Albums

    func loadAlbums() async {
        if ScreenshotMode.isActive { return }
        isLoadingAlbums = true
        let library = self.library
        let (shared, regular) = await Task.detached(priority: .userInitiated) {
            (library.sharedAlbums(), library.libraryAlbums())
        }.value
        sharedAlbums = shared
        libraryAlbums = regular
        isLoadingAlbums = false
    }

    func selectSource(_ album: AlbumInfo) {
        source = album
        if newAlbumTitle.isEmpty || newAlbumTitle.hasSuffix(" (to share)") {
            newAlbumTitle = "\(album.title) (to share)"
        }
        if duplicateCheckAlbum == album { duplicateCheckAlbum = nil }
        planItems = []
        report = nil
        lastAutoMark = nil
        // Carry on into the library album an unfinished move was using.
        if let staging = resumableStagingAlbum(for: album) {
            destinationChoice = .existing(staging)
        } else if case .existing(let current) = destinationChoice, current.kind == .library {
            destinationChoice = .newLibraryAlbum
        }
    }

    /// The library album an unfinished move of this album was using, if it
    /// still exists.
    func resumableStagingAlbum(for album: AlbumInfo) -> AlbumInfo? {
        guard let record = records.record(for: album.id), record.canResume, let id = record.stagingAlbumID else { return nil }
        return libraryAlbums.first { $0.id == id }
    }

    // MARK: Delete

    /// Deletes a shared album with Photos, after the person confirmed in the app.
    /// Photos may ask again; saying no there leaves everything as it was.
    func deleteSharedAlbum(_ album: AlbumInfo) async {
        deletingAlbumID = album.id
        defer { deletingAlbumID = nil }
        do {
            try await library.deleteAlbum(id: album.id)
            migrated.unmark(album.id)
            records.remove(album.id)
            if source == album { source = nil }
            if duplicateCheckAlbum == album { duplicateCheckAlbum = nil }
        } catch let error as PHPhotosError where error.code == .userCancelled {
            // The person said no in Photos' own prompt.
        } catch {
            errorMessage = error.localizedDescription
        }
        await loadAlbums()
    }

    // MARK: Scan

    func scan() {
        guard let source else { return }
        cancelWork()
        errorMessage = nil
        planItems = []
        if ScreenshotMode.isActive {
            planItems = ScreenshotMode.planItems
            return
        }
        isWorking = true

        var planOptions = self.options
        if useRelaxedDates { planOptions.originalTolerance = .relaxed }
        let options = planOptions

        var albumsToCheck: [String] = []
        if case .existing(let album) = destinationChoice { albumsToCheck.append(album.id) }
        if let duplicateCheckAlbum { albumsToCheck.append(duplicateCheckAlbum.id) }
        let checkIDs = albumsToCheck

        let engine = self.engine
        let sourceID = source.id
        workTask = Task { [weak self] in
            do {
                let inner = Task.detached(priority: .userInitiated) {
                    try await engine.scan(sourceAlbumID: sourceID, destinationAlbumIDs: checkIDs, options: options) { update in
                        Task { @MainActor in self?.progress = update }
                    }
                }
                let items = try await withTaskCancellationHandler {
                    try await inner.value
                } onCancel: {
                    inner.cancel()
                }
                self?.planItems = items
            } catch is CancellationError {
                // Stopped by the person.
            } catch {
                self?.errorMessage = error.localizedDescription
            }
            self?.isWorking = false
        }
    }

    func setIncluded(_ included: Bool, for itemID: String) {
        guard let index = planItems.firstIndex(where: { $0.id == itemID }) else { return }
        planItems[index].isIncluded = included
    }

    // MARK: Run

    func run() {
        guard let source else { return }
        cancelWork()
        errorMessage = nil
        report = nil
        lastAutoMark = nil
        if ScreenshotMode.isActive {
            ScreenshotMode.finishRun(self)
            return
        }
        isWorking = true

        let items = planItems
        let engine = self.engine
        let library = self.library
        let choice = destinationChoice
        let title = newAlbumTitle.trimmingCharacters(in: .whitespacesAndNewlines)

        workTask = Task { [weak self] in
            do {
                let destination: AlbumInfo
                switch choice {
                case .newLibraryAlbum:
                    destination = try await library.createLibraryAlbum(title: title.isEmpty ? "\(source.title) (to share)" : title)
                case .existing(let album):
                    destination = album
                }
                self?.resolvedDestination = destination
                // Once the new album exists, a second run should add to it rather than make another.
                self?.destinationChoice = .existing(destination)
                if destination.kind == .library {
                    self?.records.startRun(source: source, staging: destination, total: PlanItem.countToMove(items))
                }

                let initial = MigrationReport(sourceAlbumTitle: source.title, destinationTitle: destination.title)
                let destinationID = destination.id
                let inner = Task.detached(priority: .userInitiated) {
                    await engine.run(items: items, destinationAlbumID: destinationID, report: initial) { update in
                        Task { @MainActor in self?.progress = update }
                    }
                }
                let result = await withTaskCancellationHandler {
                    await inner.value
                } onCancel: {
                    inner.cancel()
                }
                self?.report = result
                self?.recordFinishedRun(source: source, destination: destination, report: result)
                self?.applyAutoMark(source: source, destination: destination, report: result)
            } catch {
                self?.errorMessage = error.localizedDescription
            }
            self?.isWorking = false
            await self?.loadAlbums()
        }
    }

    /// Saves how far the move got, and notes which new shared album it's for
    /// when the person picked one to check for duplicates and has no note yet.
    func recordFinishedRun(source: AlbumInfo, destination: AlbumInfo, report: MigrationReport) {
        guard destination.kind == .library else { return }
        records.finishRun(source: source, staging: destination, report: report)
        if let shared = duplicateCheckAlbum, records.record(for: source.id)?.note == nil {
            records.setNote("Going into \(shared.title)", for: source)
        }
    }

    /// Marks the source album as migrated when the option is on and the move
    /// put every item into an album in the library.
    func applyAutoMark(source: AlbumInfo, destination: AlbumInfo, report: MigrationReport) {
        let decision = AutoMarkDecision(
            report: report,
            destinationIsLibraryAlbum: destination.kind == .library,
            enabled: autoMarkMigrated
        )
        lastAutoMark = decision
        if decision.shouldMark {
            migrated.mark(albumID: source.id, report: report)
        }
    }

    func cancelWork() {
        workTask?.cancel()
        workTask = nil
    }

    func startOver() {
        cancelWork()
        source = nil
        destinationChoice = .newLibraryAlbum
        newAlbumTitle = ""
        duplicateCheckAlbum = nil
        planItems = []
        report = nil
        lastAutoMark = nil
        resolvedDestination = nil
        errorMessage = nil
        queue = []
        path = []
    }
}
