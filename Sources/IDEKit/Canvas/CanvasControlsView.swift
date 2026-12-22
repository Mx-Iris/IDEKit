import AppKit
import AppKitPlus
import UIFoundation

/// Floating zoom/pan control platter for scrollable graph or image canvases backed by
/// `AppKitPlus.NSEffectView` (`NSGlassEffect` on macOS 26+, `NSVisualEffect(.hudWindow)` earlier).
@MainActor
public final class CanvasControlsView: NSView {
    public let handToolButton = CanvasControlsView.makeIconButton(symbolName: "hand.raised", toolTip: "Hand Tool")
    public let zoomOutButton = CanvasControlsView.makeIconButton(symbolName: "minus.magnifyingglass", toolTip: "Zoom Out (⌘−)")

    /// Fixed-width 40 pt zoom readout button triggering Actual Size (⌘0).
    public let zoomLevelButton: NSButton = {
        let button = NSButton(title: "100%", target: nil, action: nil)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.isBordered = false
        button.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        button.toolTip = "Actual Size (⌘0)"
        button.setAccessibilityLabel("Actual Size")
        return button
    }()

    public let zoomInButton = CanvasControlsView.makeIconButton(symbolName: "plus.magnifyingglass", toolTip: "Zoom In (⌘+)")
    public let zoomToFitButton = CanvasControlsView.makeIconButton(
        symbolName: "arrow.up.left.and.arrow.down.right",
        toolTip: "Zoom to Fit (⌘9)"
    )

    public var magnification: CGFloat = 1 {
        didSet { updateZoomControls() }
    }

    public var magnificationRange: ClosedRange<CGFloat> = 0.1...4 {
        didSet { updateZoomControls() }
    }

    public static func zoomLevelText(for magnification: CGFloat) -> String {
        guard magnification.isFinite else { return "0%" }
        let clampedPercentage = min(max(magnification * 100, 0), 10_000_000).rounded()
        return "\(Int(clampedPercentage))%"
    }

    private static let buttonSide: CGFloat = 26
    private static let magnificationTolerance: CGFloat = 0.001
    private static let platterCornerRadius: CGFloat = 9

    package let platterView: NSEffectView

    public override init(frame frameRect: NSRect) {
        let platterEffect: NSEffect
        if #available(macOS 26.0, *) {
            let glassEffect = NSGlassEffect(style: .regular)
            glassEffect.cornerRadius = Self.platterCornerRadius
            platterEffect = glassEffect
        } else {
            let visualEffect = NSVisualEffect(material: .hudWindow)
            visualEffect.blendingMode = .withinWindow
            visualEffect.state = .active
            platterEffect = visualEffect
        }
        self.platterView = NSEffectView(effect: platterEffect)

        super.init(frame: frameRect)

        handToolButton.setButtonType(.toggle)
        handToolButton.alternateImage = NSImage(systemSymbolName: "hand.raised.fill", accessibilityDescription: "Hand Tool")

        for (button, keyEquivalent) in [
            (zoomInButton, "="),
            (zoomOutButton, "-"),
            (zoomLevelButton, "0"),
            (zoomToFitButton, "9"),
        ] {
            button.keyEquivalent = keyEquivalent
            button.keyEquivalentModifierMask = .command
        }

        let stackView = HStackView(spacing: 2) {
            handToolButton
            Self.makeSeparator()
            zoomOutButton
            zoomLevelButton
            zoomInButton
            Self.makeSeparator()
            zoomToFitButton
        }
        stackView.translatesAutoresizingMaskIntoConstraints = false
        stackView.edgeInsets = NSEdgeInsets(top: 2, left: 4, bottom: 2, right: 4)

        platterView.translatesAutoresizingMaskIntoConstraints = false
        if #unavailable(macOS 26.0) {
            platterView.cornerRadius = Self.platterCornerRadius
            platterView.clipsToBounds = true
        }
        addSubview(platterView)
        platterView.contentView.addSubview(stackView)

        NSLayoutConstraint.activate([
            platterView.leadingAnchor.constraint(equalTo: leadingAnchor),
            platterView.trailingAnchor.constraint(equalTo: trailingAnchor),
            platterView.topAnchor.constraint(equalTo: topAnchor),
            platterView.bottomAnchor.constraint(equalTo: bottomAnchor),

            stackView.leadingAnchor.constraint(equalTo: platterView.contentView.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: platterView.contentView.trailingAnchor),
            stackView.topAnchor.constraint(equalTo: platterView.contentView.topAnchor),
            stackView.bottomAnchor.constraint(equalTo: platterView.contentView.bottomAnchor),

            // Fixed 40 pt width accommodates "400%" so surrounding buttons never shift.
            zoomLevelButton.widthAnchor.constraint(equalToConstant: 40),
        ])

        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Canvas Controls")
        updateZoomControls()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func updateZoomControls() {
        zoomLevelButton.title = Self.zoomLevelText(for: magnification)
        zoomOutButton.isEnabled = magnification > magnificationRange.lowerBound + Self.magnificationTolerance
        zoomInButton.isEnabled = magnification < magnificationRange.upperBound - Self.magnificationTolerance
    }

    private static func makeIconButton(symbolName: String, toolTip: String) -> NSButton {
        let button = NSButton(
            image: NSImage(systemSymbolName: symbolName, accessibilityDescription: toolTip) ?? NSImage(),
            target: nil,
            action: nil
        )
        button.translatesAutoresizingMaskIntoConstraints = false
        button.isBordered = false
        button.imagePosition = .imageOnly
        button.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        button.toolTip = toolTip
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: buttonSide),
            button.heightAnchor.constraint(equalToConstant: buttonSide),
        ])
        return button
    }

    private static func makeSeparator() -> NSView {
        let separator = LayerBackedView()
        separator.translatesAutoresizingMaskIntoConstraints = false
        separator.backgroundColor = .separatorColor
        NSLayoutConstraint.activate([
            separator.widthAnchor.constraint(equalToConstant: 1),
            separator.heightAnchor.constraint(equalToConstant: 16),
        ])
        return separator
    }
}
