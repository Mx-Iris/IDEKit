# IDEKit Agent Instructions

## Package Layout

- `Sources/IDEKitCore/`: Zero-third-party-dependency, zero-AppKit pure Swift layer (`EditorArea/`, `Activity/`, `Filtering/`, `Presentation/`). Re-exported by `IDEKit`.
- `Sources/IDEKit/`: macOS AppKit IDE shell layer (`Toolbar/`, `Containers/`, `Adapters/`, `Presentation/`, `Canvas/`), depending only on `IDEKitCore`, `UIFoundation`, and `AppKitPlus-Release`. Zero `RxSwift`, zero `CocoaCoordinator`, zero `SnapKit`, zero `SFSymbols`.
- `Tests/TestingSupport/`: Shared test helpers (`TestWindowHost`, `InMemoryFilterFieldStateStore`, etc.). Not exported as a library product.
- `Tests/IDEKitCoreTests/` & `Tests/IDEKitTests/`: Swift Testing suites.

## Hard Invariants

1. **Zero reactive / third-party bloat**: Never introduce `RxSwift`, `Combine`, `CocoaCoordinator`, `SnapKit`, `SFSymbols`, `Ifrit`, or `FuzzySearch`. Adapters expose clean closure callbacks and injectable storage protocols.
2. **Dual `AppleInternal` trait support**: `IDEKit` defines the default-enabled `AppleInternal` trait forwarding to `UIFoundation`. Both the default configuration and `--disable-default-traits` (public AppKit fallback) must compile and pass all tests with zero warnings.
3. **Preserve AppKit / macOS 26–27 regression contracts**: Never alter `TitleToolbarItem` layout priorities (199 / 198 / 150 / 300) or `compressedMinSize` padding, `TitleActivityIndicatorView` `allowsGroupOpacity = false` / `trackLayer` hierarchy, `ToolbarActivityView` `legacyBackgroundHuggingPriority = 1`, `EditorSplitView` macOS 27 redraw hooks, `NavigatorTabViewController` `NSTabView` property-init style, `EditorTabBarAdapter` `isHandlingClose` guard, `EditorJumpBarAdapter` `selectedItem` revert, or `NavigationPopoverAdapter` `lastCloseEventTimestamp` without reading [`Documentations/Internal/AppKitRegressionContracts.md`](Documentations/Internal/AppKitRegressionContracts.md).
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
- Local dependency override: prefix with `USING_LOCAL_DEPENDENCIES=1` when testing against a sibling `UIFoundation` checkout (`AppKitPlus-Release` is declared via remote URL to match `UIFoundation`'s package identity without SwiftPM identity warnings).
- `IDEKitCore` for the other platforms, once per platform it declares:
  ```bash
  xcodebuild build -scheme IDEKitCore -destination 'generic/platform=iOS Simulator' -derivedDataPath <build directory>
  ```

## Documentation

Read [`Documentations/README.md`](Documentations/README.md) for the full documentation index. Keep the index updated whenever adding or renaming documentation.
