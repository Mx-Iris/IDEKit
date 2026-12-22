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
    func toolbarPopoverPickerAndToolbarView() throws {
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

        // Clicking inside ToolbarPopoverPicker fires its action immediately on mouseDown.
        final class ActionReceiver: NSObject {
            var invocationCount = 0
            @objc func handleClick(_ sender: Any?) {
                invocationCount += 1
            }
        }
        let host = TestWindowHost(contentRect: NSRect(x: 0, y: 0, width: 260, height: 80))
        defer { host.tearDown() }
        let receiver = ActionReceiver()
        picker.target = receiver
        picker.action = #selector(ActionReceiver.handleClick(_:))
        host.host(picker)
        let clickPoint = picker.convert(NSPoint(x: 10, y: 10), to: nil)
        let mouseDownEvent = try #require(
            NSEvent.mouseEvent(
                with: .leftMouseDown,
                location: clickPoint,
                modifierFlags: [],
                timestamp: 1,
                windowNumber: host.window.windowNumber,
                context: nil,
                eventNumber: 1,
                clickCount: 1,
                pressure: 1
            )
        )
        picker.mouseDown(with: mouseDownEvent)
        #expect(receiver.invocationCount == 1)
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
    @Test("ToolbarActivityView drops segments in narrow width, preserves legacy hugging, handles picker hover, and refreshes ring on contrast change")
    func toolbarActivityViewContracts() async throws {
        // Legacy design keeps background button horizontal hugging at 1 (< 200).
        let legacyView = ToolbarActivityView(showsLeadingPicker: false, usesGlassDesign: false)
        let legacyButton = try #require(legacyView.legacyBackgroundButton)
        #expect(legacyButton.contentHuggingPriority(for: .horizontal) == ToolbarActivityView.legacyBackgroundHuggingPriority)

        let activityView = ToolbarActivityView(
            showsLeadingPicker: true,
            pickerAccessibilityLabel: "Binary Source",
            usesGlassDesign: true
        )
        activityView.hoverEndDelay = 0.03
        let picker = try #require(activityView.leadingPicker)
        picker.title = "MachinaBinaryWorkspaceTarget"

        let reportIdentifier = UUID()
        let longState = ToolbarActivityState(
            reportIdentifier: reportIdentifier,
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

        // Same reportIdentifier with shorter text must NOT rebound clampedLeadingPickerWidth.
        let clampedDuringRun = try #require(activityView.clampedLeadingPickerWidth)
        let shorterSameRun = ToolbarActivityState(
            reportIdentifier: reportIdentifier,
            isCompleted: false,
            segments: [ActivityTextSegment("OK", priority: 1)],
            progress: .determinate(percent: 80),
            activityCount: 1
        )
        activityView.apply(shorterSameRun, animated: false)
        activityView.layoutSubtreeIfNeeded()
        #expect(activityView.clampedLeadingPickerWidth == clampedDuringRun)

        // Hovering a narrowed picker transitions to .hovered(targetWidth: picker.wantedWidth),
        // and leaving hover returns to .notHovered after hoverEndDelay.
        #expect(!picker.showsWholeComponent)
        picker.setHoveredForTesting(true)
        #expect(activityView.leadingPickerHoverState == .hovered(targetWidth: picker.wantedWidth))
        picker.setHoveredForTesting(false)
        try await Task.sleep(for: .milliseconds(80))
        #expect(activityView.leadingPickerHoverState == .notHovered)

        // In Glass design, clamped leadingPicker must preserve the full textInset gap before statusTextFrame.
        #expect(picker.frame.maxX <= activityView.statusTextFrame.minX - ToolbarActivityView.textInset + 0.5)

        // Switching accessibility contrast options must dirty the child ActivityProgressRing so its
        // next display pass invokes updateLayer() with the updated track contrast color.
        let host = TestWindowHost(contentRect: NSRect(x: 0, y: 0, width: 240, height: 60))
        defer { host.tearDown() }
        host.host(activityView)
        activityView.progressRingForTesting.layer?.display()
        let updateCountBeforeContrastChange = activityView.progressRingForTesting.updateLayerCallCount
        NSWorkspace.shared.notificationCenter.post(
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil
        )
        activityView.progressRingForTesting.layer?.displayIfNeeded()
        #expect(activityView.progressRingForTesting.updateLayerCallCount == updateCountBeforeContrastChange + 1)
    }
}
