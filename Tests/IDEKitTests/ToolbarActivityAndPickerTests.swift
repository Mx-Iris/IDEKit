import AppKit
import IDEKit
import Testing
@testable import TestingSupport

@Suite("ToolbarActivityView, ActivityProgressRing, and ToolbarPopoverPicker", .serialized)
struct ToolbarActivityAndPickerTests {
    @MainActor
    @Test("ActivityProgressRing clamps determinate values and spins while indeterminate")
    func activityProgressRingStates() {
        let ring = ActivityProgressRing(ringSize: 16)
        ring.setValue(.determinate(50), animated: false)
        #expect(ring.arcLayer.strokeEnd == 0.5)
        #expect(!ring.isRotating)

        ring.setValue(.indeterminate, animated: false)
        #expect(ring.arcLayer.strokeEnd == 0.5)
        #expect(ring.isRotating)

        ring.setValue(.determinate(120), animated: false)
        #expect(ring.arcLayer.strokeEnd == 1)
        #expect(!ring.isRotating)

        ring.setValue(.determinate(.nan), animated: false)
        #expect(ring.arcLayer.strokeEnd == 0)
    }

    @MainActor
    @Test("ToolbarPopoverPicker supports configurable accessibility label, trailing fade, and ToolbarView width")
    func toolbarPopoverPickerAndToolbarView() {
        let toolbarView = ToolbarPopoverPickerToolbarView(pickerAccessibilityLabel: "Target Architecture")
        let picker = toolbarView.picker
        #expect(picker.accessibilityLabel() == "Target Architecture")

        picker.title = "Short"
        #expect(toolbarView.maximumWidth == ToolbarPopoverPickerToolbarView.minimumWidth)

        picker.title = "VeryLongWorkspaceTargetIdentifierForDisassemblySession"
        #expect(toolbarView.maximumWidth > ToolbarPopoverPickerToolbarView.minimumWidth)

        picker.frame = NSRect(x: 0, y: 0, width: 60, height: 28)
        let narrowLayout = picker.titleLayout(forWidth: 60)
        #expect(narrowLayout?.fades == true)

        let wideLayout = picker.titleLayout(forWidth: picker.wantedWidth + 40)
        #expect(wideLayout?.fades == false)
    }

    @MainActor
    @Test("PopoverMenuItemCellView bolds valid match ranges and ignores invalid ranges safely")
    func popoverMenuItemCellViewHighlighting() throws {
        let cellView = PopoverMenuItemCellView()
        cellView.frame = NSRect(x: 0, y: 0, width: 220, height: 24)
        cellView.title = "My Mac (arm64e)"
        cellView.isChecked = true
        cellView.filterMatchRanges = [
            NSRange(location: 3, length: 3),
            NSRange(location: Int.max, length: 2),
        ]

        let displayed = cellView.displayedTitle
        #expect(displayed.string == "My Mac (arm64e)")
        let matchedFont = try #require(displayed.attribute(.font, at: 3, effectiveRange: nil) as? NSFont)
        #expect(NSFontManager.shared.traits(of: matchedFont).contains(.boldFontMask))
    }

    @MainActor
    @Test("ToolbarActivityView drops segments in narrow width, preserves legacy hugging, and handles picker hover")
    func toolbarActivityViewContracts() throws {
        // Legacy design keeps background button horizontal hugging at 1 (< 200).
        let legacyView = ToolbarActivityView(showsLeadingPicker: false, usesGlassDesign: false)
        let legacyButton = try #require(legacyView.legacyBackgroundButton)
        #expect(legacyButton.contentHuggingPriority(for: .horizontal) == ToolbarActivityView.legacyBackgroundHuggingPriority)

        let activityView = ToolbarActivityView(
            showsLeadingPicker: true,
            pickerAccessibilityLabel: "Binary Source",
            usesGlassDesign: true
        )
        let picker = try #require(activityView.leadingPicker)
        picker.title = "MachinaBinaryWorkspaceTarget"

        let longState = ToolbarActivityState(
            reportIdentifier: UUID(),
            isCompleted: false,
            segments: [
                ActivityTextSegment("Analyzing Cross References", priority: 2, separator: .primary),
                ActivityTextSegment("4 of 20 images", priority: 1),
            ],
            progress: .determinate(percent: 20),
            activityCount: 2
        )
        activityView.apply(longState, animated: false)
        #expect(activityView.isShowingIndicator)
        #expect(activityView.shownRingValue == .determinate(20))

        // Lay out at narrow width: drops priority-2 segment and exposes full text via tooltip.
        activityView.frame = NSRect(x: 0, y: 0, width: 190, height: 24)
        activityView.layoutSubtreeIfNeeded()
        #expect(activityView.displayedText == "4 of 20 images")
        #expect(activityView.displayedToolTip == "Analyzing Cross References \u{2502} 4 of 20 images")

        // Hovering a narrowed picker transitions to .hovered(targetWidth: picker.wantedWidth).
        #expect(!picker.showsWholeComponent)
        picker.setHoveredForTesting(true)
        #expect(activityView.leadingPickerHoverState == .hovered(targetWidth: picker.wantedWidth))

        // In Glass design, clamped leadingPicker must preserve the full textInset gap before statusTextFrame.
        #expect(picker.frame.maxX <= activityView.statusTextFrame.minX - ToolbarActivityView.textInset + 0.5)
    }
}
