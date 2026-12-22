import AppKit

/// One page of the example app.
struct Demo {
    /// The value `-IDEKitExampleDemo` selects the page by.
    let identifier: String

    /// The name in the sidebar and the window's title.
    let title: String

    /// Builds the page, each time it is selected. `stateName` is the value of `-IDEKitExampleState`
    /// for the page opened at launch and `nil` afterwards; a page ignores a name it does not know.
    let makeViewController: @MainActor (_ stateName: String?) -> NSViewController
}
