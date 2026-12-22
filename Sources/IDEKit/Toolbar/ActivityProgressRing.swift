import AppKit
import UIFoundation
import UIFoundationToolbox

/// Circular progress ring for the toolbar activity capsule: track circle plus clockwise arc from
/// twelve o'clock, spinning once per second while indeterminate.
@MainActor
public final class ActivityProgressRing: LayerBackedView {
    public enum Value: Hashable, Sendable {
        /// Percent done from 0 to 100.
        case determinate(Double)
        case indeterminate
    }

    public let ringSize: CGFloat

    /// Arc stroke color; uses `.controlAccentColor` when `nil`.
    public var strokeColor: NSColor? {
        didSet { needsDisplay = true }
    }

    public private(set) var value: Value = .determinate(0)

    package static let determinateAnimationDuration: CFTimeInterval = 0.6
    package static let rotationDuration: CFTimeInterval = 1
    package static let rotationAnimationKey = "rotation-animation-key"
    package static let increasedContrastTrackWhite: CGFloat = 0.869

    private let ringLayer = CALayer()
    private let trackLayer = CAShapeLayer()
    package let arcLayer = CAShapeLayer()
    package private(set) var updateLayerCallCount = 0

    public init(ringSize: CGFloat = 16) {
        self.ringSize = ringSize
        super.init(frame: NSRect(x: 0, y: 0, width: ringSize, height: ringSize))
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override var intrinsicContentSize: NSSize {
        NSSize(width: ringSize, height: ringSize)
    }

    public override func setup() {
        super.setup()
        let lineWidth = ringSize * 0.125
        let ringBounds = CGRect(x: 0, y: 0, width: ringSize, height: ringSize)
        ringLayer.frame = ringBounds

        trackLayer.frame = ringBounds
        trackLayer.path = CGPath(ellipseIn: ringBounds.insetBy(dx: 1, dy: 1), transform: nil)
        trackLayer.fillColor = nil
        trackLayer.lineWidth = lineWidth
        trackLayer.lineCap = .round

        let arcPath = CGMutablePath()
        arcPath.addArc(
            center: CGPoint(x: ringBounds.midX, y: ringBounds.midY),
            radius: (ringSize - 2) / 2,
            startAngle: .pi / 2,
            endAngle: .pi / 2 - 2 * .pi,
            clockwise: true
        )
        arcLayer.frame = ringBounds
        arcLayer.path = arcPath
        arcLayer.fillColor = nil
        arcLayer.lineWidth = lineWidth
        arcLayer.lineCap = .round
        arcLayer.strokeEnd = 0

        ringLayer.addSublayer(trackLayer)
        ringLayer.addSublayer(arcLayer)
        layer?.addSublayer(ringLayer)
    }

    public override func layout() {
        super.layout()
        let origin = CGPoint(x: (bounds.width - ringSize) / 2, y: (bounds.height - ringSize) / 2)
        withoutImplicitAnimations {
            ringLayer.frame = CGRect(origin: origin, size: CGSize(width: ringSize, height: ringSize))
        }
    }

    public override func updateLayer() {
        super.updateLayer()
        updateLayerCallCount += 1
        trackLayer.strokeColor = Self.trackColor(
            in: effectiveAppearance,
            increasesContrast: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        )
        effectiveAppearance.performAsCurrentDrawingAppearance {
            arcLayer.strokeColor = (strokeColor ?? .controlAccentColor).cgColor
        }
    }

    package static func trackColor(in appearance: NSAppearance, increasesContrast: Bool) -> CGColor {
        if increasesContrast {
            return NSColor(white: increasedContrastTrackWhite, alpha: 1).cgColor
        }
        var color = NSColor.tertiaryLabelColor.cgColor
        appearance.box.nonVibrantVariant.performAsCurrentDrawingAppearance {
            color = NSColor.tertiaryLabelColor.cgColor
        }
        return color
    }

    public func setValue(_ newValue: Value, animated: Bool) {
        let oldValue = value
        value = newValue
        switch newValue {
        case .indeterminate:
            arcLayer.removeAllAnimations()
            withoutImplicitAnimations {
                arcLayer.strokeEnd = 0.5
            }
            startRotating()
        case .determinate(let percent):
            let clampedPercent = percent.isNaN ? 0 : min(max(percent, 0), 100)
            let strokeEnd = clampedPercent / 100
            if case .indeterminate = oldValue {
                stopRotating()
                arcLayer.removeAllAnimations()
                withoutImplicitAnimations {
                    arcLayer.strokeEnd = strokeEnd
                }
                return
            }
            guard arcLayer.strokeEnd != strokeEnd else { return }
            let previousStrokeEnd = arcLayer.presentation()?.strokeEnd ?? arcLayer.strokeEnd
            withoutImplicitAnimations {
                arcLayer.strokeEnd = strokeEnd
            }
            guard animated else { return }
            let animation = CABasicAnimation(keyPath: "strokeEnd")
            animation.fromValue = previousStrokeEnd
            animation.toValue = strokeEnd
            animation.duration = Self.determinateAnimationDuration
            animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
            arcLayer.add(animation, forKey: "strokeEnd")
        }
    }

    package var isRotating: Bool {
        ringLayer.animation(forKey: Self.rotationAnimationKey) != nil
    }

    private func startRotating() {
        guard ringLayer.animation(forKey: Self.rotationAnimationKey) == nil else { return }
        ringLayer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        let rotation = CABasicAnimation(keyPath: "transform.rotation")
        rotation.fromValue = 0
        rotation.toValue = -2 * CGFloat.pi
        rotation.duration = Self.rotationDuration
        rotation.repeatCount = .infinity
        rotation.timingFunction = CAMediaTimingFunction(name: .linear)
        ringLayer.add(rotation, forKey: Self.rotationAnimationKey)
    }

    private func stopRotating() {
        ringLayer.removeAnimation(forKey: Self.rotationAnimationKey)
    }
}
