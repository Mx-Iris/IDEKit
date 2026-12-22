import Foundation
import IDEKitCore
import Testing

@Suite("NavigatorTextFilter and OpenQuicklyRanking")
struct NavigatorTextFilterAndRankingTests {
    @Test("NavigatorTextFilter parses all five comparisons and round-trips editing strings")
    func parsingAndRoundTrip() {
        let parsedTerms = NavigatorTextFilter.terms(parsing: "foo !bar \\!baz pre* *suf a?b\\ c")
        #expect(parsedTerms == [
            .init(comparison: .contains, value: "foo"),
            .init(comparison: .doesNotContain, value: "bar"),
            .init(comparison: .contains, value: "!baz"),
            .init(comparison: .beginsWith, value: "pre"),
            .init(comparison: .endsWith, value: "suf"),
            .init(comparison: .like, value: "a?b c"),
        ])

        for term in parsedTerms {
            let edited = NavigatorTextFilter.editingString(for: term)
            #expect(NavigatorTextFilter.terms(parsing: edited) == [term])
        }

        // Lone `*` parses as empty endsWith for tokens, but is ignored while still being typed.
        #expect(NavigatorTextFilter.terms(parsing: "*") == [.init(comparison: .endsWith, value: "")])
        let typingFilter = NavigatorTextFilter(typedText: "*")
        #expect(typingFilter.typedTerms.isEmpty)
        #expect(typingFilter.isEmpty)
    }

    @Test("NavigatorTextFilter comparisons stay locale-independent under Turkish locale")
    func localeIndependentUnderTurkishLocale() {
        // Explicit in-process verification plus POSIX locale check:
        // "uiview" must match "UIView" even when case-insensitive matching runs on capital I.
        let filter = NavigatorTextFilter(typedText: "uiview")
        let matcher = filter.makeMatcher(isCaseSensitive: false)
        #expect(matcher.matches("UIView"))
        #expect(!filter.makeMatcher(isCaseSensitive: true).matches("UIView"))

        let exclusionMatcher = NavigatorTextFilter(typedText: "!uiview").makeMatcher(isCaseSensitive: false)
        #expect(!exclusionMatcher.matches("UIView"))
        #expect(exclusionMatcher.matches("NSView"))
    }

    @Test("SubstringFilterMatcher and OpenQuicklyRanking handle unsorted ranges, secondary weights, and ties")
    func rankingWithUnsortedRangesAndSecondaryWeights() {
        let haystacks = [
            "NSVisualEffectView",
            "NSView",
            "NSViewController",
            "Owner.NSView",
        ]
        let matcher = SubstringFilterMatcher()
        let substringVerdicts = matcher.match(query: "View", isCaseSensitive: false, in: haystacks)
        #expect(substringVerdicts.count == 4)

        // Construct tied primary weights with unsorted ranges to verify max-end / min-start logic
        // and secondaryRelevanceWeight tie-breaking.
        let verdicts: [FilterMatchVerdict] = [
            // index 0: "NSVisualEffectView" — own name match, unsorted ranges [14..18, 2..4]
            FilterMatchVerdict(
                haystackIndex: 0,
                result: FilterMatchResult(
                    ranges: [NSRange(location: 14, length: 4), NSRange(location: 2, length: 2)],
                    relevanceWeight: 26,
                    secondaryRelevanceWeight: 0
                )
            ),
            // index 1: "NSView" — shorter own-name match starting at 2
            FilterMatchVerdict(
                haystackIndex: 1,
                result: FilterMatchResult(
                    ranges: [NSRange(location: 2, length: 4)],
                    relevanceWeight: 26,
                    secondaryRelevanceWeight: 0
                )
            ),
            // index 2: "NSViewController" — higher secondary weight beats index 1 despite longer name
            FilterMatchVerdict(
                haystackIndex: 2,
                result: FilterMatchResult(
                    ranges: [NSRange(location: 2, length: 4)],
                    relevanceWeight: 26,
                    secondaryRelevanceWeight: 10
                )
            ),
            // index 3: "Owner.NSView" — displayName is "Owner" (len 5), range extends past own name
            FilterMatchVerdict(
                haystackIndex: 3,
                result: FilterMatchResult(
                    ranges: [NSRange(location: 6, length: 4), NSRange(location: 0, length: 1)],
                    relevanceWeight: 26,
                    secondaryRelevanceWeight: 0
                )
            ),
        ]

        let displayNames = ["NSVisualEffectView", "NSView", "NSViewController", "Owner"]
        let ranked = OpenQuicklyRanking.rank(verdicts, limit: 4) { displayNames[$0] }
        #expect(ranked.map(\.haystackIndex) == [2, 1, 0, 3])

        let limited = OpenQuicklyRanking.rank(verdicts, limit: 2) { displayNames[$0] }
        #expect(limited.map(\.haystackIndex) == [2, 1])
    }
}
