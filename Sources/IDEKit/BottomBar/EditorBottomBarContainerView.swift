import AppKit
import AppKitPlus
import UIFoundation

/// Lays out an editor area with a bottom bar that the content passes under.
///
/// The content fills the whole container. The bar's height is a part of the content's bottom safe area,
/// so scroll views that reach down to it stop scrolling with their last line above the bar.
///
/// ```swift
/// let container = EditorBottomBarContainerView(contentView: splitView)
/// container.bottomBar.areaContent.leadingItemGroups = [[debugAreaItem]]
/// ```
///
/// Clicks on the bar stay there. The bar lies above whatever already covers the bottom of the container,
/// and where a sidebar covers a part of it, the items keep to the rest: both follow the safe area.
@MainActor
public final class EditorBottomBarContainerView: LayerBackedView {
    /// The editor area, for instance a split view with a pane for each editor.
    public let contentView: NSView

    public let bottomBar = EditorBottomBar()

    /// Whether the bar is left out, with its room given back to the content. Default: `false`.
    ///
    /// A bar without items stays unless this is set.
    public var isBottomBarHidden = false {
        didSet {
            guard isBottomBarHidden != oldValue else { return }
            updateBottomBarVisibility()
        }
    }

    /// Holds the content and has the bar's height in its safe area: what the host sets on its own view
    /// is left alone.
    let contentSafeAreaView = NSView()

    /// Blurs and dims the content below the bar.
    let bottomBarBackgroundView: NSView

    /// Where the background takes the color it draws over the content from. It lies behind the content;
    /// `nil` for a background that needs none.
    let backgroundCaptureView: NSView?

    public init(contentView: NSView) {
        self.contentView = contentView
        (bottomBarBackgroundView, backgroundCaptureView) = Self.makeBottomBarBackground()
        super.init(frame: .zero)
        // A container dragged lower than the bar would let it out at the top, over whatever is there.
        clipsToBounds = true

        for view in [contentSafeAreaView, contentView] {
            view.translatesAutoresizingMaskIntoConstraints = false
        }
        contentSafeAreaView.addSubview(contentView)
        addSubview(contentSafeAreaView)
        NSLayoutConstraint.activate(
            Self.constraints(pinning: contentSafeAreaView, to: self)
                + Self.constraints(pinning: contentView, to: contentSafeAreaView)
        )

        bottomBar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(bottomBar)
        NSLayoutConstraint.activate([
            bottomBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            bottomBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            bottomBar.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor),
        ])

        for (view, position, sibling) in [
            (backgroundCaptureView, NSWindow.OrderingMode.below, contentSafeAreaView),
            (bottomBarBackgroundView, .below, bottomBar),
        ] {
            guard let view else { continue }
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view, positioned: position, relativeTo: sibling)
            NSLayoutConstraint.activate(Self.constraints(pinning: view, to: bottomBar))
        }

        // Without it the text below would go on showing its I-beam.
        bottomBar.addInteraction(NSCursorInteraction(cursor: .arrow))
        updateBottomBarVisibility()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func updateBottomBarVisibility() {
        for view in [bottomBar, bottomBarBackgroundView, backgroundCaptureView] {
            view?.isHidden = isBottomBarHidden
        }
        contentSafeAreaView.additionalSafeAreaInsets.bottom =
            isBottomBarHidden ? 0 : bottomBar.intrinsicContentSize.height
    }

    /// The scroll edge effect of the system, as Xcode has it, where there is one, and a material otherwise.
    private static func makeBottomBarBackground() -> (backgroundView: NSView, captureView: NSView?) {
        #if AppleInternal
        let scrollPocketView = ScrollPocketView(edge: .bottom)
        if let captureView = scrollPocketView.captureView {
            return (scrollPocketView, captureView)
        }
        #endif
        let visualEffectView = NSVisualEffectView()
        visualEffectView.material = .headerView
        visualEffectView.blendingMode = .withinWindow
        return (visualEffectView, nil)
    }

    private static func constraints(pinning view: NSView, to otherView: NSView) -> [NSLayoutConstraint] {
        [
            view.topAnchor.constraint(equalTo: otherView.topAnchor),
            view.leadingAnchor.constraint(equalTo: otherView.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: otherView.trailingAnchor),
            view.bottomAnchor.constraint(equalTo: otherView.bottomAnchor),
        ]
    }
}
