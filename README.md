# IDEKit

A zero-RxSwift desktop IDE shell framework for macOS (`Swift 6`, `macOS 14+`), split into two library products. `IDEKitCore` also builds for iOS 17, Mac Catalyst 17, tvOS 17 and visionOS 1:

- **`IDEKitCore`** — Pure Swift, zero-third-party-dependency, AppKit-free state machines and algorithms:
  - Multi-pane, multi-tab editor state machine (`EditorArea<Entry>`, `EditorPane`, `DocumentTab`, `NavigationHistory`, `EditorLayout`, `TabBarSnapshot`, `EditorPaneBarMetrics`, `EditorTabStripMetrics`)
  - Xcode-style activity reporting and scheduling (`ActivityRunTracker`, `ActivityReportSelector`, `ToolbarActivityState`, `ActivityTextSegment`)
  - Locale-independent navigator text filtering (`NavigatorTextFilter`), pluggable matching (`FilterMatching`, `SubstringFilterMatcher`, `OpenQuicklyRanking`), and semantic row text (`RowText`)
- **`IDEKit`** — Re-exports `IDEKitCore` and provides AppKit views and closure-based `AppKitPlus` adapters without `RxSwift`, `CocoaCoordinator`, `SnapKit`, or `SFSymbols`:
  - Toolbar items & activity displays (`TitleToolbarItem`, `TitleActivityIndicatorView`, `TitleDocumentIcon`, `NavigationHistoryToolbarItem`, `ToolbarActivityView`, `ActivityProgressRing`, `ToolbarPopoverPicker`, `ToolbarPopoverPickerToolbarView`, `PopoverMenuItemCellView`)
  - Split & navigator containers (`EditorSplitView`, `NavigatorTabViewController`, `AreaSegmentedControl`, `IDENavigationController`)
  - Closure-driven `AppKitPlus` adapters (`EditorTabBarAdapter`, `EditorJumpBarPathControl`, `EditorJumpBarAdapter`, `NavigatorTextFilterFieldAdapter`, `NavigationPopoverAdapter`, `FindModePathControlAdapter`, `FindQueryFieldMenuAdapter`)
  - Presentation & canvas helpers (`RowTextStyle`, `CommonLoadingView`, `NSView+Skeleton`, `SkeletonPlaceholderView`, `CanvasControlsView`, `IconTitleTagRowLayout`)

## Traits

- `AppleInternal` (**enabled by default**): Forwards `UIFoundation`'s `AppleInternal` trait for `ScrollPocketBarView` and vibrancy compositing filters (`plusL`/`plusD`). Disable with `--disable-default-traits` for a public-AppKit-only build.

## Usage

Add `IDEKit` to your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/Mx-Iris/IDEKit", from: "0.1.1"),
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

## Documentation

See [`Documentations/README.md`](Documentations/README.md) for architecture guides, AppKit regression contracts, and evolution proposals.

## License

MIT License. See [`LICENSE`](LICENSE).
