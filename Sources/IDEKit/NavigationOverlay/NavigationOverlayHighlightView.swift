import AppKit
import AppKitPlus
import UIFoundation

/// Draws a navigation overlay's highlight: a tinted region or an insertion bar, with a label on it.
///
/// Everything is a plain layer, so that the pieces glide together when the highlight changes. Their
/// colors depend on the appearance and the accent color, and are resolved again in `updateLayer()`.
final class NavigationOverlayHighlightView: LayerBackedView {
    /// What to draw, in the view's coordinates.
    struct Highlight: Equatable {
        var frame: NSRect
        var shape: NavigationOverlayTargetShape
        /// Empty shows no label.
        var label: String
        /// The part of the overlay that lies over its window, which the label stays inside.
        var visibleBounds: NSRect
    }

    private static let movementDuration: TimeInterval = 0.15
    private static let pressDuration: TimeInterval = 0.025

    private static let fillOpacity: CGFloat = 0.25
    private static let pressedFillOpacity: CGFloat = 0.35
    private static let borderWidth: CGFloat = 2
    private static let regionCornerRadius: CGFloat = 5
    private static let barCornerRadius: CGFloat = 2
    private static let endDotDiameter: CGFloat = 8
    private static let contrastWidth: CGFloat = 1
    private static let labelCornerRadius: CGFloat = 5
    private static let labelFont = NSFont.systemFont(ofSize: 13, weight: .medium)

    // MARK: - Layers, back to front

    /// Outlines the bar and its dots together: the same shapes one point larger, behind all of them, so
    /// that no line crosses the bar where a dot sits on it. The bar's comes first, then the dots'.
    let contrastLayers = [CALayer(), CALayer(), CALayer()]
    let highlightLayer = CALayer()
    let endDotLayers = [CALayer(), CALayer()]
    let labelLayer = CALayer()
    let textLayer = CATextLayer()

    // MARK: - State

    /// `nil` draws nothing.
    private(set) var highlight: Highlight?

    /// Whether the mouse button is down on the highlighted target, which fills a region a little more.
    var isPressed = false {
        didSet {
            guard isPressed != oldValue else { return }
            updateLayers(animationDuration: Self.pressDuration, timingFunctionName: .easeOut)
        }
    }

    /// Changes what is drawn, if it is anything new. With `animated` the highlight glides over from
    /// where it is, unless motion is reduced; one that was not there before never does.
    func show(_ highlight: Highlight?, animated: Bool) {
        guard highlight != self.highlight else { return }
        let glides = animated && self.highlight != nil && highlight != nil && traitCollection.reduceMotion != .on
        self.highlight = highlight
        updateLayers(animationDuration: glides ? Self.movementDuration : 0)
    }

    // MARK: - View

    override func setup() {
        super.setup()

        highlightLayer.borderWidth = Self.borderWidth
        for endDotLayer in endDotLayers {
            endDotLayer.cornerRadius = Self.endDotDiameter / 2
        }

        labelLayer.cornerRadius = Self.labelCornerRadius
        textLayer.font = Self.labelFont
        textLayer.fontSize = Self.labelFont.pointSize
        textLayer.foregroundColor = NSColor.white.cgColor
        textLayer.alignmentMode = .center
        textLayer.truncationMode = .end
        // The text is drawn at its new size at once; only its place moves.
        textLayer.actions = ["contents": NSNull(), "bounds": NSNull()]
        labelLayer.addSublayer(textLayer)

        for sublayer in contrastLayers + [highlightLayer] + endDotLayers + [labelLayer] {
            sublayer.opacity = 0
            layer?.addSublayer(sublayer)
        }

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(systemColorsDidChange(_:)),
            name: NSColor.systemColorsDidChangeNotification,
            object: nil
        )
    }

    /// Runs when the appearance changes, too.
    override func updateLayer() {
        super.updateLayer()
        updateLayers()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsDisplay = true
    }

    /// The accent color is one of the system colors.
    @objc private func systemColorsDidChange(_ notification: Notification) {
        needsDisplay = true
    }

    // MARK: - Pointer

    // The window handles these. The view overrides them all the same because the system turns a finger
    // on a touch display into a mouse only over a view that does.

    override func mouseDown(with event: NSEvent) {
        window?.mouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        window?.mouseDragged(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        window?.mouseUp(with: event)
    }

    @available(macOS 26.0, *)
    override func mouseCancelled(with event: NSEvent) {
        window?.mouseCancelled(with: event)
    }

    /// A click counts even when it is also what activates the app.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    // MARK: - Updating the layers

    /// Brings every layer in line with `highlight`. A duration of zero changes them at once, without
    /// cutting short a movement that is under way.
    private func updateLayers(
        animationDuration: TimeInterval = 0,
        timingFunctionName: CAMediaTimingFunctionName = .default
    ) {
        CATransaction.begin()
        defer { CATransaction.commit() }
        CATransaction.setDisableActions(animationDuration == 0)
        CATransaction.setAnimationDuration(animationDuration)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: timingFunctionName))

        updateColors()
        updateHighlight()
        updateContrastAndEndDots()
        updateLabel()
    }

    private func updateColors() {
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let accentColor = NSColor.controlAccentColor
            let fillOpacity = switch highlight?.shape {
            case .edge: 1.0
            case .region, nil: isPressed ? Self.pressedFillOpacity : Self.fillOpacity
            }
            highlightLayer.backgroundColor = accentColor.withAlphaComponent(fillOpacity).cgColor
            highlightLayer.borderColor = accentColor.cgColor
            for endDotLayer in endDotLayers {
                endDotLayer.backgroundColor = accentColor.cgColor
            }
            labelLayer.backgroundColor = accentColor.cgColor
            for contrastLayer in contrastLayers {
                contrastLayer.backgroundColor = (isDark ? NSColor.black : .white).cgColor
            }
        }
    }

    private func updateHighlight() {
        place(highlightLayer, at: highlight?.frame)
        highlightLayer.cornerRadius = highlight?.shape == .region ? Self.regionCornerRadius : Self.barCornerRadius
    }

    private func updateContrastAndEndDots() {
        guard let highlight, highlight.shape != .region else {
            for hiddenLayer in contrastLayers + endDotLayers {
                place(hiddenLayer, at: nil)
            }
            return
        }

        let endDotFrames = NavigationOverlayGeometry
            .endDotCenters(highlightFrame: highlight.frame, shape: highlight.shape)
            .map { NSRect(origin: $0, size: .zero).insetBy(dx: -Self.endDotDiameter / 2, dy: -Self.endDotDiameter / 2) }
        for (endDotLayer, endDotFrame) in zip(endDotLayers, endDotFrames) {
            place(endDotLayer, at: endDotFrame)
        }

        let outlinedShapes = [(highlight.frame, Self.barCornerRadius)]
            + endDotFrames.map { ($0, Self.endDotDiameter / 2) }
        for (contrastLayer, (frame, cornerRadius)) in zip(contrastLayers, outlinedShapes) {
            place(contrastLayer, at: frame.insetBy(dx: -Self.contrastWidth, dy: -Self.contrastWidth))
            contrastLayer.cornerRadius = cornerRadius + Self.contrastWidth
        }
    }

    private func updateLabel() {
        guard let highlight, !highlight.label.isEmpty else {
            place(labelLayer, at: nil)
            return
        }

        let textSize = (highlight.label as NSString).size(withAttributes: [.font: Self.labelFont])
        place(
            labelLayer,
            at: NavigationOverlayGeometry.labelFrame(
                textSize: textSize,
                highlightFrame: highlight.frame,
                visibleBounds: highlight.visibleBounds
            )
        )
        textLayer.contentsScale = window?.backingScaleFactor ?? 2
        textLayer.string = highlight.label
        textLayer.frame = labelLayer.bounds.insetBy(
            dx: NavigationOverlayGeometry.labelPadding.width,
            dy: NavigationOverlayGeometry.labelPadding.height
        )
    }

    /// Shows `layer` at `frame`, or hides it where it is. One that was hidden appears in its new place
    /// instead of flying in from its last one.
    private func place(_ layer: CALayer, at frame: NSRect?) {
        guard let frame else {
            layer.opacity = 0
            return
        }
        if layer.opacity == 0 {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.frame = frame
            CATransaction.commit()
        } else {
            layer.frame = frame
        }
        layer.opacity = 1
    }
}
