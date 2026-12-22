import Foundation
import IDEKitCore
import Testing

@Suite("RowText")
struct RowTextTests {
    @Test("RowText.marking applies roles, merges adjacent runs, and ignores invalid or overflowing ranges")
    func markingAndOverflowSafety() {
        let initialText = RowText("NSOutlineView", role: .secondary, fontSize: 13)
        let marked = initialText.marking(
            [
                NSRange(location: 2, length: 3),
                NSRange(location: 5, length: 4), // adjacent -> merges into "Outline"
                NSRange(location: -1, length: 2),
                NSRange(location: 100, length: 2),
                NSRange(location: Int.max, length: 1),
            ],
            as: .emphasized
        )

        #expect(marked.fontSize == 13)
        #expect(marked.string == "NSOutlineView")
        #expect(marked.runs == [
            RowText.Run("NS", role: .secondary),
            RowText.Run("Outline", role: .emphasized),
            RowText.Run("View", role: .secondary),
        ])
    }
}
