import Foundation

/// How closely two fingerprints must agree to count as the same capture.
public struct MatchTolerance: Sendable, Hashable, Codable {
    /// Largest allowed difference between creation dates, in seconds.
    public var dateSeconds: TimeInterval
    /// Largest allowed relative difference in aspect ratio (0.02 = 2%).
    public var aspectRatio: Double
    /// Largest allowed distance between locations, in meters, when both have one.
    public var locationMeters: Double
    /// Largest allowed difference in video length, in seconds.
    public var durationSeconds: TimeInterval
    /// Lowest score (0...1) that counts as a match.
    public var minimumScore: Double
    /// If the runner-up scores within this much of the best, the match is ambiguous.
    public var ambiguityMargin: Double

    public init(
        dateSeconds: TimeInterval = 2,
        aspectRatio: Double = 0.02,
        locationMeters: Double = 250,
        durationSeconds: TimeInterval = 1.5,
        minimumScore: Double = 0.6,
        ambiguityMargin: Double = 0.05
    ) {
        self.dateSeconds = dateSeconds
        self.aspectRatio = aspectRatio
        self.locationMeters = locationMeters
        self.durationSeconds = durationSeconds
        self.minimumScore = minimumScore
        self.ambiguityMargin = ambiguityMargin
    }

    /// Default for finding a full-resolution original of a shared copy.
    public static let original = MatchTolerance()

    /// Looser default for spotting an item already in the destination album,
    /// where either side may be the reduced copy.
    public static let duplicate = MatchTolerance(dateSeconds: 3, aspectRatio: 0.03, minimumScore: 0.55)

    /// Wider date window for libraries where dates drifted (time zone edits, imports).
    public static let relaxed = MatchTolerance(dateSeconds: 90, aspectRatio: 0.03, locationMeters: 500, minimumScore: 0.65)
}

/// The result of comparing one source fingerprint with one candidate.
public struct MatchScore: Sendable, Hashable, Codable {
    public var candidateID: String
    /// 0...1, higher is a closer match.
    public var value: Double
    public var dateDifference: TimeInterval
    public var reasons: [String]
}

/// The best candidate for a source item, if any.
public struct MatchResult: Sendable, Hashable, Codable {
    public var best: MatchScore
    /// True when another candidate scored nearly as well, so a person should check.
    public var isAmbiguous: Bool
    public var runnerUpID: String?
}

/// Which direction of resolution difference is acceptable.
public enum ResolutionRule: Sendable, Hashable, Codable {
    /// The candidate must be at least as large as the source (finding an original).
    case candidateAtLeastSource
    /// Either side may be larger (spotting duplicates).
    case either
}

/// Scores how likely two fingerprints describe the same photo or video.
public struct AssetMatcher: Sendable {
    public var tolerance: MatchTolerance
    public var resolutionRule: ResolutionRule

    public init(tolerance: MatchTolerance = .original, resolutionRule: ResolutionRule = .candidateAtLeastSource) {
        self.tolerance = tolerance
        self.resolutionRule = resolutionRule
    }

    /// Scores one candidate, or returns nil when a hard rule rules it out.
    public func score(source: AssetFingerprint, candidate: AssetFingerprint) -> MatchScore? {
        guard source.kind.isCompatible(with: candidate.kind) else { return nil }
        guard let sourceDate = source.creationDate, let candidateDate = candidate.creationDate else { return nil }

        let dateDifference = abs(sourceDate.timeIntervalSince(candidateDate))
        guard dateDifference <= tolerance.dateSeconds else { return nil }

        var reasons: [String] = []
        // Date carries the most weight: 0.5 for the same second, falling to 0.3 at the edge of the window.
        var value = 0.5 - 0.2 * (dateDifference / max(tolerance.dateSeconds, 0.001))
        reasons.append(dateDifference < 0.5 ? "same capture time" : String(format: "capture time within %.0fs", dateDifference))

        // Shape. Allow a 90° swap in case one side stores unrotated pixels.
        if let sourceRatio = source.aspectRatio, let candidateRatio = candidate.aspectRatio {
            let direct = relativeDifference(sourceRatio, candidateRatio)
            let swapped = relativeDifference(sourceRatio, 1 / candidateRatio)
            if direct <= tolerance.aspectRatio {
                value += 0.2
                reasons.append("same shape")
            } else if swapped <= tolerance.aspectRatio {
                value += 0.1
                reasons.append("same shape, rotated")
            } else if !(source.isPanorama || candidate.isPanorama) {
                // Crops change shape; a different shape is a strong sign of a different photo.
                return nil
            }
        }

        // Resolution.
        switch resolutionRule {
        case .candidateAtLeastSource:
            if candidate.longEdge > 0, source.longEdge > 0, candidate.longEdge + 2 < source.longEdge {
                return nil
            }
            if candidate.longEdge > source.longEdge {
                value += 0.05
                reasons.append("higher resolution")
            }
        case .either:
            break
        }

        // Location, when both sides have one.
        if let distance = source.distance(to: candidate) {
            if distance <= tolerance.locationMeters {
                value += 0.15
                reasons.append("same place")
            } else {
                return nil
            }
        } else if source.hasLocation != candidate.hasLocation {
            // Shared copies often have location removed; mild penalty only.
            value -= 0.02
        } else {
            value += 0.05
        }

        // Video length.
        if source.kind == .video {
            let lengthDifference = abs(source.duration - candidate.duration)
            guard lengthDifference <= tolerance.durationSeconds else { return nil }
            value += 0.1
            reasons.append("same length")
        }

        if source.kind == candidate.kind {
            value += 0.05
        }

        return MatchScore(candidateID: candidate.id, value: min(max(value, 0), 1), dateDifference: dateDifference, reasons: reasons)
    }

    /// Picks the best candidate above the minimum score.
    public func bestMatch(for source: AssetFingerprint, among candidates: [AssetFingerprint]) -> MatchResult? {
        let scores = candidates
            .filter { $0.id != source.id }
            .compactMap { score(source: source, candidate: $0) }
            .filter { $0.value >= tolerance.minimumScore }
            .sorted { lhs, rhs in
                if lhs.value != rhs.value { return lhs.value > rhs.value }
                return lhs.dateDifference < rhs.dateDifference
            }
        guard let best = scores.first else { return nil }
        let runnerUp = scores.dropFirst().first
        let ambiguous = runnerUp.map { best.value - $0.value < tolerance.ambiguityMargin } ?? false
        return MatchResult(best: best, isAmbiguous: ambiguous, runnerUpID: ambiguous ? runnerUp?.candidateID : nil)
    }

    private func relativeDifference(_ a: Double, _ b: Double) -> Double {
        abs(a - b) / max(abs(a), abs(b), .ulpOfOne)
    }
}
