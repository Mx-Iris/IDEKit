import AppKit
@preconcurrency import AppKitPlus

/// `NSPopUpPathControl` subclass adding per-component context menu support for secondary clicks and
/// Control-clicks while preserving default Command-click folder disclosure and standard pop-up menus.
@MainActor
public final class EditorJumpBarPathControl: NSPopUpPathControl {
    /// Context menu for the clicked path component's item, or `nil` to fall back to default handling.
    public var contextMenuProvider: ((any NSPopUpPathItem) -> NSMenu?)?

    public override func rightMouseDown(with event: NSEvent) {
        if !popUpContextMenu(for: event) {
            super.rightMouseDown(with: event)
        }
    }

    public override func mouseDown(with event: NSEvent) {
        if !(event.modifierFlags.contains(.control) && popUpContextMenu(for: event)) {
            super.mouseDown(with: event)
        }
    }

    private func popUpContextMenu(for event: NSEvent) -> Bool {
        let point = convert(event.locationInWindow, from: nil)
        guard let menu = resolvedContextMenu(at: point) else { return false }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
        return true
    }

    package func resolvedContextMenu(at point: NSPoint) -> NSMenu? {
        guard isEnabled,
              let pathCell = cell as? NSPopUpPathCell,
              let componentCell = pathCell.pathComponentCell(at: point, withFrame: bounds, in: self),
              let item = componentCell.representedObject as? any NSPopUpPathItem
        else { return nil }
        return contextMenuProvider?(item)
    }
}
