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

    /// Albums marked as migrated, saved on this device.
    let migrated = MigratedAlbumStore()

    @ObservationIgnored private var workTask: Task<Void, Never>?
    @ObservationIgnored private let library = PhotoLibraryService()
    @ObservationIgnored private let engine = MigrationEngine()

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
    }

    // MARK: Scan

    func scan() {
        guard let source else { return }
        cancelWork()
        errorMessage = nil
        planItems = []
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
        isWorking = true
        report = nil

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
            } catch {
                self?.errorMessage = error.localizedDescription
            }
            self?.isWorking = false
            await self?.loadAlbums()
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
        resolvedDestination = nil
        errorMessage = nil
        path = []
    }
}
