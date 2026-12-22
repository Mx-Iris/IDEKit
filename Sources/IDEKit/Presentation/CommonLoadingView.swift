import AppKit
import UIFoundation

/// Full-pane loading overlay centering a system spinning indicator in the safe area while allowing
/// an opaque `backgroundColor` to cover the toolbar strip too, automatically flipping the spinner's
/// appearance for light/dark custom backgrounds without causing `updateLayer()` redraw loops.
@MainActor
public final class CommonLoadingView: XiblessView {
    /// Controls visibility and spinner animation. Starts `false` (`isHidden = true`) so clicks pass
    /// through to the underlying pane while idle.
    public var isRunning = false {
        didSet {
            isHidden = !isRunning
            if isRunning {
                progressIndicator.startAnimation(nil)
            } else {
                progressIndicator.stopAnimation(nil)
            }
        }
    }

    package let progressIndicator = NSProgressIndicator()

    private let backgroundEffectView: NSVisualEffectView? = {
        if #available(macOS 26.0, *) {
            nil
        } else {
            NSVisualEffectView()
        }
    }()

    public override init(frame frameRect: CGRect) {
        super.init(frame: frameRect)

        isHidden = true

        progressIndicator.translatesAutoresizingMaskIntoConstraints = false
        progressIndicator.style = .spinning
        progressIndicator.controlSize = .regular
        progressIndicator.isIndeterminate = true
        progressIndicator.isDisplayedWhenStopped = false
        progressIndicator.sizeToFit()

        if let backgroundEffectView {
            backgroundEffectView.translatesAutoresizingMaskIntoConstraints = false
            addSubview(backgroundEffectView)
            NSLayoutConstraint.activate([
                backgroundEffectView.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor),
                backgroundEffectView.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor),
                backgroundEffectView.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor),
                backgroundEffectView.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor),
            ])
        }

        addSubview(progressIndicator)
        NSLayoutConstraint.activate([
            progressIndicator.centerXAnchor.constraint(equalTo: safeAreaLayoutGuide.centerXAnchor),
            progressIndicator.centerYAnchor.constraint(equalTo: safeAreaLayoutGuide.centerYAnchor),
        ])
    }

    public override func updateLayer() {
        super.updateLayer()

        // Mutate subview properties only when values actually differ: this executes inside a display pass.
        if let backgroundEffectView, backgroundEffectView.isHidden != (backgroundColor != nil) {
            backgroundEffectView.isHidden = backgroundColor != nil
        }
        updateProgressIndicatorAppearance()
    }

    private func updateProgressIndicatorAppearance() {
        var backgroundLuma: CGFloat?
        if let backgroundColor {
            effectiveAppearance.performAsCurrentDrawingAppearance {
                guard let sRGBColor = backgroundColor.usingColorSpace(.sRGB) else { return }
                backgroundLuma = 0.2126 * sRGBColor.redComponent
                    + 0.7152 * sRGBColor.greenComponent
                    + 0.0722 * sRGBColor.blueComponent
            }
        }
        let targetAppearance = backgroundLuma.flatMap { NSAppearance(named: $0 < 0.5 ? .darkAqua : .aqua) }
        guard progressIndicator.appearance?.name != targetAppearance?.name else { return }
        progressIndicator.appearance = targetAppearance
    }
}
