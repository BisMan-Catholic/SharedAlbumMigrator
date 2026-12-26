import Foundation
import MigratorCore
import Observation

/// Keeps the list of albums marked as migrated, saved in the app's own
/// defaults on this device.
///
/// It isn't synced between devices: Photos gives the same shared album a
/// different local identifier on each device, so a synced list couldn't be
/// matched reliably.
@MainActor
@Observable
final class MigratedAlbumStore {
    private(set) var list: MigratedAlbumList

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let key: String

    nonisolated static let defaultsKey = "migratedAlbums.v1"

    init(defaults: UserDefaults = .standard, key: String = MigratedAlbumStore.defaultsKey) {
        self.defaults = defaults
        self.key = key
        list = MigratedAlbumList(data: defaults.data(forKey: key))
    }

    func isMigrated(_ albumID: String) -> Bool { list.contains(albumID) }

    func record(for albumID: String) -> MigratedAlbum? { list.record(for: albumID) }

    /// Marks an album by hand, keeping what an earlier move recorded about it.
    func mark(_ album: AlbumInfo) {
        let earlier = list.record(for: album.id)
        list.mark(MigratedAlbum(
            id: album.id,
            title: album.title,
            destinationTitle: earlier?.destinationTitle,
            itemsMoved: earlier?.itemsMoved
        ))
        save()
    }

    /// Marks the album a move came from, with what the move did.
    func mark(albumID: String, report: MigrationReport) {
        list.mark(MigratedAlbum(albumID: albumID, report: report))
        save()
    }

    func unmark(_ albumID: String) {
        list.unmark(albumID)
        save()
    }

    private func save() {
        if list.isEmpty {
            defaults.removeObject(forKey: key)
        } else if let data = try? list.encoded() {
            defaults.set(data, forKey: key)
        }
    }
}
