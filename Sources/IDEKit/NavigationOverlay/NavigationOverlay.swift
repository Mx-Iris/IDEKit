import AppKit

/// A transparent layer over a window that lets the user pick one of several places in it.
@MainActor
public final class NavigationOverlay<TargetIdentifier: Hashable> {
    private let targets: [NavigationOverlayTarget<TargetIdentifier>]
    private let initialTargetIdentifier: TargetIdentifier?
    private let accessibilityTitle: String

    /// The selection in progress.
    private var session: NavigationOverlaySession?

    /// The target named by `initialTargetIdentifier` is highlighted first, or else the first of
    /// `targets`. `accessibilityTitle` tells VoiceOver what the choice is for.
    public init(
        targets: [NavigationOverlayTarget<TargetIdentifier>],
        initialTargetIdentifier: TargetIdentifier? = nil,
        accessibilityTitle: String
    ) {
        self.targets = targets
        self.initialTargetIdentifier = initialTargetIdentifier
        self.accessibilityTitle = accessibilityTitle
    }

    /// Covers `window` until the user picks a target or gives up, and returns the pick.
    public func selectTarget(in window: NSWindow) async -> TargetIdentifier? {
        cancel()
        guard !targets.isEmpty else { return nil }

        let session = NavigationOverlaySession(
            targets: targets.enumerated().map { index, target in
                NavigationOverlayTarget(
                    id: index,
                    views: target.views,
                    shape: target.shape,
                    label: target.label,
                    accessibilityLabel: target.accessibilityLabel
                )
            },
            initialTargetIndex: targets.firstIndex { $0.id == initialTargetIdentifier } ?? 0,
            accessibilityTitle: accessibilityTitle
        )
        self.session = session
        let selectedIndex = await withCheckedContinuation { continuation in
            session.present(over: window) { selectedIndex in
                continuation.resume(returning: selectedIndex)
            }
        }
        // A later selection may have taken this one's place while it was being reported.
        if self.session === session {
            self.session = nil
        }
        return selectedIndex.map { targets[$0].id }
    }

    /// Ends a selection in progress with no target.
    public func cancel() {
        session?.finish(with: nil)
    }
}
