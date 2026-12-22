import Foundation

/// What happened to one item when the plan ran.
public enum ItemOutcome: Sendable, Hashable, Codable {
    case addedOriginal
    /// A library item the same size as the shared copy.
    case addedLibraryItem
    case addedSharedCopy
    case skippedDuplicate
    case leftOut
    case failed(reason: String)

    public var label: String {
        switch self {
        case .addedOriginal: return "Added (full-resolution original)"
        case .addedLibraryItem: return "Added (from your library, same size as the shared copy)"
        case .addedSharedCopy: return "Added (shared-album copy)"
        case .skippedDuplicate: return "Skipped (already there)"
        case .leftOut: return "Left out"
        case .failed(let reason): return "Not moved: \(reason)"
        }
    }

    public var isSuccess: Bool {
        switch self {
        case .addedOriginal, .addedLibraryItem, .addedSharedCopy: return true
        default: return false
        }
    }
}

public struct ReportEntry: Sendable, Hashable, Codable, Identifiable {
    public var id: String { sourceID }
    public var sourceID: String
    public var kind: MediaKind
    public var creationDate: Date?
    public var outcome: ItemOutcome

    public init(sourceID: String, kind: MediaKind, creationDate: Date?, outcome: ItemOutcome) {
        self.sourceID = sourceID
        self.kind = kind
        self.creationDate = creationDate
        self.outcome = outcome
    }
}

/// The record of one run.
public struct MigrationReport: Sendable, Hashable, Codable {
    public var sourceAlbumTitle: String
    public var destinationTitle: String
    public var startedAt: Date
    public var finishedAt: Date?
    public var entries: [ReportEntry]
    public var wasCancelled: Bool

    public init(sourceAlbumTitle: String, destinationTitle: String, startedAt: Date = Date(), entries: [ReportEntry] = [], wasCancelled: Bool = false) {
        self.sourceAlbumTitle = sourceAlbumTitle
        self.destinationTitle = destinationTitle
        self.startedAt = startedAt
        self.entries = entries
        self.wasCancelled = wasCancelled
    }

    public var addedOriginals: Int { entries.filter { $0.outcome == .addedOriginal }.count }
    public var addedLibraryItems: Int { entries.filter { $0.outcome == .addedLibraryItem }.count }
    public var addedCopies: Int { entries.filter { $0.outcome == .addedSharedCopy }.count }
    public var skipped: Int { entries.filter { $0.outcome == .skippedDuplicate }.count }
    public var leftOut: Int { entries.filter { $0.outcome == .leftOut }.count }
    public var failures: [ReportEntry] {
        entries.filter { if case .failed = $0.outcome { return true } else { return false } }
    }

    /// Things the migrator can never carry over, shown on every report.
    public static let notCarriedOver = [
        "Comments and likes on the old album",
        "Which person added each photo or video",
        "The old album's subscriber list (invite people to the new album in Photos)",
    ]

    /// A plain-text report the person can save or share.
    public func plainText(dateFormatter: DateFormatter = MigrationReport.defaultDateFormatter) -> String {
        var lines: [String] = []
        lines.append("Shared Album Migrator report")
        lines.append("From: \(sourceAlbumTitle)")
        lines.append("To: \(destinationTitle)")
        lines.append("Started: \(dateFormatter.string(from: startedAt))")
        if let finishedAt { lines.append("Finished: \(dateFormatter.string(from: finishedAt))") }
        if wasCancelled { lines.append("Stopped before the end.") }
        lines.append("")
        lines.append("Full-resolution originals added: \(addedOriginals)")
        lines.append("Added from your library at the same size: \(addedLibraryItems)")
        lines.append("Shared-album copies added: \(addedCopies)")
        lines.append("Skipped, already there: \(skipped)")
        lines.append("Left out: \(leftOut)")
        lines.append("Not moved: \(failures.count)")
        if !failures.isEmpty {
            lines.append("")
            lines.append("Items not moved:")
            for entry in failures {
                let date = entry.creationDate.map { dateFormatter.string(from: $0) } ?? "unknown date"
                lines.append("- \(entry.kind.rawValue), \(date): \(entry.outcome.label)")
            }
        }
        lines.append("")
        lines.append("Not carried over:")
        for item in Self.notCarriedOver { lines.append("- \(item)") }
        return lines.joined(separator: "\n")
    }

    /// CSV with one row per item.
    public func csv(dateFormatter: ISO8601DateFormatter = ISO8601DateFormatter()) -> String {
        var rows = ["source_id,kind,created,outcome"]
        for entry in entries {
            let date = entry.creationDate.map { dateFormatter.string(from: $0) } ?? ""
            rows.append([entry.sourceID, entry.kind.rawValue, date, entry.outcome.label].map(Self.csvEscape).joined(separator: ","))
        }
        return rows.joined(separator: "\n")
    }

    public static var defaultDateFormatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }

    static func csvEscape(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }
}
