import Foundation

/// What the app remembers about one shared album between launches: how far
/// moving it got, the library album it's being gathered in, and a note.
public struct AlbumRecord: Sendable, Hashable, Codable, Identifiable {
    public enum RunState: String, Sendable, Codable {
        /// A move started and hasn't finished; the app may have been closed.
        case running
        /// The person stopped the move.
        case stopped
        /// The move ran to the end.
        case finished
    }

    /// The shared album's `PHAssetCollection.localIdentifier` on this device.
    public var id: String
    public var title: String
    /// The library album the items are gathered in, so a later move adds to it.
    public var stagingAlbumID: String?
    public var stagingAlbumTitle: String?
    /// Items now in the library album or already there.
    public var moved: Int
    /// Items to move, leaving out the ones the person left out.
    public var total: Int
    /// Items copied at the shared size because no original was found.
    public var atSharedSize: Int
    /// Items that couldn't be moved by the last move that ran to the end.
    public var notMoved: Int
    public var state: RunState?
    public var updatedAt: Date
    /// The person's note, such as which new shared album it went into.
    public var note: String?

    public init(
        id: String,
        title: String,
        stagingAlbumID: String? = nil,
        stagingAlbumTitle: String? = nil,
        moved: Int = 0,
        total: Int = 0,
        atSharedSize: Int = 0,
        notMoved: Int = 0,
        state: RunState? = nil,
        updatedAt: Date = Date(),
        note: String? = nil
    ) {
        self.id = id
        self.title = title
        self.stagingAlbumID = stagingAlbumID
        self.stagingAlbumTitle = stagingAlbumTitle
        self.moved = moved
        self.total = total
        self.atSharedSize = atSharedSize
        self.notMoved = notMoved
        self.state = state
        self.updatedAt = updatedAt
        self.note = note
    }

    /// "212 of 340 moved", once a move has started.
    public var progressText: String? {
        guard state != nil, total > 0 else { return nil }
        return "\(moved) of \(total) moved"
    }

    /// True when a later move should carry on into the same library album:
    /// the last one didn't reach the end, or some items weren't moved.
    public var canResume: Bool {
        guard stagingAlbumID != nil, let state else { return false }
        return state != .finished || notMoved > 0 || moved < total
    }
}

/// Every album record, keyed by the shared album's identifier.
public struct AlbumRecordList: Sendable, Hashable, Codable {
    public private(set) var records: [String: AlbumRecord]

    public init(records: [AlbumRecord] = []) {
        self.records = Dictionary(records.map { ($0.id, $0) }, uniquingKeysWith: { _, newer in newer })
    }

    public var isEmpty: Bool { records.isEmpty }

    public func record(for albumID: String) -> AlbumRecord? { records[albumID] }

    /// Notes that a move is starting, so it can be picked up again if the app
    /// is closed before it ends.
    public mutating func startRun(albumID: String, title: String, stagingAlbumID: String, stagingAlbumTitle: String, total: Int, at date: Date = Date()) {
        var record = records[albumID] ?? AlbumRecord(id: albumID, title: title)
        if record.stagingAlbumID != stagingAlbumID {
            // A different library album starts the count again.
            record.moved = 0
            record.atSharedSize = 0
        }
        record.title = title
        record.stagingAlbumID = stagingAlbumID
        record.stagingAlbumTitle = stagingAlbumTitle
        record.total = total
        record.state = .running
        record.updatedAt = date
        records[albumID] = record
    }

    /// Records what a move did. Items moved by an earlier move into the same
    /// library album show up as already there, so they count as moved.
    public mutating func finishRun(albumID: String, report: MigrationReport, stagingAlbumID: String, stagingAlbumTitle: String, at date: Date = Date()) {
        var record = records[albumID] ?? AlbumRecord(id: albumID, title: report.sourceAlbumTitle)
        let sameAlbum = record.stagingAlbumID == stagingAlbumID
        record.title = report.sourceAlbumTitle
        record.stagingAlbumID = stagingAlbumID
        record.stagingAlbumTitle = stagingAlbumTitle
        record.moved = report.addedOriginals + report.addedLibraryItems + report.addedCopies + report.skipped
        record.total = report.entries.count - report.leftOut
        record.atSharedSize = (sameAlbum ? record.atSharedSize : 0) + report.addedCopies
        // A stopped move lists the items it didn't reach as not moved; those
        // aren't failures, and the next move picks them up.
        record.notMoved = report.wasCancelled ? 0 : report.failures.count
        record.state = report.wasCancelled ? .stopped : .finished
        record.updatedAt = date
        records[albumID] = record
    }

    /// Sets or clears the note. An empty note removes it.
    public mutating func setNote(_ note: String?, for albumID: String, title: String) {
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var record = records[albumID] ?? AlbumRecord(id: albumID, title: title)
        record.note = trimmed.isEmpty ? nil : trimmed
        records[albumID] = record
    }

    /// Forgets the library album, after the person deleted it.
    public mutating func clearStagingAlbum(for albumID: String) {
        guard var record = records[albumID] else { return }
        record.stagingAlbumID = nil
        record.stagingAlbumTitle = nil
        records[albumID] = record
    }

    /// Forgets everything about an album, after it was deleted.
    public mutating func remove(_ albumID: String) {
        records[albumID] = nil
    }

    // MARK: Storage

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(Array(records.values).sorted { $0.id < $1.id })
    }

    /// Reads a list saved with `encoded()`. Unreadable data gives an empty list.
    public init(data: Data?) {
        guard let data else {
            self.init()
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.init(records: (try? decoder.decode([AlbumRecord].self, from: data)) ?? [])
    }
}

extension PlanItem {
    /// How many items a move will handle: everything but what the person left
    /// out. Matches `MigrationReport.entries.count - leftOut` after the move.
    public static func countToMove(_ items: [PlanItem]) -> Int {
        items.filter { item in
            if case .skipDuplicate = item.action { return true }
            return item.isIncluded
        }.count
    }
}

extension MigrationReport {
    /// Items copied at the shared size because no original was found: photos
    /// up to 2048 pixels and videos up to 720p.
    public var sharedSizeEntries: [ReportEntry] {
        entries.filter { $0.outcome == .addedSharedCopy }
    }
}

/// Checks that the items gathered in the library album have made it into
/// the new shared album, before the library album is cleaned up.
public enum FinishCheck {
    public struct Result: Sendable, Hashable {
        /// Gathered items with no match in the shared album yet.
        public var missing: [AssetFingerprint]
        /// Gathered items with no capture date, which can't be matched.
        public var unchecked: Int
        public var checked: Int

        public var allThere: Bool { missing.isEmpty }
    }

    /// Matches each gathered item to an item in the shared album taken within a
    /// few seconds and of the same shape. Each shared item matches at most once.
    public static func compare(gathered: [AssetFingerprint], shared: [AssetFingerprint]) -> Result {
        let matcher = AssetMatcher(tolerance: .duplicate, resolutionRule: .either)
        let window = MatchTolerance.duplicate.dateSeconds
        var pool = shared.compactMap { item in item.creationDate.map { (date: $0, item: item) } }
            .sorted { $0.date < $1.date }
        var missing: [AssetFingerprint] = []
        var unchecked = 0

        for item in gathered {
            guard let date = item.creationDate else {
                unchecked += 1
                continue
            }
            let low = pool.firstIndex { $0.date >= date.addingTimeInterval(-window) } ?? pool.endIndex
            var high = low
            while high < pool.endIndex, pool[high].date <= date.addingTimeInterval(window) { high += 1 }
            let candidates = pool[low ..< high].map(\.item)
            if let match = matcher.bestMatch(for: item, among: candidates),
               let index = pool[low ..< high].firstIndex(where: { $0.item.id == match.best.candidateID }) {
                pool.remove(at: index)
            } else {
                missing.append(item)
            }
        }
        return Result(missing: missing, unchecked: unchecked, checked: gathered.count - unchecked)
    }
}
