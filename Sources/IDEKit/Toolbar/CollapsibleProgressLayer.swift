import AppKit
import QuartzCore

/// Core Animation layer drawing Xcode 27's window-title progress shape: an arc band with round
/// caps, a collapsing center hole, and continuous rounded-square corners that reveal on completion.
final class CollapsibleProgressLayer: CALayer {
    static let animatableKeys: Set<String> = [
        "progress",
        "thickness",
        "centerCollapseProgress",
        "squareRevealProgress",
        "squareCornerRadiusPercent",
    ]

    /// Arc length from 0 to 1 clockwise starting at twelve o'clock.
    @NSManaged var progress: CGFloat

    @NSManaged var thickness: CGFloat

    /// Center hole collapse progress from 0 (open) to 1 (closed).
    @NSManaged var centerCollapseProgress: CGFloat

    /// Continuous rounded-square corner reveal progress from 0 (circle) to 1 (rounded square).
    @NSManaged var squareRevealProgress: CGFloat

    /// Final rounded-square corner radius as a fraction of the square's side.
    @NSManaged var squareCornerRadiusPercent: CGFloat

    /// Fill color used when drawing the shape.
    var shapeFillColor: CGColor? {
        didSet { setNeedsDisplay() }
    }

    override init() {
        super.init()
        needsDisplayOnBoundsChange = true
    }

    override init(layer: Any) {
        super.init(layer: layer)
        if let sourceLayer = layer as? CollapsibleProgressLayer {
            shapeFillColor = sourceLayer.shapeFillColor
        }
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    override class func needsDisplay(forKey key: String) -> Bool {
        animatableKeys.contains(key) || super.needsDisplay(forKey: key)
    }

    override class func defaultValue(forKey key: String) -> Any? {
        switch key {
        case "progress", "thickness", "centerCollapseProgress", "squareRevealProgress":
            return 0 as CGFloat
        case "squareCornerRadiusPercent":
            return 0.2 as CGFloat
        default:
            return super.defaultValue(forKey: key)
        }
    }

    override func draw(in context: CGContext) {
        guard let shapeFillColor else { return }
        let path = Self.path(
            in: bounds,
            progress: progress,
            thickness: thickness,
            centerCollapseProgress: centerCollapseProgress,
            squareRevealProgress: squareRevealProgress,
            squareCornerRadiusPercent: squareCornerRadiusPercent
        )
        context.saveGState()
        context.translateBy(x: 0, y: bounds.height)
        context.scaleBy(x: 1, y: -1)
        context.addPath(path)
        context.setFillColor(shapeFillColor)
        context.fillPath()
        context.restoreGState()
    }

    /// Computes the union of the arc band, collapsing center disc, rounded-square corners, and both
    /// round caps in top-down coordinates.
    static func path(
        in rect: CGRect,
        progress: CGFloat,
        thickness: CGFloat,
        centerCollapseProgress: CGFloat,
        squareRevealProgress: CGFloat,
        squareCornerRadiusPercent: CGFloat
    ) -> CGPath {
        let side = min(rect.width, rect.height)
        let square = CGRect(x: rect.midX - side / 2, y: rect.midY - side / 2, width: side, height: side)
        let center = CGPoint(x: square.midX, y: square.midY)
        let endAngle = (progress * 360 - 90) * .pi / 180
        let innerSquare = square.insetBy(dx: thickness, dy: thickness)
        let innerEllipse = CGPath(ellipseIn: innerSquare, transform: nil)

        // 1. Arc band clockwise from twelve o'clock to endAngle.
        let wedge = CGMutablePath()
        wedge.move(to: center)
        wedge.addLine(to: CGPoint(x: square.midX, y: square.minY))
        wedge.addArc(
            center: center,
            radius: square.height + 1,
            startAngle: -.pi / 2,
            endAngle: endAngle,
            clockwise: false
        )
        wedge.closeSubpath()
        var shape = CGPath(ellipseIn: square, transform: nil)
            .intersection(wedge)
            .subtracting(innerEllipse)

        // 2. Center disc closing as centerCollapseProgress approaches 1.
        let holeDiameter = max((side - 2 * thickness) * (1 - centerCollapseProgress), 0)
        let holeRect = CGRect(
            x: center.x - holeDiameter / 2,
            y: center.y - holeDiameter / 2,
            width: holeDiameter,
            height: holeDiameter
        )
        shape = shape.union(innerEllipse.subtracting(CGPath(ellipseIn: holeRect, transform: nil)))

        // 3. Continuous rounded-square corners growing beyond the circle.
        if squareRevealProgress > 0 {
            let cornerInset = side * 0.1 * (1 - min(squareRevealProgress / 0.1, 1))
            let cornerRadius = (1 - squareRevealProgress) * side / 2 + squareRevealProgress * squareCornerRadiusPercent * side
            let roundedSquare = continuousRoundedRectPath(
                in: square.insetBy(dx: cornerInset, dy: cornerInset),
                cornerRadius: cornerRadius
            )
            shape = shape.union(roundedSquare.subtracting(CGPath(ellipseIn: square.insetBy(dx: 1, dy: 1), transform: nil)))
        }

        // 4. Round caps at both arc endpoints.
        if thickness > 0 {
            let startCap = CGRect(x: square.midX - thickness / 2, y: square.minY, width: thickness, height: thickness)
            let capDistance = side / 2 - thickness / 2
            let endCap = CGRect(
                x: center.x - thickness / 2 + cos(endAngle) * capDistance,
                y: center.y - thickness / 2 + sin(endAngle) * capDistance,
                width: thickness,
                height: thickness
            )
            shape = shape
                .union(CGPath(ellipseIn: startCap, transform: nil))
                .union(CGPath(ellipseIn: endCap, transform: nil))
        }
        return shape
    }

    /// Draws a continuous-curvature rounded rectangle (squircle corners) when radius allows,
    /// falling back to a circular rounded rectangle up to a full circle.
    static func continuousRoundedRectPath(in rect: CGRect, cornerRadius: CGFloat) -> CGPath {
        let halfSide = min(rect.width, rect.height) / 2
        guard halfSide > 0 else { return CGPath(rect: rect, transform: nil) }
        let radius = cornerRadius.isFinite ? min(max(cornerRadius, 0), halfSide) : 0
        let continuousLimit = halfSide / 1.52866483
        guard radius > 0 else { return CGPath(rect: rect, transform: nil) }
        guard radius <= continuousLimit else {
            return CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        }

        let path = CGMutablePath()
        func topLeft(_ xFactor: CGFloat, _ yFactor: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + xFactor * radius, y: rect.minY + yFactor * radius)
        }
        func topRight(_ xFactor: CGFloat, _ yFactor: CGFloat) -> CGPoint {
            CGPoint(x: rect.maxX - xFactor * radius, y: rect.minY + yFactor * radius)
        }
        func bottomRight(_ xFactor: CGFloat, _ yFactor: CGFloat) -> CGPoint {
            CGPoint(x: rect.maxX - xFactor * radius, y: rect.maxY - yFactor * radius)
        }
        func bottomLeft(_ xFactor: CGFloat, _ yFactor: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + xFactor * radius, y: rect.maxY - yFactor * radius)
        }

        path.move(to: topLeft(1.52866483, 0))
        path.addLine(to: topRight(1.52866471, 0))
        path.addCurve(to: topRight(0.66993427, 0.06549600), control1: topRight(1.08849323, 0), control2: topRight(0.86840689, 0))
        path.addLine(to: topRight(0.63149399, 0.07491100))
        path.addCurve(to: topRight(0.07491176, 0.63149399), control1: topRight(0.37282392, 0.16905899), control2: topRight(0.16906013, 0.37282401))
        path.addCurve(to: topRight(0, 1.52866483), control1: topRight(0, 0.86840701), control2: topRight(0, 1.08849299))
        path.addLine(to: bottomRight(0, 1.52866471))
        path.addCurve(to: bottomRight(0.06549569, 0.66993493), control1: bottomRight(0, 1.08849323), control2: bottomRight(0, 0.86840689))
        path.addLine(to: bottomRight(0.07491111, 0.63149399))
        path.addCurve(to: bottomRight(0.63149399, 0.07491111), control1: bottomRight(0.16905883, 0.37282392), control2: bottomRight(0.37282392, 0.16905883))
        path.addCurve(to: bottomRight(1.52866471, 0), control1: bottomRight(0.86840689, 0), control2: bottomRight(1.08849323, 0))
        path.addLine(to: bottomLeft(1.52866483, 0))
        path.addCurve(to: bottomLeft(0.66993397, 0.06549569), control1: bottomLeft(1.08849299, 0), control2: bottomLeft(0.86840701, 0))
        path.addLine(to: bottomLeft(0.63149399, 0.07491111))
        path.addCurve(to: bottomLeft(0.07491100, 0.63149399), control1: bottomLeft(0.37282401, 0.16905883), control2: bottomLeft(0.16906001, 0.37282392))
        path.addCurve(to: bottomLeft(0, 1.52866471), control1: bottomLeft(0, 0.86840689), control2: bottomLeft(0, 1.08849323))
        path.addLine(to: topLeft(0, 1.52866483))
        path.addCurve(to: topLeft(0.06549600, 0.66993397), control1: topLeft(0, 1.08849299), control2: topLeft(0, 0.86840701))
        path.addLine(to: topLeft(0.07491100, 0.63149399))
        path.addCurve(to: topLeft(0.63149399, 0.07491100), control1: topLeft(0.16906001, 0.37282401), control2: topLeft(0.37282401, 0.16906001))
        path.addCurve(to: topLeft(1.52866483, 0), control1: topLeft(0.86840701, 0), control2: topLeft(1.08849299, 0))
        path.closeSubpath()
        return path
    }
}

/// Runs `changes` with Core Animation implicit actions disabled.
func withoutImplicitAnimations(_ changes: () -> Void) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    changes()
    CATransaction.commit()
}
