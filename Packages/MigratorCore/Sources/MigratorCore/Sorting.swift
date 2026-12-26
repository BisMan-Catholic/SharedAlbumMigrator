import Foundation

/// What an album list can be sorted by.
public enum AlbumSortOrder: String, CaseIterable, Codable, Sendable, Identifiable {
    case name
    case mostItems
    case fewestItems
    case newestPhotos
    case oldestPhotos

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .name: return "Name"
        case .mostItems: return "Most Items"
        case .fewestItems: return "Fewest Items"
        case .newestPhotos: return "Newest Photos"
        case .oldestPhotos: return "Oldest Photos"
        }
    }

    /// Where the app saves the chosen order.
    public static let storageKey = "albumSortOrder"

    /// Reads a saved value, falling back to name order.
    public init(saved: String) {
        self = AlbumSortOrder(rawValue: saved) ?? .name
    }
}

/// What an album is sorted on.
public struct AlbumSortKey: Sendable, Hashable {
    public var title: String
    public var itemCount: Int
    /// When the album's newest item was taken.
    public var newestItemDate: Date?
    /// When the album's oldest item was taken.
    public var oldestItemDate: Date?

    public init(title: String, itemCount: Int, newestItemDate: Date? = nil, oldestItemDate: Date? = nil) {
        self.title = title
        self.itemCount = itemCount
        self.newestItemDate = newestItemDate
        self.oldestItemDate = oldestItemDate
    }
}

extension AlbumSortOrder {
    /// Sorts albums. Ties, and albums with no dates when sorting by date (which
    /// go last), are put in name order, so the order never jumps around.
    public func sorted<Item>(_ items: [Item], key: (Item) -> AlbumSortKey) -> [Item] {
        let keyed = items.map { (item: $0, key: key($0)) }
        return keyed.sorted { a, b in
            switch self {
            case .name:
                break
            case .mostItems:
                if a.key.itemCount != b.key.itemCount { return a.key.itemCount > b.key.itemCount }
            case .fewestItems:
                if a.key.itemCount != b.key.itemCount { return a.key.itemCount < b.key.itemCount }
            case .newestPhotos:
                if let order = Self.compare(a.key.newestItemDate, b.key.newestItemDate, newestFirst: true) { return order }
            case .oldestPhotos:
                if let order = Self.compare(a.key.oldestItemDate, b.key.oldestItemDate, newestFirst: false) { return order }
            }
            // Like Finder: case and accents ignored, "Album 9" before "Album 10".
            return a.key.title.compare(b.key.title, options: [.caseInsensitive, .diacriticInsensitive, .numeric]) == .orderedAscending
        }.map(\.item)
    }

    /// Orders two optional dates with missing dates last; nil when they're equal.
    private static func compare(_ a: Date?, _ b: Date?, newestFirst: Bool) -> Bool? {
        switch (a, b) {
        case let (a?, b?):
            if a == b { return nil }
            return newestFirst ? a > b : a < b
        case (.some, nil): return true
        case (nil, .some): return false
        case (nil, nil): return nil
        }
    }
}

/// What the review list can be sorted by.
public enum PlanSortOrder: String, CaseIterable, Codable, Sendable, Identifiable {
    case oldestFirst
    case newestFirst
    /// Matches to check first, then originals, copies, and items left out.
    case status

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .oldestFirst: return "Oldest First"
        case .newestFirst: return "Newest First"
        case .status: return "To Check First"
        }
    }

    public func sorted(_ items: [PlanItem]) -> [PlanItem] {
        // Undated items go last in either date order, keeping the scan's order among them.
        let indexed = Array(items.enumerated())
        return indexed.sorted { a, b in
            switch self {
            case .oldestFirst, .newestFirst:
                switch (a.element.source.creationDate, b.element.source.creationDate) {
                case let (x?, y?) where x != y:
                    return self == .oldestFirst ? x < y : x > y
                case (.some, nil): return true
                case (nil, .some): return false
                default: break
                }
            case .status:
                let x = Self.rank(a.element), y = Self.rank(b.element)
                if x != y { return x < y }
                if let p = a.element.source.creationDate, let q = b.element.source.creationDate, p != q { return p < q }
            }
            return a.offset < b.offset
        }.map(\.element)
    }

    static func rank(_ item: PlanItem) -> Int {
        switch item.action {
        case .useOriginal(_, _, let review, _): return review ? 0 : 1
        case .copySharedVersion: return 2
        case .skipDuplicate: return 3
        case .unsupported: return 4
        }
    }
}
