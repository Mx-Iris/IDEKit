import Foundation

extension String {
    /// The text with a space in place of its line breaks, for a label that has room for one line.
    ///
    /// Such a label gets higher by a line for every line break in its text. `usesSingleLineMode` doesn't
    /// change that.
    var onOneLine: String {
        split(whereSeparator: \.isNewline).joined(separator: " ")
    }
}
