import Foundation

/// The app's own note that a shared album has been migrated. Photos has no
/// such flag and doesn't let apps change shared albums, so this lives in the
/// app's storage, keyed by the album's local identifier.
public struct MigratedAlbum: Sendable, Hashable, Codable, Identifiable {
    /// The album's `PHAssetCollection.localIdentifier` on this device.
    public var id: String
    /// The album's title when it was marked, shown if the album disappears.
    public var title: String
    public var markedAt: Date
    /// Where the items went, when marked after a move.
    public var destinationTitle: String?
    /// How many items the move added, when marked after a move.
    public var itemsMoved: Int?

    public init(id: String, title: String, markedAt: Date = Date(), destinationTitle: String? = nil, itemsMoved: Int? = nil) {
        self.id = id
        self.title = title
        self.markedAt = markedAt
        self.destinationTitle = destinationTitle
        self.itemsMoved = itemsMoved
    }

    /// A record for the album a move came from, with what the move did.
    public init(albumID: String, report: MigrationReport, markedAt: Date = Date()) {
        self.init(
            id: albumID,
            title: report.sourceAlbumTitle,
            markedAt: markedAt,
            destinationTitle: report.destinationTitle,
            itemsMoved: report.addedOriginals + report.addedLibraryItems + report.addedCopies
        )
    }
}

/// Every album marked as migrated.
public struct MigratedAlbumList: Sendable, Hashable, Codable {
    public private(set) var albums: [String: MigratedAlbum]

    public init(albums: [MigratedAlbum] = []) {
        self.albums = Dictionary(albums.map { ($0.id, $0) }, uniquingKeysWith: { _, newer in newer })
    }

    public var isEmpty: Bool { albums.isEmpty }
    public var count: Int { albums.count }

    public func contains(_ albumID: String) -> Bool { albums[albumID] != nil }

    public func record(for albumID: String) -> MigratedAlbum? { albums[albumID] }

    /// Marks an album, replacing any earlier record for it.
    public mutating func mark(_ album: MigratedAlbum) {
        albums[album.id] = album
    }

    public mutating func unmark(_ albumID: String) {
        albums[albumID] = nil
    }

    /// Items whose album isn't marked, or all of them when `hidingMigrated` is false.
    public func filter<Item>(_ items: [Item], id: (Item) -> String, hidingMigrated: Bool) -> [Item] {
        guard hidingMigrated else { return items }
        return items.filter { !contains(id($0)) }
    }

    /// Splits items into those still to do and those marked, keeping each
    /// group in its original order, so migrated albums can go at the bottom.
    public func split<Item>(_ items: [Item], id: (Item) -> String) -> (remaining: [Item], migrated: [Item]) {
        var remaining: [Item] = []
        var migrated: [Item] = []
        for item in items {
            if contains(id(item)) { migrated.append(item) } else { remaining.append(item) }
        }
        return (remaining, migrated)
    }

    /// How many of these album IDs are marked.
    public func countMarked(among albumIDs: [String]) -> Int {
        albumIDs.filter(contains).count
    }

    // MARK: Storage

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(Array(albums.values).sorted { $0.id < $1.id })
    }

    /// Reads a list saved with `encoded()`. Unreadable data gives an empty list
    /// rather than an error, so a damaged record never blocks the app.
    public init(data: Data?) {
        guard let data else {
            self.init()
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let saved = (try? decoder.decode([MigratedAlbum].self, from: data)) ?? []
        self.init(albums: saved)
    }
}

/// Whether a finished move marks its album as migrated by itself, and if
/// not, why not, so the app can say so.
public enum AutoMarkDecision: Sendable, Hashable {
    /// Every item was moved into an album in the library, so the album is marked.
    case mark
    /// The option is off.
    case turnedOff
    /// The items went somewhere other than an album in the library.
    case notLibraryAlbum
    /// The move was stopped before the end.
    case stopped
    /// Some items couldn't be moved.
    case someNotMoved(Int)
    /// Nothing was moved or found already there.
    case nothingMoved

    /// Decides after a move. The album is marked only when the option is on,
    /// the items went into an album in the person's library, the move ran to
    /// the end, and nothing failed. Items left out on purpose don't count as
    /// failures.
    public init(report: MigrationReport, destinationIsLibraryAlbum: Bool, enabled: Bool) {
        let handled = report.addedOriginals + report.addedLibraryItems + report.addedCopies + report.skipped
        if !enabled {
            self = .turnedOff
        } else if !destinationIsLibraryAlbum {
            self = .notLibraryAlbum
        } else if report.wasCancelled {
            self = .stopped
        } else if !report.failures.isEmpty {
            self = .someNotMoved(report.failures.count)
        } else if handled == 0 {
            self = .nothingMoved
        } else {
            self = .mark
        }
    }

    public var shouldMark: Bool { self == .mark }
}
