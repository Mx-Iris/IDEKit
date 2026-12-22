import AppKit
import UIFoundation

/// Replacement content-shaped loading placeholder laying out pulsing rounded bars and optional
/// leading icon squares, automatically restarting its pulse animation when moved across windows.
@MainActor
public final class SkeletonPlaceholderView: NSView {
    public struct Bar: Hashable, Sendable {
        public enum Width: Hashable, Sendable {
            case fraction(CGFloat)
            case points(CGFloat)
        }

        public var width: Width
        public var height: CGFloat

        public init(width: Width, height: CGFloat) {
            self.width = width
            self.height = height
        }
    }

    public struct Row: Hashable, Sendable {
        public var leadingInset: CGFloat
        public var iconLength: CGFloat?
        public var bars: [Bar]

        public init(leadingInset: CGFloat = 0, iconLength: CGFloat? = nil, bars: [Bar]) {
            self.leadingInset = leadingInset
            self.iconLength = iconLength
            self.bars = bars
        }
    }

    private enum Metrics {
        static let spacingBetweenRows: CGFloat = 10
        static let spacingBetweenBars: CGFloat = 4
        static let spacingAfterIcon: CGFloat = 8
        static let barCornerRadius: CGFloat = 3
        static let iconCornerRadius: CGFloat = 5
    }

    private enum Animation {
        static let key = "SkeletonPlaceholderViewPulse"
        static let minimumOpacity: Float = 0.5
        static let halfCycleDuration: TimeInterval = 0.65
    }

    public var rows: [Row] {
        didSet {
            guard rows != oldValue else { return }
            rebuildRowViews()
        }
    }

    /// Full uncompressed height of all rows with standard row spacing.
    public var contentHeight: CGFloat {
        let rowHeights = rows.map { row in
            let barsHeight = row.bars.reduce(0) { $0 + $1.height }
                + Metrics.spacingBetweenBars * CGFloat(max(row.bars.count - 1, 0))
            return max(row.iconLength ?? 0, barsHeight)
        }
        return rowHeights.reduce(0, +) + Metrics.spacingBetweenRows * CGFloat(max(rows.count - 1, 0))
    }

    public var isPresentingPlaceholder = false {
        didSet {
            guard isPresentingPlaceholder != oldValue else { return }
            isHidden = !isPresentingPlaceholder
            updatePulseAnimation()
        }
    }

    package var isPulsing: Bool {
        layer?.animation(forKey: Animation.key) != nil
    }

    public init(rows: [Row]) {
        self.rows = rows
        super.init(frame: .zero)
        wantsLayer = true
        isHidden = true
        rebuildRowViews()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updatePulseAnimation()
    }

    // MARK: - Layout

    private func rebuildRowViews() {
        for subview in subviews {
            subview.removeFromSuperview()
        }

        var previousRowView: NSView?

        for (rowIndex, row) in rows.enumerated() {
            let barsHeight = row.bars.reduce(0) { $0 + $1.height }
                + Metrics.spacingBetweenBars * CGFloat(max(row.bars.count - 1, 0))
            let expectedRowHeight = max(row.iconLength ?? 0, barsHeight)

            let rowView = NSView()
            rowView.translatesAutoresizingMaskIntoConstraints = false
            addSubview(rowView)

            var rowConstraints: [NSLayoutConstraint] = [
                rowView.leadingAnchor.constraint(equalTo: leadingAnchor),
                rowView.trailingAnchor.constraint(equalTo: trailingAnchor),
                rowView.heightAnchor.constraint(equalToConstant: expectedRowHeight),
            ]
            if let previousRowView {
                let minimumSpacingConstraint = rowView.topAnchor.constraint(greaterThanOrEqualTo: previousRowView.bottomAnchor)
                let preferredSpacingConstraint = rowView.topAnchor.constraint(
                    equalTo: previousRowView.bottomAnchor,
                    constant: Metrics.spacingBetweenRows
                )
                preferredSpacingConstraint.priority = .defaultHigh
                rowConstraints.append(contentsOf: [minimumSpacingConstraint, preferredSpacingConstraint])
            } else {
                rowConstraints.append(rowView.topAnchor.constraint(equalTo: topAnchor))
            }
            if rowIndex == rows.count - 1 {
                let minimumBottomConstraint = rowView.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor)
                let preferredBottomConstraint = rowView.bottomAnchor.constraint(equalTo: bottomAnchor)
                preferredBottomConstraint.priority = .defaultHigh
                rowConstraints.append(contentsOf: [minimumBottomConstraint, preferredBottomConstraint])
            }
            NSLayoutConstraint.activate(rowConstraints)

            var leadingBarAnchorView: NSView?

            if let iconLength = row.iconLength {
                let iconView = PlaceholderShapeView()
                iconView.translatesAutoresizingMaskIntoConstraints = false
                iconView.cornerRadius = Metrics.iconCornerRadius
                rowView.addSubview(iconView)
                NSLayoutConstraint.activate([
                    iconView.leadingAnchor.constraint(equalTo: rowView.leadingAnchor, constant: row.leadingInset),
                    iconView.centerYAnchor.constraint(equalTo: rowView.centerYAnchor),
                    iconView.widthAnchor.constraint(equalToConstant: iconLength),
                    iconView.heightAnchor.constraint(equalToConstant: iconLength),
                    iconView.topAnchor.constraint(greaterThanOrEqualTo: rowView.topAnchor),
                    iconView.bottomAnchor.constraint(lessThanOrEqualTo: rowView.bottomAnchor),
                ])
                leadingBarAnchorView = iconView
            }

            if !row.bars.isEmpty {
                let barsContainerView = NSView()
                barsContainerView.translatesAutoresizingMaskIntoConstraints = false
                rowView.addSubview(barsContainerView)

                var containerConstraints: [NSLayoutConstraint] = [
                    barsContainerView.trailingAnchor.constraint(equalTo: rowView.trailingAnchor),
                    barsContainerView.centerYAnchor.constraint(equalTo: rowView.centerYAnchor),
                    barsContainerView.topAnchor.constraint(greaterThanOrEqualTo: rowView.topAnchor),
                    barsContainerView.bottomAnchor.constraint(lessThanOrEqualTo: rowView.bottomAnchor),
                ]
                if let leadingBarAnchorView {
                    containerConstraints.append(
                        barsContainerView.leadingAnchor.constraint(
                            equalTo: leadingBarAnchorView.trailingAnchor,
                            constant: Metrics.spacingAfterIcon
                        )
                    )
                } else {
                    containerConstraints.append(
                        barsContainerView.leadingAnchor.constraint(equalTo: rowView.leadingAnchor, constant: row.leadingInset)
                    )
                }
                NSLayoutConstraint.activate(containerConstraints)

                var previousBarView: NSView?

                for (barIndex, bar) in row.bars.enumerated() {
                    let barView = PlaceholderShapeView()
                    barView.translatesAutoresizingMaskIntoConstraints = false
                    barView.cornerRadius = min(Metrics.barCornerRadius, bar.height / 2)
                    barsContainerView.addSubview(barView)

                    var barConstraints: [NSLayoutConstraint] = [
                        barView.leadingAnchor.constraint(equalTo: barsContainerView.leadingAnchor),
                        barView.heightAnchor.constraint(equalToConstant: bar.height),
                        barView.trailingAnchor.constraint(lessThanOrEqualTo: barsContainerView.trailingAnchor),
                    ]
                    if let previousBarView {
                        barConstraints.append(
                            barView.topAnchor.constraint(
                                equalTo: previousBarView.bottomAnchor,
                                constant: Metrics.spacingBetweenBars
                            )
                        )
                    } else {
                        barConstraints.append(barView.topAnchor.constraint(equalTo: barsContainerView.topAnchor))
                    }
                    if barIndex == row.bars.count - 1 {
                        barConstraints.append(barView.bottomAnchor.constraint(equalTo: barsContainerView.bottomAnchor))
                    }
                    switch bar.width {
                    case .fraction(let fraction):
                        let widthConstraint = barView.widthAnchor.constraint(equalTo: widthAnchor, multiplier: fraction)
                        widthConstraint.priority = .defaultHigh
                        barConstraints.append(widthConstraint)
                    case .points(let points):
                        let widthConstraint = barView.widthAnchor.constraint(equalToConstant: points)
                        widthConstraint.priority = .defaultHigh
                        barConstraints.append(widthConstraint)
                    }
                    NSLayoutConstraint.activate(barConstraints)
                    previousBarView = barView
                }
            }

            previousRowView = rowView
        }
    }

    // MARK: - Animation

    private func updatePulseAnimation() {
        guard isPresentingPlaceholder, window != nil else {
            layer?.removeAnimation(forKey: Animation.key)
            return
        }
        guard layer?.animation(forKey: Animation.key) == nil else { return }

        let pulseAnimation = CABasicAnimation(keyPath: "opacity")
        pulseAnimation.fromValue = 1.0
        pulseAnimation.toValue = Animation.minimumOpacity
        pulseAnimation.duration = Animation.halfCycleDuration
        pulseAnimation.autoreverses = true
        pulseAnimation.repeatCount = .infinity
        pulseAnimation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer?.add(pulseAnimation, forKey: Animation.key)
    }
}

// MARK: - Presets

public extension SkeletonPlaceholderView {
    private static let widthPattern: [CGFloat] = [0.62, 0.45, 0.71, 0.38, 0.55, 0.66, 0.42, 0.58]

    /// Generic list placeholder with a leading 20 pt icon square, a primary title bar, and a
    /// shorter subtitle bar across deterministic width ratios.
    static func listPlaceholder(rowCount: Int = 5) -> SkeletonPlaceholderView {
        let rows = (0..<max(0, rowCount)).map { rowIndex in
            Row(
                leadingInset: 4,
                iconLength: 20,
                bars: [
                    Bar(width: .fraction(widthPattern[rowIndex % widthPattern.count]), height: 11),
                    Bar(width: .fraction(widthPattern[(rowIndex + 3) % widthPattern.count] * 0.6), height: 8),
                ]
            )
        }
        return SkeletonPlaceholderView(rows: rows)
    }
}

// MARK: - Shapes

private extension SkeletonPlaceholderView {
    @MainActor
    final class PlaceholderShapeView: LayerBackedView {
        private static let shapeColor = NSColor(name: "IDEKit.SkeletonPlaceholderShape") { appearance in
            switch appearance.bestMatch(from: [.aqua, .darkAqua]) {
            case .darkAqua:
                NSColor.white.withAlphaComponent(0.13)
            default:
                NSColor.black.withAlphaComponent(0.10)
            }
        }

        override func setup() {
            super.setup()
            backgroundColor = Self.shapeColor
        }
    }
}
