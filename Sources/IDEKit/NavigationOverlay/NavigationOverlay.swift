import AppKit

/// A transparent layer over a window that lets the user pick one of several places in it.
@MainActor
public final class NavigationOverlay<TargetIdentifier: Hashable> {
    private let targets: [NavigationOverlayTarget<TargetIdentifier>]
    private let initialTargetIdentifier: TargetIdentifier?
    private let accessibilityTitle: String

    /// Which target an arrow key moves to, or `nil` to stay. Left unset, the nearest target in that
    /// direction is taken; that is also the rule while ⌘ is held, which skips the edges.
    ///
    /// Read when a selection begins. A target that has no visible area left is never moved to.
    public var targetIdentifierForMove: ((_ direction: MoveDirection, _ current: TargetIdentifier) -> TargetIdentifier?)?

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
    ///
    /// Turning to something else is giving up, too: another app, a menu or another window, `window`
    /// itself included. So is anything that takes `window` off the screen, a new overlay over it, and
    /// cancelling the task. `window` is key again afterwards, unless another one has become key.
    /// Returns `nil` at once if `window` is not on screen to begin with.
    public func selectTarget(in window: NSWindow) async -> TargetIdentifier? {
        guard !Task.isCancelled else { return nil }
        cancel()
        guard !targets.isEmpty,
              window.isVisible || !NavigationOverlayRequirements.needsWindowOnScreen
        else { return nil }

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
        session.targetIndexForMove = targetIdentifierForMove.map { [targets] targetIdentifierForMove in
            { direction, currentIndex in
                let identifier = targetIdentifierForMove(direction, targets[currentIndex].id)
                return targets.firstIndex { $0.id == identifier }
            }
        }
        self.session = session
        let selectedIndex = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                session.present(over: window) { selectedIndex in
                    continuation.resume(returning: selectedIndex)
                }
            }
        } onCancel: {
            // Gets its turn on the main actor after `present`, which nothing before it waits for.
            Task { @MainActor in
                session.finish(with: nil)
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
