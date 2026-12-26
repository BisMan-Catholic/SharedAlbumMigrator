import Foundation
import MigratorCore
import Observation

/// Keeps each shared album's progress, library album and note, saved in the
/// app's own defaults on this device (album identifiers differ per device).
@MainActor
@Observable
final class AlbumRecordStore {
    private(set) var list: AlbumRecordList

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let key: String

    nonisolated static let defaultsKey = "albumRecords.v1"

    init(defaults: UserDefaults = .standard, key: String = AlbumRecordStore.defaultsKey) {
        self.defaults = defaults
        self.key = key
        list = AlbumRecordList(data: defaults.data(forKey: key))
    }

    func record(for albumID: String) -> AlbumRecord? { list.record(for: albumID) }

    func startRun(source: AlbumInfo, staging: AlbumInfo, total: Int) {
        list.startRun(albumID: source.id, title: source.title, stagingAlbumID: staging.id, stagingAlbumTitle: staging.title, total: total)
        save()
    }

    func finishRun(source: AlbumInfo, staging: AlbumInfo, report: MigrationReport) {
        list.finishRun(albumID: source.id, report: report, stagingAlbumID: staging.id, stagingAlbumTitle: staging.title)
        save()
    }

    func setNote(_ note: String?, for album: AlbumInfo) {
        list.setNote(note, for: album.id, title: album.title)
        save()
    }

    func clearStagingAlbum(for albumID: String) {
        list.clearStagingAlbum(for: albumID)
        save()
    }

    func remove(_ albumID: String) {
        list.remove(albumID)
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
