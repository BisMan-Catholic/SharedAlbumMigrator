import Foundation

/// What the migrator will do with one item from the source album.
public enum PlannedAction: Sendable, Hashable, Codable {
    /// Use the matching item found in the person's own library. `isHigherResolution`
    /// is false when the library item is the same size as the shared copy (a small
    /// original, or a copy someone saved from the shared album earlier).
    case useOriginal(originalID: String, confidence: Double, needsReview: Bool, isHigherResolution: Bool)
    /// Copy the shared-album version into the library (reduced quality in old albums).
    case copySharedVersion
    /// Leave it out because it is already in the destination.
    case skipDuplicate(matchingID: String)
    /// Leave it out because it can't be moved.
    case unsupported(reason: String)

    public var isTransfer: Bool {
        switch self {
        case .useOriginal, .copySharedVersion: return true
        case .skipDuplicate, .unsupported: return false
        }
    }
}

/// One row of the plan.
public struct PlanItem: Sendable, Hashable, Codable, Identifiable {
    public var id: String { source.id }
    public var source: AssetFingerprint
    public var action: PlannedAction
    /// The person can untick a row to leave it out.
    public var isIncluded: Bool

    public init(source: AssetFingerprint, action: PlannedAction, isIncluded: Bool? = nil) {
        self.source = source
        self.action = action
        self.isIncluded = isIncluded ?? action.isTransfer
    }

    public var needsReview: Bool {
        if case .useOriginal(_, _, let review, _) = action { return review }
        return false
    }
}

/// Options that shape the plan.
public struct PlanOptions: Sendable, Hashable, Codable {
    /// Look for full-resolution originals in the person's library.
    public var preferOriginals: Bool
    /// Copy the shared version when no original is found.
    public var copyWhenNoOriginal: Bool
    public var includeVideos: Bool
    public var originalTolerance: MatchTolerance
    public var duplicateTolerance: MatchTolerance

    public init(
        preferOriginals: Bool = true,
        copyWhenNoOriginal: Bool = true,
        includeVideos: Bool = true,
        originalTolerance: MatchTolerance = .original,
        duplicateTolerance: MatchTolerance = .duplicate
    ) {
        self.preferOriginals = preferOriginals
        self.copyWhenNoOriginal = copyWhenNoOriginal
        self.includeVideos = includeVideos
        self.originalTolerance = originalTolerance
        self.duplicateTolerance = duplicateTolerance
    }
}

/// Builds a plan from fingerprints. The app supplies a closure that returns
/// library candidates near a capture time, so the whole library never has to
/// be loaded at once.
public struct MigrationPlanner: Sendable {
    public var options: PlanOptions

    public init(options: PlanOptions = PlanOptions()) {
        self.options = options
    }

    /// Plans one item.
    ///
    /// - Parameters:
    ///   - source: the item in the old shared album.
    ///   - libraryCandidates: items from the person's own library taken near the same time.
    ///   - destination: items already in the destination (and staging) albums.
    ///   - alreadyPlannedOriginals: originals other rows already use, so one original isn't used twice.
    public func plan(
        source: AssetFingerprint,
        libraryCandidates: [AssetFingerprint],
        destination: [AssetFingerprint],
        alreadyPlannedOriginals: Set<String> = []
    ) -> PlanItem {
        if source.kind == .other {
            return PlanItem(source: source, action: .unsupported(reason: "This kind of item can't be read from the shared album."))
        }
        if source.kind == .video && !options.includeVideos {
            return PlanItem(source: source, action: .unsupported(reason: "Videos are turned off in the options."), isIncluded: false)
        }

        // Find the original first, so the duplicate check can also look for the original itself.
        var original: MatchResult?
        if options.preferOriginals {
            let matcher = AssetMatcher(tolerance: options.originalTolerance, resolutionRule: .candidateAtLeastSource)
            let unused = libraryCandidates.filter { !alreadyPlannedOriginals.contains($0.id) }
            original = matcher.bestMatch(for: source, among: unused)
        }

        // Already in the destination? Either the original itself is there, or something that looks the same.
        if let original, destination.contains(where: { $0.id == original.best.candidateID }) {
            return PlanItem(source: source, action: .skipDuplicate(matchingID: original.best.candidateID))
        }
        let duplicateMatcher = AssetMatcher(tolerance: options.duplicateTolerance, resolutionRule: .either)
        if let duplicate = duplicateMatcher.bestMatch(for: source, among: destination) {
            return PlanItem(source: source, action: .skipDuplicate(matchingID: duplicate.best.candidateID))
        }

        if let original {
            let candidate = libraryCandidates.first { $0.id == original.best.candidateID }
            let larger = (candidate?.longEdge ?? 0) > source.longEdge
            return PlanItem(
                source: source,
                action: .useOriginal(
                    originalID: original.best.candidateID,
                    confidence: original.best.value,
                    needsReview: original.isAmbiguous,
                    isHigherResolution: larger
                )
            )
        }
        if options.copyWhenNoOriginal {
            return PlanItem(source: source, action: .copySharedVersion)
        }
        return PlanItem(source: source, action: .unsupported(reason: "No full-resolution original was found, and copying shared versions is turned off."), isIncluded: false)
    }
}

/// Counts for the plan screen.
public struct PlanSummary: Sendable, Hashable, Codable {
    public var total = 0
    public var originals = 0
    public var needsReview = 0
    public var sharedCopies = 0
    public var duplicates = 0
    public var unsupported = 0
    public var included = 0

    public init(items: [PlanItem]) {
        total = items.count
        for item in items {
            if item.isIncluded { included += 1 }
            switch item.action {
            case .useOriginal(_, _, let review, _):
                originals += 1
                if review { needsReview += 1 }
            case .copySharedVersion: sharedCopies += 1
            case .skipDuplicate: duplicates += 1
            case .unsupported: unsupported += 1
            }
        }
    }
}
