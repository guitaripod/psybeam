import UIKit

/// How the conversation screen moves. Every animation takes touches while it runs, since UIKit otherwise drops a press on
/// a view it is animating, and continues from what is on screen, so quick changes never jump. With Reduce Motion on,
/// things fade and resize without springing, scaling or turning.
enum Motion {
    static var isReduced: Bool { UIAccessibility.isReduceMotionEnabled }

    static func settle(
        duration: TimeInterval = 0.42, bounce: CGFloat = 0.14, _ changes: @escaping () -> Void,
        completion: ((Bool) -> Void)? = nil
    ) {
        UIView.animate(
            springDuration: isReduced ? 0.25 : duration, bounce: isReduced ? 0 : bounce, initialSpringVelocity: 0, delay: 0,
            options: [.allowUserInteraction, .beginFromCurrentState], animations: changes, completion: completion)
    }

    static func fade(
        duration: TimeInterval = 0.22, _ changes: @escaping () -> Void, completion: ((Bool) -> Void)? = nil
    ) {
        UIView.animate(
            withDuration: duration, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState, .curveEaseOut],
            animations: changes, completion: completion)
    }
}

extension UIView {
    /// Dissolves whatever this view draws now into what it draws after the current change.
    func dissolveNextChange(duration: TimeInterval = 0.18) {
        guard window != nil else { return }
        let transition = CATransition()
        transition.type = .fade
        transition.duration = duration
        transition.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(transition, forKey: "psybeam.dissolve")
    }

    /// Fades the view in or out, and hides it once it is gone so it takes no touches and VoiceOver skips it.
    func setShown(_ shown: Bool) {
        guard window != nil else {
            isHidden = !shown
            alpha = shown ? 1 : 0
            return
        }
        if shown {
            guard isHidden || alpha < 1 else { return }
            if isHidden {
                alpha = 0
                isHidden = false
            }
            Motion.fade { self.alpha = 1 }
        } else {
            guard !isHidden, alpha > 0 else { return }
            Motion.fade { self.alpha = 0 } completion: { _ in
                if self.alpha == 0 { self.isHidden = true }
            }
        }
    }

    /// Leaves a picture of the view behind that fades away in its place, so the view itself can take its next content now.
    func leaveFadingCopy() {
        guard window != nil, alpha > 0, !isHidden, bounds.width > 0, bounds.height > 0,
              let superview, let copy = snapshotView(afterScreenUpdates: false)
        else { return }
        copy.bounds = bounds
        copy.center = center
        copy.transform = transform
        copy.alpha = alpha
        copy.isUserInteractionEnabled = false
        superview.insertSubview(copy, aboveSubview: self)
        Motion.fade { copy.alpha = 0 } completion: { _ in copy.removeFromSuperview() }
    }

    /// Brings the view in at `transform`, rising into place from slightly smaller.
    func enter(at transform: CGAffineTransform) {
        guard window != nil else {
            self.transform = transform
            alpha = 1
            return
        }
        UIView.performWithoutAnimation {
            alpha = 0
            self.transform = Motion.isReduced ? transform : transform.scaledBy(x: 0.94, y: 0.94)
        }
        Motion.settle {
            self.alpha = 1
            self.transform = transform
        }
    }

    /// The soft shadow that keeps words readable over the aurora. A layer shadow is drawn again for every frame of
    /// whatever moves beneath it, and the aurora always moves, so the words and their shadow are kept as one picture that
    /// is only redrawn when the words change.
    func castLegibilityShadow(opacity: Float = 0.6, radius: CGFloat = 6) {
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = opacity
        layer.shadowRadius = radius
        layer.shadowOffset = .zero
        layer.masksToBounds = false
        layer.shouldRasterize = true
        layer.rasterizationScale = max(traitCollection.displayScale, 2)
        registerForTraitChanges([UITraitDisplayScale.self]) { (view: Self, _) in
            view.layer.rasterizationScale = max(view.traitCollection.displayScale, 2)
        }
    }
}

/// A label whose words move with the layout but never through a size in between: animating a label's height would cut its
/// first and last lines until it arrived.
final class StageLabel: UILabel {
    override func action(for layer: CALayer, forKey event: String) -> (any CAAction)? {
        event == "bounds" ? NSNull() : super.action(for: layer, forKey: event)
    }
}
