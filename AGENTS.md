# IDEKit Agent Instructions

## Package Layout

- `Sources/IDEKitCore/`: Zero-third-party-dependency, zero-AppKit pure Swift layer (`EditorArea/` with `EditorPaneTarget`, `Activity/`, `Filtering/`, `Presentation/`, `Gallery/`). Re-exported by `IDEKit`.
- `Sources/IDEKit/`: macOS AppKit IDE shell layer (`Toolbar/`, `Containers/`, `Adapters/`, `NavigationOverlay/`, `Gallery/`, `BottomBar/`, `Presentation/`, `Canvas/`), depending only on `IDEKitCore`, `UIFoundation`, and `AppKitPlus-Release`. Zero `RxSwift`, zero `CocoaCoordinator`, zero `SnapKit`, zero `SFSymbols`.
- `Tests/TestingSupport/`: Shared test helpers (`TestWindowHost`, `InMemoryFilterFieldStateStore`, etc.). Not exported as a library product.
- `Tests/IDEKitCoreTests/` & `Tests/IDEKitTests/`: Swift Testing suites.
- `Examples/IDEKitExample/`: Demo browser app (not a package target), referencing this package as `../..` with its default traits.

## Hard Invariants

1. **Zero reactive / third-party bloat**: Never introduce `RxSwift`, `Combine`, `CocoaCoordinator`, `SnapKit`, `SFSymbols`, `Ifrit`, or `FuzzySearch`. Adapters expose clean closure callbacks and injectable storage protocols.
2. **Dual `AppleInternal` trait support**: `IDEKit` defines the default-enabled `AppleInternal` trait forwarding to `UIFoundation`. Both the default configuration and `--disable-default-traits` (public AppKit fallback) must compile and pass all tests with zero warnings.
3. **Preserve AppKit / macOS 26–27 regression contracts**: Never alter `TitleToolbarItem` layout priorities (199 / 198 / 150 / 300) or `compressedMinSize` padding, `TitleActivityIndicatorView` `allowsGroupOpacity = false` / `trackLayer` hierarchy, `ToolbarActivityView` `legacyBackgroundHuggingPriority = 1`, `EditorSplitView` macOS 27 redraw hooks, `NavigatorTabViewController` `NSTabView` property-init style, `EditorTabBarAdapter` `isHandlingClose` guard, `EditorJumpBarAdapter` `selectedItem` revert, `NavigationPopoverAdapter` `lastCloseEventTimestamp`, how `NavigationOverlayWindow` takes events and goes away, how the exhibit gallery (`Gallery/`) lays out its page, scrolls and hands over the keyboard focus, or how the editor bottom bar (`BottomBar/`) hands over its items and lies over the content without reading [`Documentations/Internal/AppKitRegressionContracts.md`](Documentations/Internal/AppKitRegressionContracts.md).
4. **Locale-independent code matching**: Never use `localizedStandardContains` in `NavigatorTextFilter` or `NavigationPopoverAdapter` (breaks under `tr_TR` locale).
5. **Swift 6 strict concurrency & full descriptive identifiers**: Zero warnings; no single-letter generic parameters; no abbreviated identifiers (`ID` is only used as the Swift `Identifiable` associated type bound via `typealias ID = ...Identifier`).
6. **`IDEKitCore` builds for every platform `Package.swift` declares** (iOS, Mac Catalyst, tvOS and visionOS besides macOS): no AppKit, and nothing newer than those floors. `IDEKit` builds for macOS only.
7. **The repository is public**: no path of the machine you work on, no name of a private project or repository, in code, tests, documents or commit messages. Write "a host app" instead. Addresses read out of Xcode's binaries may stay; name the Xcode build they come from.

## Build & Test

- Default configuration (`AppleInternal` enabled):
  ```bash
  swift test
  ```
- Public-only configuration (`AppleInternal` disabled):
  ```bash
  swift test --disable-default-traits
  ```
- An exit status of 0 is not enough: the output must also hold three `Test run with … tests … passed` lines, one per test target. On macOS 27.2 the system ends a test process a moment after it starts handling events, with status 0 and the rest of its tests not run. So tests never call `performClick(_:)` and never post events; send the action, or hand the event to the view's or window's own method.
- Local dependency override: prefix with `USING_LOCAL_DEPENDENCIES=1` when testing against a sibling `UIFoundation` checkout (`AppKitPlus-Release` is declared via remote URL to match `UIFoundation`'s package identity without SwiftPM identity warnings).
- `IDEKitCore` for the other platforms, once per platform it declares:
  ```bash
  xcodebuild build -scheme IDEKitCore -destination 'generic/platform=iOS Simulator' -derivedDataPath <build directory>
  ```

## Example App

- Build (Xcode 27.1 or later, for the JSON project format). It builds from any checkout, `.worktrees/` included:
  ```bash
  xcodebuild build -project Examples/IDEKitExample/IDEKitExample.xcodeproj -scheme IDEKitExample -derivedDataPath <build directory>
  ```
- Launch arguments, for opening a page without a click: `-IDEKitExampleDemo <identifier>` picks the page (`navigationOverlay`, `exhibitGallery`, `editorBottomBar`), `-IDEKitExampleState <state>` is handed to that page. Unknown values are ignored.
  - `navigationOverlay` takes `region` and `edge`: the overlay up, on the left pane or on its right edge.
  - `exhibitGallery` takes `longContent`: a card of 5000 lines, scrolled to its middle. It prints how many of the lines are laid out; add `--stdout <file>` to `open` to read that. `floatingHeader` is the same place on the page in its usual order, to look at the header floating at the top. `selection` starts with an expanded and a collapsed card selected; the rings are light until the page has the keyboard focus.
  - `editorBottomBar` takes `trailingPane`: the focus in the editor on the right. `narrow`: an editor area too narrow for the position of the caret. `scrolledToEnd`: both editors at the end of their text, to look at the last lines above the bar.
  ```bash
  open -g -n <path>/IDEKitExample.app --args -IDEKitExampleDemo navigationOverlay
  ```
- To add a page, put its view controller under `IDEKitExample/Demos/` and append a `Demo` to `DemoCatalog.all`. The source folder is synchronized with the project, so the project file needs no edit.

## Documentation

Read [`Documentations/README.md`](Documentations/README.md) for the full documentation index. Keep the index updated whenever adding or renaming documentation.
