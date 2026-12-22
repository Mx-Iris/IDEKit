import AppKit

extension NavigationOverlay where TargetIdentifier == EditorPaneTarget {
    /// Lets the user pick a pane of `layout`, or a place for a new one.
    ///
    /// The arrow keys follow the structure of `layout`. Without places for new panes they go to the
    /// nearest pane instead. A pane that is closed meanwhile can no longer be picked, nor can the places
    /// beside it; one that is opened meanwhile is not offered.
    ///
    /// - Parameters:
    ///   - initialPaneIdentifier: The pane that is highlighted first, usually the focused one.
    ///   - paneLabel: Shown on a highlighted pane; empty shows nothing.
    ///   - newPaneLabel: Shown on a highlighted place for a new pane; empty shows nothing.
    ///   - accessibilityTitle: Tells VoiceOver what the choice is for.
    ///   - paneTitle: What VoiceOver calls a pane.
    ///   - paneView: The view that takes up a pane, or `nil` for a pane that is not on screen, which is
    ///     then not offered.
    /// - Returns: The pick, or `nil` if the user gave up, as `selectTarget(in:)` describes, or no pane
    ///   is on screen.
    public static func selectEditorPaneTarget(
        in window: NSWindow,
        layout: EditorLayout,
        initialPaneIdentifier: EditorPaneIdentifier,
        includesNewPanes: Bool = true,
        paneLabel: String = "Open in Editor",
        newPaneLabel: String = "Open in New Editor",
        accessibilityTitle: String = "Choose where to open",
        paneTitle: (EditorPaneIdentifier) -> String,
        paneView: (EditorPaneIdentifier) -> NSView?
    ) async -> EditorPaneTarget? {
        let paneViews = Dictionary(uniqueKeysWithValues: layout.paneIdentifiers.compactMap { paneIdentifier in
            paneView(paneIdentifier).map { (paneIdentifier, $0) }
        })
        let targets = editorPaneTargets(
            of: layout,
            includingNewPanes: includesNewPanes,
            paneLabel: paneLabel,
            newPaneLabel: newPaneLabel,
            paneTitle: paneTitle,
            paneView: { paneViews[$0] }
        )
        let overlay = NavigationOverlay(
            targets: targets,
            initialTargetIdentifier: .pane(initialPaneIdentifier),
            accessibilityTitle: accessibilityTitle
        )
        if includesNewPanes {
            // By distance alone, a neighboring pane is closer than the edge between, and the arrow keys
            // would pass over every place for a new pane.
            overlay.targetIdentifierForMove = { direction, currentTarget in
                target(direction, from: currentTarget, in: layout) { candidate in
                    targets.contains { $0.id == candidate && isAvailable($0, in: window) }
                }
            }
        }
        guard let selectedTarget = await overlay.selectTarget(in: window) else { return nil }

        // The edge of a child split goes by the split's last pane. If that one was closed meanwhile, any
        // pane that is left names the same place. A host may also close a pane by hiding its view.
        guard case .newPane(let placement, _) = selectedTarget,
              let remainingPaneIdentifier = layout.paneIdentifiers(spannedBy: selectedTarget).last(where: {
                  paneViews[$0].map { !NavigationOverlayGeometry.area(of: [$0], in: window).isEmpty } ?? false
              })
        else { return selectedTarget }
        return .newPane(placement, relativeTo: remainingPaneIdentifier)
    }

    /// The targets of `layout` that have a view, in its order. The edge of a child split has one as long
    /// as any of the split's panes does.
    static func editorPaneTargets(
        of layout: EditorLayout,
        includingNewPanes includesNewPanes: Bool,
        paneLabel: String,
        newPaneLabel: String,
        paneTitle: (EditorPaneIdentifier) -> String,
        paneView: (EditorPaneIdentifier) -> NSView?
    ) -> [NavigationOverlayTarget<EditorPaneTarget>] {
        layout.paneTargets(includingNewPanes: includesNewPanes).compactMap { target in
            let panes = layout.paneIdentifiers(spannedBy: target).compactMap { paneIdentifier in
                paneView(paneIdentifier).map { (title: paneTitle(paneIdentifier), view: $0) }
            }
            guard !panes.isEmpty else { return nil }

            // In English wherever the app runs, as the words around it are.
            let title = panes.map(\.title).formatted(.list(type: .and).locale(Locale(identifier: "en_US")))
            let (shape, label, accessibilityLabel): (NavigationOverlayTargetShape, String, String) = switch target {
            case .pane: (.region, paneLabel, title)
            case .newPane(.onRight, _): (.edge(.maxX), newPaneLabel, "New editor to the right of \(title)")
            case .newPane(.below, _): (.edge(.minY), newPaneLabel, "New editor below \(title)")
            }
            return NavigationOverlayTarget(
                id: target,
                views: panes.map(\.view),
                shape: shape,
                label: label,
                accessibilityLabel: accessibilityLabel
            )
        }
    }

    /// Where `direction` leads from `currentTarget` in `layout`, going on the same way past targets that
    /// are not available, so that a pane closed meanwhile does not block the way to those behind it.
    private static func target(
        _ direction: MoveDirection,
        from currentTarget: EditorPaneTarget,
        in layout: EditorLayout,
        where isAvailable: (EditorPaneTarget) -> Bool
    ) -> EditorPaneTarget? {
        var visitedTargets: Set = [currentTarget]
        var candidate = layout.paneTarget(direction, from: currentTarget)
        while let target = candidate, visitedTargets.insert(target).inserted {
            if isAvailable(target) {
                return target
            }
            candidate = layout.paneTarget(direction, from: target)
        }
        return nil
    }

    /// Whether the overlay would move to `target`, by the measure its session uses.
    private static func isAvailable(_ target: NavigationOverlayTarget<EditorPaneTarget>, in window: NSWindow) -> Bool {
        let area = NavigationOverlayGeometry.area(of: target.views, in: window)
        return !NavigationOverlayGeometry.hitFrame(area: area, shape: target.shape).isEmpty
    }
}
