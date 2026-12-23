import AppKit

/// Every page of the example app, in sidebar order. To add one, put its view controller under
/// `Demos/` and append a `Demo` here.
@MainActor
enum DemoCatalog {
    static let all: [Demo] = [
        Demo(identifier: "navigationOverlay", title: "Navigation Overlay") { stateName in
            NavigationOverlayDemoViewController(
                initialState: stateName.flatMap(NavigationOverlayDemoViewController.InitialState.init(rawValue:))
            )
        },
        Demo(identifier: "exhibitGallery", title: "Exhibit Gallery") { stateName in
            ExhibitGalleryDemoViewController(
                initialState: stateName.flatMap(ExhibitGalleryDemoViewController.InitialState.init(rawValue:))
            )
        },
        Demo(identifier: "editorBottomBar", title: "Editor Bottom Bar") { stateName in
            EditorBottomBarDemoViewController(
                initialState: stateName.flatMap(EditorBottomBarDemoViewController.InitialState.init(rawValue:))
            )
        },
    ]

    /// The index of the demo `identifier` names, or the first one when it names none.
    static func initialIndex(for identifier: String?) -> Int {
        all.firstIndex { $0.identifier == identifier } ?? 0
    }
}
