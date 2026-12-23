# IDEKit

A zero-RxSwift desktop IDE shell framework for macOS (`Swift 6`, `macOS 14+`), split into two library products. `IDEKitCore` also builds for iOS 17, Mac Catalyst 17, tvOS 17 and visionOS 1:

- **`IDEKitCore`** — Pure Swift, zero-third-party-dependency, AppKit-free state machines and algorithms:
  - Multi-pane, multi-tab editor state machine (`EditorArea<Entry>`, `EditorPane`, `DocumentTab`, `NavigationHistory`, `EditorLayout`, `EditorPaneTarget`, `TabBarSnapshot`, `EditorPaneBarMetrics`, `EditorTabStripMetrics`)
  - Xcode-style activity reporting and scheduling (`ActivityRunTracker`, `ActivityReportSelector`, `ToolbarActivityState`, `ActivityTextSegment`)
  - Locale-independent navigator text filtering (`NavigatorTextFilter`), pluggable matching (`FilterMatching`, `SubstringFilterMatcher`, `OpenQuicklyRanking`), and semantic row text (`RowText`)
- **`IDEKit`** — Re-exports `IDEKitCore` and provides AppKit views and closure-based `AppKitPlus` adapters without `RxSwift`, `CocoaCoordinator`, `SnapKit`, or `SFSymbols`:
  - Toolbar items & activity displays (`TitleToolbarItem`, `TitleActivityIndicatorView`, `TitleDocumentIcon`, `NavigationHistoryToolbarItem`, `ToolbarActivityView`, `ActivityProgressRing`, `ToolbarPopoverPicker`, `ToolbarPopoverPickerToolbarView`, `PopoverMenuItemCellView`)
  - Split & navigator containers (`EditorSplitView`, `NavigatorTabViewController`, `AreaSegmentedControl`, `IDENavigationController`)
  - Navigation overlay for picking the pane an entry opens in, or the place for a new one, with the keyboard or the pointer (`NavigationOverlay`, `NavigationOverlayTarget`)
  - Exhibit gallery, a scrolling page of collapsible cards with content of any height, such as the code around every reference to a symbol (`ExhibitGalleryViewController`, `Exhibit`, `ExhibitVisibleRectObserving`, `ExhibitScrollPlacement`)
  - Bottom bar for an editor area, with buttons of the host at its ends and items of the focused pane between them, such as the position of the caret (`EditorBottomBarContainerView`, `EditorBottomBar`, `EditorBottomBarContent`, `EditorStatusTextItem`)
  - Closure-driven `AppKitPlus` adapters (`EditorTabBarAdapter`, `EditorJumpBarPathControl`, `EditorJumpBarAdapter`, `NavigatorTextFilterFieldAdapter`, `NavigationPopoverAdapter`, `FindModePathControlAdapter`, `FindQueryFieldMenuAdapter`)
  - Presentation & canvas helpers (`RowTextStyle`, `CommonLoadingView`, `NSView+Skeleton`, `SkeletonPlaceholderView`, `CanvasControlsView`, `IconTitleTagRowLayout`)

## Traits

- `AppleInternal` (**enabled by default**): Forwards `UIFoundation`'s `AppleInternal` trait for `ScrollPocketBarView`, vibrancy compositing filters (`plusL`/`plusD`) and the scroll edge effect below the editor bottom bar, which has a system material without it. Disable with `--disable-default-traits` for a public-AppKit-only build.

## Usage

Add `IDEKit` to your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/Mx-Iris/IDEKit", from: "0.1.2"),
]
```

Depend on `IDEKitCore` in domain/view-model targets to keep them free of AppKit, and on `IDEKit` in macOS UI targets:

```swift
import IDEKit

struct SymbolStep: EditorNavigationEntry {
    let symbolName: String
    let detail: String

    static func == (left: Self, right: Self) -> Bool { left.symbolName == right.symbolName }
    func hash(into hasher: inout Hasher) { hasher.combine(symbolName) }
    func hasSameContent(as other: Self) -> Bool { detail == other.detail }
}

var editorArea = EditorArea<SymbolStep>()
editorArea.open(SymbolStep(symbolName: "NSView", detail: "Class"), in: .focusedTab)
```

To let the user pick the pane, or a place for a new one, see [`Documentations/Guides/NavigationOverlay.md`](Documentations/Guides/NavigationOverlay.md). To show many snippets on one page, see [`Documentations/Guides/ExhibitGallery.md`](Documentations/Guides/ExhibitGallery.md). For a bar along the bottom of the editor area, see [`Documentations/Guides/EditorBottomBar.md`](Documentations/Guides/EditorBottomBar.md).

## Example App

Open `Examples/IDEKitExample/IDEKitExample.xcodeproj` in Xcode 27.1 or later and run the `IDEKitExample` scheme, or build it from the command line:

```bash
xcodebuild -project Examples/IDEKitExample/IDEKitExample.xcodeproj -scheme IDEKitExample build
```

`-IDEKitExampleDemo <identifier>` opens a page at launch (`navigationOverlay`, `exhibitGallery`, `editorBottomBar`), and `-IDEKitExampleState <state>` starts that page in a given state. Unknown values are ignored.

## Documentation

See [`Documentations/README.md`](Documentations/README.md) for architecture guides, AppKit regression contracts, and evolution proposals.

## License

MIT License. See [`LICENSE`](LICENSE).
