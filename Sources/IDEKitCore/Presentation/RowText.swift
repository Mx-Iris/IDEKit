import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Semantic description of a list or search result row's text as runs of roles, keeping view models
/// independent of AppKit fonts and colors.
public struct RowText: Hashable, Sendable {
    public enum Role: Hashable, Sendable {
        /// Primary row title.
        case primary
        /// Secondary text such as a subtitle or unmatched portion in Open Quickly.
        case secondary
        /// Dimmed unmatched portion in sidebar rows.
        case tertiary
        /// Characters matched by a filter or search query.
        case emphasized
        /// Surrounding code line of a Find hit.
        case hitLine
        /// Unresolved, loading, or failed Find row target.
        case unresolved
    }

    public struct Run: Hashable, Sendable {
        public var string: String
        public var role: Role

        public init(_ string: String, role: Role = .primary) {
            self.string = string
            self.role = role
        }
    }

    public var runs: [Run]

    /// Optional explicit point size; `nil` defers to the rendering style.
    public var fontSize: CGFloat?

    public init(_ string: String, role: Role = .primary, fontSize: CGFloat? = nil) {
        self.init(runs: [Run(string, role: role)], fontSize: fontSize)
    }

    public init(runs: [Run], fontSize: CGFloat? = nil) {
        self.runs = runs
        self.fontSize = fontSize
    }

    public static let empty = RowText(runs: [])

    /// Plain text concatenated across all runs, for type-select and accessibility.
    public var string: String {
        runs.map(\.string).joined()
    }

    /// Returns a copy where UTF-16 `ranges` receive `role`, merging adjacent runs with equal roles.
    /// Ranges that are negative, out of bounds, or overflow `Int` are safely ignored.
    public func marking(_ ranges: [NSRange], as role: Role) -> RowText {
        let text = string as NSString
        let totalLength = text.length
        var roles: [Role] = []
        roles.reserveCapacity(totalLength)
        for run in runs {
            roles.append(contentsOf: repeatElement(run.role, count: (run.string as NSString).length))
        }
        for range in ranges {
            guard range.location >= 0,
                  range.length >= 0,
                  range.location <= totalLength - range.length
            else { continue }
            for utf16Index in range.location..<(range.location + range.length) {
                roles[utf16Index] = role
            }
        }
        var markedRuns: [Run] = []
        var runStart = 0
        while runStart < roles.count {
            var runEnd = runStart + 1
            while runEnd < roles.count, roles[runEnd] == roles[runStart] {
                runEnd += 1
            }
            let substring = text.substring(with: NSRange(location: runStart, length: runEnd - runStart))
            markedRuns.append(Run(substring, role: roles[runStart]))
            runStart = runEnd
        }
        return RowText(runs: markedRuns, fontSize: fontSize)
    }
}
