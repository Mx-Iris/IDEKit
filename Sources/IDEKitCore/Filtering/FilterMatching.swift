import Foundation

/// Score and highlight ranges produced by any pluggable `FilterMatching` backend.
public struct FilterMatchResult: Hashable, Sendable {
    /// Highlight ranges in UTF-16 offsets into the matched haystack string.
    public var ranges: [NSRange]

    /// Primary relevance score for ranking results of the same query; higher is better.
    public var relevanceWeight: Double

    /// Optional secondary relevance tie-breaker (for example, Ifrit's aggregated result score);
    /// higher is better. Defaults to `0`.
    public var secondaryRelevanceWeight: Double

    public init(
        ranges: [NSRange],
        relevanceWeight: Double,
        secondaryRelevanceWeight: Double = 0
    ) {
        self.ranges = ranges
        self.relevanceWeight = relevanceWeight
        self.secondaryRelevanceWeight = secondaryRelevanceWeight
    }
}

/// One matched haystack index together with its optional scoring and highlight ranges.
public struct FilterMatchVerdict: Hashable, Sendable {
    public var haystackIndex: Int
    public var result: FilterMatchResult?

    public init(haystackIndex: Int, result: FilterMatchResult?) {
        self.haystackIndex = haystackIndex
        self.result = result
    }
}

/// Pluggable matching strategy allowing consumers to inject external fuzzy search engines without
/// coupling `IDEKitCore` to third-party packages.
public protocol FilterMatching: Sendable {
    func match(query: String, isCaseSensitive: Bool, in haystacks: [String]) -> [FilterMatchVerdict]
}

/// Pure-Foundation locale-independent substring matcher.
///
/// An empty query acts as the identity filter returning every haystack index with `result == nil`.
public struct SubstringFilterMatcher: FilterMatching {
    public init() {}

    public func match(query: String, isCaseSensitive: Bool, in haystacks: [String]) -> [FilterMatchVerdict] {
        guard !query.isEmpty else {
            return haystacks.indices.map { FilterMatchVerdict(haystackIndex: $0, result: nil) }
        }
        let compareOptions: NSString.CompareOptions = isCaseSensitive ? [] : [.caseInsensitive]
        return haystacks.indices.compactMap { haystackIndex in
            let haystack = haystacks[haystackIndex] as NSString
            let matchedRange = haystack.range(of: query, options: compareOptions)
            guard matchedRange.location != NSNotFound else { return nil }
            return FilterMatchVerdict(
                haystackIndex: haystackIndex,
                result: FilterMatchResult(ranges: [matchedRange], relevanceWeight: 1)
            )
        }
    }
}

/// Ranks Open Quickly match verdicts deterministically, breaking flat fuzzy-score ties by whether
/// the match lands inside the item's own name, earliest match offset, shorter display name, and
/// lexicographic order.
public enum OpenQuicklyRanking {
    /// Returns the best `limit` verdicts ordered best first.
    ///
    /// Queries `displayName` for every input verdict before truncating to `limit`.
    public static func rank(
        _ verdicts: [FilterMatchVerdict],
        limit: Int,
        displayName: (_ haystackIndex: Int) -> String
    ) -> [FilterMatchVerdict] {
        guard limit > 0 else { return [] }

        struct RankingKey {
            let weight: Double
            let secondaryWeight: Double
            let matchesOwnName: Bool
            let firstMatchLocation: Int
            let displayNameLength: Int
            let displayName: String
        }

        let rankedVerdicts = verdicts.map { verdict -> (verdict: FilterMatchVerdict, key: RankingKey) in
            let itemDisplayName = displayName(verdict.haystackIndex)
            let displayNameLength = itemDisplayName.utf16.count
            let validRanges = (verdict.result?.ranges ?? []).filter { range in
                range.location >= 0 && range.length >= 0
            }

            // Compute min start and max end across all ranges safely, without assuming sorted input.
            let firstMatchLocation = validRanges.map(\.location).min() ?? displayNameLength
            let lastMatchEnd = validRanges.reduce(0) { currentMaximum, range in
                let (endOffset, didOverflow) = range.location.addingReportingOverflow(range.length)
                let clampedEnd = didOverflow ? Int.max : endOffset
                return max(currentMaximum, clampedEnd)
            }

            let rawWeight = verdict.result?.relevanceWeight ?? 0
            let rawSecondaryWeight = verdict.result?.secondaryRelevanceWeight ?? 0
            let key = RankingKey(
                weight: rawWeight.isNaN ? -.infinity : rawWeight,
                secondaryWeight: rawSecondaryWeight.isNaN ? -.infinity : rawSecondaryWeight,
                matchesOwnName: lastMatchEnd <= displayNameLength,
                firstMatchLocation: firstMatchLocation,
                displayNameLength: displayNameLength,
                displayName: itemDisplayName
            )
            return (verdict, key)
        }

        return rankedVerdicts
            .sorted { left, right in
                if left.key.weight != right.key.weight {
                    return left.key.weight > right.key.weight
                }
                if left.key.secondaryWeight != right.key.secondaryWeight {
                    return left.key.secondaryWeight > right.key.secondaryWeight
                }
                if left.key.matchesOwnName != right.key.matchesOwnName {
                    return left.key.matchesOwnName
                }
                if left.key.firstMatchLocation != right.key.firstMatchLocation {
                    return left.key.firstMatchLocation < right.key.firstMatchLocation
                }
                if left.key.displayNameLength != right.key.displayNameLength {
                    return left.key.displayNameLength < right.key.displayNameLength
                }
                return left.key.displayName < right.key.displayName
            }
            .prefix(limit)
            .map(\.verdict)
    }
}
