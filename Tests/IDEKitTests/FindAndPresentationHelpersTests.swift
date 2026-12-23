import AppKit
import AppKitPlus
import IDEKit
import Testing
@testable import TestingSupport

@Suite("Find Adapters, RowTextStyle, Loading/Skeleton, CanvasControls, and RowLayout", .serialized)
struct FindAndPresentationHelpersTests {
    @MainActor
    @Test("FindModePathControlAdapter disables root, highlights accented choices, and reverts selection on click")
    func findModePathControlAdapterContracts() throws {
        let pathControl = NSPopUpPathControl()
        let rootNode = FindModePathNode<String>(
            title: "Find",
            children: [
                FindModePathNode(
                    title: "Text",
                    choice: "mode.text",
                    isAccented: false,
                    children: [
                        FindModePathNode(title: "Containing", choice: "style.containing", isAccented: false),
                        FindModePathNode(title: "Regular Expression", choice: "style.regex", isAccented: true, isPrecededBySeparator: true),
                    ]
                ),
            ]
        )
        let adapter = FindModePathControlAdapter(pathControl: pathControl, rootNode: rootNode)
        adapter.show(choices: ["mode.text", "style.containing"])

        let delegate = try #require(pathControl.delegate)
        let rootItem = try #require(pathControl.rootItems?.first)
        #expect(delegate.popUpPathControl?(pathControl, shouldEnableSelectionOf: rootItem) == false)

        let regexItem = try #require(adapter.item(for: ["mode.text", "style.regex"]))
        let containingItem = try #require(adapter.item(for: ["mode.text", "style.containing"]))
        let componentCell = NSPopUpPathComponentCell()
        componentCell.representedObject = regexItem
        #expect(delegate.popUpPathControl?(pathControl, titleColorFor: componentCell, at: 2) == .controlAccentColor)

        var chosen: [String] = []
        adapter.onSelectChoice = { chosen.append($0) }
        pathControl.selectedItem = regexItem
        delegate.popUpPathControl?(pathControl, didSelect: regexItem)
        #expect(pathControl.selectedItem === containingItem)
        #expect(chosen == ["style.regex"])
    }

    @MainActor
    @Test("FindQueryFieldMenuAdapter toggles Insert Pattern item and invokes recent/clear callbacks")
    func findQueryFieldMenuAdapterContracts() throws {
        let searchField = NSFindPatternSearchField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        let adapter = FindQueryFieldMenuAdapter<String>(queryField: searchField)
        adapter.recentQueries = [
            FindRecentQueryItem(
                payload: "objc_msgSend",
                title: "objc_msgSend",
                findPatternComponents: NSFindPatternComponents(string: "objc_msgSend")
            ),
        ]

        searchField.allowsPatternInsertion = true
        let menuWithPattern = adapter.makeMenu()
        #expect(menuWithPattern.font.pointSize == FindQueryFieldMenuAdapter<String>.menuFontSize)
        #expect(menuWithPattern.items.count == 6) // Insert Pattern, sep, Recent Queries, 1 item, sep, Clear Recents

        searchField.allowsPatternInsertion = false
        let menuWithoutPattern = adapter.makeMenu()
        #expect(menuWithoutPattern.items.count == 4) // Recent Queries, 1 item, sep, Clear Recents

        var selectedPayloads: [String] = []
        var clearCount = 0
        adapter.onSelectRecentQuery = { selectedPayloads.append($0) }
        adapter.onClearRecentQueries = { clearCount += 1 }

        let recentMenuItem = menuWithoutPattern.items[1]
        if let target = recentMenuItem.target as? NSObject, let action = recentMenuItem.action {
            target.perform(action, with: recentMenuItem)
        }
        let clearMenuItem = try #require(menuWithoutPattern.items.last)
        if let target = clearMenuItem.target as? NSObject, let action = clearMenuItem.action {
            target.perform(action, with: clearMenuItem)
        }

        #expect(selectedPayloads == ["objc_msgSend"])
        #expect(clearCount == 1)
    }

    @MainActor
    @Test("A FindQueryFieldMenuAdapter menu chooses the query it shows, though the recents changed while it was open")
    func findQueryFieldMenuAdapterChoosesTheShownQuery() throws {
        func recentQuery(_ text: String) -> FindRecentQueryItem<String> {
            FindRecentQueryItem(payload: text, title: text, findPatternComponents: NSFindPatternComponents(string: text))
        }
        let searchField = NSFindPatternSearchField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        let adapter = FindQueryFieldMenuAdapter<String>(queryField: searchField)
        adapter.recentQueries = [recentQuery("NSView"), recentQuery("NSWindow")]
        var selectedPayloads: [String] = []
        adapter.onSelectRecentQuery = { selectedPayloads.append($0) }
        let openMenu = adapter.makeMenu()

        adapter.recentQueries = [recentQuery("CALayer")]
        for title in ["NSView", "NSWindow"] {
            let menuItem = try #require(openMenu.items.first { $0.title == title })
            let target = try #require(menuItem.target as? NSObject)
            let action = try #require(menuItem.action)
            target.perform(action, with: menuItem)
        }

        #expect(selectedPayloads == ["NSView", "NSWindow"])
    }

    @MainActor
    @Test("RowTextStyle renders list, openQuicklyResult, and findResult attributed strings accurately")
    func rowTextStyleRendering() throws {
        let rowText = RowText("NSView", role: .secondary, fontSize: 13)
            .marking([NSRange(location: 2, length: 4)], as: .emphasized)

        let listAttributed = rowText.attributedString(in: .list)
        #expect(listAttributed.string == "NSView")
        let matchFont = try #require(listAttributed.attribute(.font, at: 2, effectiveRange: nil) as? NSFont)
        #expect(matchFont.pointSize == 13)

        let quickSelected = rowText.attributedString(in: .openQuicklyResult(isSelected: true))
        let quickFont = try #require(quickSelected.attribute(.font, at: 2, effectiveRange: nil) as? NSFont)
        #expect(quickFont.pointSize == 17)
        #expect(quickSelected.attribute(.tracking, at: 0, effectiveRange: nil) as? CGFloat == -0.2)

        let findAttributed = rowText.attributedString(in: .findResult(.default))
        #expect(findAttributed.string == "NSView")
    }

    @MainActor
    @Test("CommonLoadingView starts hidden and flips spinner appearance based on background luminance")
    func commonLoadingViewAppearanceAndVisibility() {
        let host = TestWindowHost(contentRect: NSRect(x: 0, y: 0, width: 320, height: 240))
        defer { host.tearDown() }

        let loadingView = CommonLoadingView(frame: NSRect(x: 0, y: 0, width: 320, height: 240))
        #expect(loadingView.isHidden)

        host.host(loadingView)
        loadingView.isRunning = true
        #expect(!loadingView.isHidden)

        loadingView.backgroundColor = NSColor(srgbRed: 0.05, green: 0.05, blue: 0.08, alpha: 1)
        loadingView.updateLayer()
        #expect(loadingView.progressIndicator.appearance?.name == .darkAqua)

        loadingView.backgroundColor = NSColor(srgbRed: 0.96, green: 0.96, blue: 0.98, alpha: 1)
        loadingView.updateLayer()
        #expect(loadingView.progressIndicator.appearance?.name == .aqua)

        loadingView.isRunning = false
        #expect(loadingView.isHidden)
    }

    @MainActor
    @Test("NSView+Skeleton suspends and restores NSTextView editing; SkeletonPlaceholderView pulses in window")
    func skeletonOverlayAndPlaceholderContracts() {
        let host = TestWindowHost(contentRect: NSRect(x: 0, y: 0, width: 320, height: 240))
        defer { host.tearDown() }

        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 120))
        textView.isEditable = true
        textView.isSelectable = true
        textView.textColor = .systemBlue
        textView.showSkeleton(using: .codeEditor)
        #expect(textView.isShowingSkeletonOverlay)
        #expect(!textView.isEditable)
        #expect(!textView.isSelectable)

        textView.hideSkeleton(animated: false)
        #expect(!textView.isShowingSkeletonOverlay)
        #expect(textView.isEditable)
        #expect(textView.isSelectable)
        #expect(textView.textColor == .systemBlue)

        let placeholder = SkeletonPlaceholderView.listPlaceholder(rowCount: 4)
        #expect(placeholder.isHidden)
        #expect(placeholder.contentHeight > 0)
        host.host(placeholder)
        placeholder.isPresentingPlaceholder = true
        #expect(!placeholder.isHidden)
        #expect(placeholder.isPulsing)

        // Removing from window stops pulsing; reparenting into another window restarts pulsing.
        placeholder.removeFromSuperview()
        #expect(!placeholder.isPulsing)
        let secondHost = TestWindowHost(contentRect: NSRect(x: 0, y: 0, width: 320, height: 240))
        defer { secondHost.tearDown() }
        secondHost.host(placeholder)
        #expect(placeholder.isPulsing)

        placeholder.isPresentingPlaceholder = false
        #expect(placeholder.isHidden)
        #expect(!placeholder.isPulsing)
    }

    @MainActor
    @Test("NSView+Skeleton preserves original NSTextView state across rapid hide(animated: true) and show")
    func skeletonOverlayPreservesTextViewStateAcrossRapidHideAndShow() {
        let host = TestWindowHost(contentRect: NSRect(x: 0, y: 0, width: 320, height: 240))
        defer { host.tearDown() }

        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 120))
        textView.isEditable = true
        textView.isSelectable = true
        textView.textColor = .systemBlue
        host.host(textView)

        textView.showSkeleton(using: .codeEditor)
        textView.hideSkeleton(animated: true)
        // Re-showing before the 0.25s fade completes must not snapshot the temporary hidden state.
        textView.showSkeleton(using: .codeEditor)
        textView.hideSkeleton(animated: false)

        #expect(!textView.isShowingSkeletonOverlay)
        #expect(textView.isEditable)
        #expect(textView.isSelectable)
        #expect(textView.textColor == .systemBlue)

        // Narrow bounds and non-positive lineHeight must clamp cornerRadius safely and never emit
        // inverted/empty bars.
        let narrowView = NSView(frame: NSRect(x: 0, y: 0, width: 14, height: 40))
        host.host(narrowView)
        narrowView.frame = NSRect(x: 0, y: 0, width: 14, height: 40)
        narrowView.showSkeleton(using: .default)
        narrowView.layoutSubtreeIfNeeded()
        #expect(narrowView.skeletonMaskPathBoundingBox?.width == 4)
        narrowView.hideSkeleton(animated: false)

        let zeroHeightConfig = NSView.SkeletonConfiguration(lineHeight: 0, lineSpacing: 8, cornerRadius: 12)
        narrowView.showSkeleton(using: zeroHeightConfig)
        narrowView.layoutSubtreeIfNeeded()
        #expect(narrowView.skeletonMaskPathBoundingBox == nil)
        narrowView.hideSkeleton(animated: false)
    }

    @MainActor
    @Test("SkeletonPlaceholderView lays out a tall icon with a shorter single bar without constraint conflicts")
    func skeletonPlaceholderTallIconWithShortBarLayout() throws {
        let host = TestWindowHost(contentRect: NSRect(x: 0, y: 0, width: 280, height: 120))
        defer { host.tearDown() }

        let placeholder = SkeletonPlaceholderView(rows: [
            SkeletonPlaceholderView.Row(
                iconLength: 20,
                bars: [SkeletonPlaceholderView.Bar(width: .fraction(0.6), height: 12)]
            ),
        ])
        placeholder.isPresentingPlaceholder = true
        host.host(placeholder)
        host.layout()

        #expect(placeholder.contentHeight == 20)
        let rowView = try #require(placeholder.subviews.first)
        #expect(!rowView.hasAmbiguousLayout)
        #expect(rowView.frame.height == 20)
        let iconView = try #require(rowView.subviews.first)
        #expect(iconView.frame.height == 20)
        #expect(rowView.bounds.contains(iconView.frame))
        // The bar (or bar container) must stay 12pt tall and centered inside the 20pt row.
        let barsView = try #require(rowView.subviews.dropFirst().first)
        #expect(barsView.frame.height == 12)
        #expect(abs(barsView.frame.midY - rowView.bounds.midY) <= 0.5)

        // Fixed-point width bars wider than a narrow container must compress cleanly without violating trailing <= bounds.
        let narrowHost = TestWindowHost(contentRect: NSRect(x: 0, y: 0, width: 80, height: 60))
        defer { narrowHost.tearDown() }
        let fixedBarPlaceholder = SkeletonPlaceholderView(rows: [
            SkeletonPlaceholderView.Row(
                leadingInset: 8,
                iconLength: 20,
                bars: [SkeletonPlaceholderView.Bar(width: .points(160), height: 12)]
            ),
        ])
        fixedBarPlaceholder.isPresentingPlaceholder = true
        narrowHost.host(fixedBarPlaceholder)
        narrowHost.layout()
        let narrowRowView = try #require(fixedBarPlaceholder.subviews.first)
        let narrowBarsContainer = try #require(narrowRowView.subviews.dropFirst().first)
        let fixedBarView = try #require(narrowBarsContainer.subviews.first)
        let widthConstraint = try #require(
            fixedBarView.constraints.first { $0.firstAttribute == .width && $0.secondItem == nil }
        )
        #expect(widthConstraint.priority < .required)
        #expect(fixedBarView.frame.maxX <= narrowBarsContainer.bounds.maxX + 0.5)
    }

    @MainActor
    @Test("CanvasControlsView uses AppKitPlus.NSEffectView and updates zoom button states")
    func canvasControlsViewContracts() {
        let controlsView = CanvasControlsView(frame: .zero)
        #expect(controlsView.platterView.effect != nil)
        #expect(controlsView.zoomLevelButton.title == "100%")

        controlsView.magnificationRange = 0.25...4.0
        controlsView.magnification = 0.25
        #expect(controlsView.zoomLevelButton.title == "25%")
        #expect(!controlsView.zoomOutButton.isEnabled)
        #expect(controlsView.zoomInButton.isEnabled)

        controlsView.magnification = 4.0
        #expect(controlsView.zoomLevelButton.title == "400%")
        #expect(controlsView.zoomOutButton.isEnabled)
        #expect(!controlsView.zoomInButton.isEnabled)

        // Non-finite magnifications must never trap when formatting zoom readout.
        #expect(CanvasControlsView.zoomLevelText(for: .nan) == "0%")
        #expect(CanvasControlsView.zoomLevelText(for: .infinity) == "0%")
        #expect(CanvasControlsView.zoomLevelText(for: -.infinity) == "0%")
        #expect(CanvasControlsView.zoomLevelText(for: -0.5) == "0%")
    }

    @MainActor
    @Test("IconTitleTagRowLayout rounds frames cleanly and caches real Label line heights")
    func iconTitleTagRowLayoutGeometry() {
        let titleHeight = IconTitleTagRowLayout.lineHeight(of: .systemFont(ofSize: 13))
        let subtitleHeight = IconTitleTagRowLayout.lineHeight(of: .systemFont(ofSize: 10))
        #expect(titleHeight > 0)
        #expect(subtitleHeight >= 12)
        // Cached second lookup returns identical value.
        #expect(IconTitleTagRowLayout.lineHeight(of: .systemFont(ofSize: 10)) == subtitleHeight)

        let input = IconTitleTagRowLayout.Input(
            contentInsets: NSEdgeInsets(top: 4, left: 8, bottom: 4, right: 8),
            minimumHeight: 24,
            iconSizes: [NSSize(width: 16, height: 16)],
            tagSizes: [NSSize(width: 40, height: 16)],
            titleLineHeight: titleHeight,
            subtitleLineHeight: subtitleHeight
        )
        let rowHeight = IconTitleTagRowLayout.height(for: input)
        let frames = IconTitleTagRowLayout.frames(in: NSRect(x: 0, y: 0, width: 280, height: rowHeight), for: input)

        #expect(frames.iconFrames.count == 1)
        #expect(frames.tagFrames.count == 1)
        #expect(frames.subtitleFrame != nil)
        #expect(frames.iconFrames[0].maxX < frames.titleFrame.minX)
        #expect(frames.titleFrame.maxX < frames.tagFrames[0].minX)
        #expect(frames.titleFrame.origin.x == frames.titleFrame.origin.x.rounded())
    }
}
