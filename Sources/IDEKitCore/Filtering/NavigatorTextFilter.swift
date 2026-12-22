import Foundation

/// Tokenized text filter for sidebar navigators, matching Xcode 27's navigator filter grammar
/// (`DVTTextFilterExpression`) with `!x` / `\!x` exclusion support and strictly locale-independent
/// comparisons.
public struct NavigatorTextFilter: Hashable, Sendable {
    public enum Comparison: Hashable, Sendable, CaseIterable {
        /// Matches when the name contains the value, ignoring case and diacritics.
        case contains
        /// Matches when the name does not contain the value, ignoring case and diacritics.
        case doesNotContain
        /// Matches when the name begins with the value, ignoring case.
        case beginsWith
        /// Matches when the name ends with the value, ignoring case.
        case endsWith
        /// Matches a wildcard pattern (`*`, `?`, `\`) anywhere in the name, ignoring case.
        case like
    }

    public struct Term: Hashable, Sendable {
        public var comparison: Comparison
        public var value: String

        public init(comparison: Comparison, value: String) {
            self.comparison = comparison
            self.value = value
        }
    }

    /// Committed filter tokens in order.
    public var terms: [Term]

    /// Text still being typed after the last token.
    public var typedText: String

    public init(terms: [Term] = [], typedText: String = "") {
        self.terms = terms
        self.typedText = typedText
    }

    public static let empty = NavigatorTextFilter()

    /// Terms parsed from `typedText`, excluding empty values (such as a lone `*` still being typed)
    /// so the list does not flash empty mid-keystroke.
    public var typedTerms: [Term] {
        Self.terms(parsing: typedText).filter { !$0.value.isEmpty }
    }

    /// Committed token terms followed by parsed typed terms (combined with logical AND).
    public var allTerms: [Term] {
        terms + typedTerms
    }

    /// `true` when no committed tokens and no non-empty typed terms are present.
    public var isEmpty: Bool {
        terms.isEmpty && typedTerms.isEmpty
    }
}

// MARK: - Parsing

public extension NavigatorTextFilter {
    private static let specialCharacters: Set<Character> = ["*", "?", "\\"]

    /// Parses `text` into filter terms by splitting on unescaped whitespace (`\ ` keeps a space):
    /// - plain text -> `.contains`
    /// - `!x` (plain `x`, non-empty) -> `.doesNotContain`
    /// - `\!x` (plain `x`) -> `.contains("!x")`
    /// - `*x` (plain `x`) -> `.endsWith` (lone `*` -> `.endsWith("")`)
    /// - `x*` (plain `x`) -> `.beginsWith`
    /// - any other fragment containing `*`, `?`, or `\` -> `.like`
    static func terms(parsing text: String) -> [Term] {
        fragments(of: text).map(term(forFragment:))
    }

    /// Formats `term` back into an editing string that round-trips through `terms(parsing:)`.
    static func editingString(for term: Term) -> String {
        let escapedSpaces = term.value.replacingOccurrences(of: " ", with: "\\ ")
        switch term.comparison {
        case .contains:
            return term.value.count > 1 && term.value.hasPrefix("!") ? "\\" + escapedSpaces : escapedSpaces
        case .like:
            return escapedSpaces
        case .doesNotContain:
            return "!" + escapedSpaces
        case .beginsWith:
            return escapedSpaces + "*"
        case .endsWith:
            return "*" + escapedSpaces
        }
    }

    package static func fragments(of text: String) -> [String] {
        var fragments: [String] = []
        var currentFragment = ""
        var characterIndex = text.startIndex
        while characterIndex < text.endIndex {
            let character = text[characterIndex]
            let nextCharacterIndex = text.index(after: characterIndex)
            if character == "\\", nextCharacterIndex < text.endIndex, text[nextCharacterIndex] == " " {
                currentFragment.append(" ")
                characterIndex = text.index(after: nextCharacterIndex)
                continue
            }
            if character.isWhitespace {
                if !currentFragment.isEmpty {
                    fragments.append(currentFragment)
                    currentFragment = ""
                }
            } else {
                currentFragment.append(character)
            }
            characterIndex = nextCharacterIndex
        }
        if !currentFragment.isEmpty {
            fragments.append(currentFragment)
        }
        return fragments
    }

    package static func term(forFragment fragment: String) -> Term {
        func isPlainText(_ substring: Substring) -> Bool {
            !substring.contains { specialCharacters.contains($0) }
        }
        if fragment.hasPrefix("\\!"), isPlainText(fragment.dropFirst(2)) {
            return Term(comparison: .contains, value: String(fragment.dropFirst()))
        }
        if isPlainText(fragment[...]) {
            if fragment.count > 1, fragment.first == "!" {
                return Term(comparison: .doesNotContain, value: String(fragment.dropFirst()))
            }
            return Term(comparison: .contains, value: fragment)
        }
        if fragment.hasPrefix("*"), isPlainText(fragment.dropFirst()) {
            return Term(comparison: .endsWith, value: String(fragment.dropFirst()))
        }
        if fragment.hasSuffix("*"), isPlainText(fragment.dropLast()) {
            return Term(comparison: .beginsWith, value: String(fragment.dropLast()))
        }
        return Term(comparison: .like, value: fragment)
    }
}

// MARK: - Matching

public extension NavigatorTextFilter {
    /// Compiles all terms once for repeated matching across many candidate names.
    func makeMatcher(isCaseSensitive: Bool = false) -> Matcher {
        Matcher(terms: allTerms, isCaseSensitive: isCaseSensitive)
    }

    struct Matcher: Sendable {
        public static let empty = Matcher(terms: [])

        public let compiledTerms: [CompiledTerm]

        public init(terms: [Term], isCaseSensitive: Bool = false) {
            self.compiledTerms = terms.map { CompiledTerm(term: $0, isCaseSensitive: isCaseSensitive) }
        }

        public var isEmpty: Bool {
            compiledTerms.isEmpty
        }

        public func matches(_ name: String) -> Bool {
            compiledTerms.allSatisfy { $0.matches(name) }
        }
    }

    struct CompiledTerm: Sendable {
        public let term: Term

        /// Explicitly locale-independent compare options so code identifiers never fail under
        /// locales such as Turkish (`tr_TR`) where `I` pairs with `ı`.
        private let compareOptions: String.CompareOptions

        private let likeExpression: NSRegularExpression?

        public init(term: Term, isCaseSensitive: Bool) {
            self.term = term
            let caseOptions: String.CompareOptions = isCaseSensitive ? [] : [.caseInsensitive]
            switch term.comparison {
            case .contains, .doesNotContain:
                self.compareOptions = caseOptions.union(.diacriticInsensitive)
            case .beginsWith:
                self.compareOptions = caseOptions.union(.anchored)
            case .endsWith:
                self.compareOptions = caseOptions.union([.anchored, .backwards])
            case .like:
                self.compareOptions = caseOptions
            }
            if term.comparison == .like {
                self.likeExpression = try? NSRegularExpression(
                    pattern: Self.regularExpressionPattern(forWildcardPattern: term.value),
                    options: isCaseSensitive ? [.dotMatchesLineSeparators] : [.caseInsensitive, .dotMatchesLineSeparators]
                )
            } else {
                self.likeExpression = nil
            }
        }

        public var isExclusion: Bool {
            term.comparison == .doesNotContain
        }

        public func matches(_ name: String) -> Bool {
            switch term.comparison {
            case .contains, .beginsWith, .endsWith:
                return name.range(of: term.value, options: compareOptions) != nil
            case .doesNotContain:
                return name.range(of: term.value, options: compareOptions) == nil
            case .like:
                guard let likeExpression else { return false }
                return likeExpression.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)) != nil
            }
        }

        package static func regularExpressionPattern(forWildcardPattern wildcardPattern: String) -> String {
            var regularExpressionPattern = ""
            var isEscaping = false
            for character in wildcardPattern {
                if isEscaping {
                    regularExpressionPattern += NSRegularExpression.escapedPattern(for: String(character))
                    isEscaping = false
                    continue
                }
                switch character {
                case "\\":
                    isEscaping = true
                case "*":
                    regularExpressionPattern += ".*"
                case "?":
                    regularExpressionPattern += "."
                default:
                    regularExpressionPattern += NSRegularExpression.escapedPattern(for: String(character))
                }
            }
            if isEscaping {
                regularExpressionPattern += NSRegularExpression.escapedPattern(for: "\\")
            }
            return regularExpressionPattern
        }
    }
}
