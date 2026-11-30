import UIKit

/// The caption card: the plate the status, the prompt, the translation and the
/// source line sit on, in the flat translucent recipe of the language pill
/// rather than live glass, which would re-sample the aurora every frame. The
/// aurora reaches white highlights; white type needs a plate under it to stay
/// the thing the other person can read in daylight.
final class CaptionCardView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        backgroundColor = UIColor(white: 0.04, alpha: 0.55)
        layer.cornerRadius = 26
        layer.cornerCurve = .continuous
        layer.borderWidth = 1
        layer.borderColor = UIColor.white.withAlphaComponent(0.12).cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }
}
