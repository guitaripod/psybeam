import UIKit

/// A glass plate that answers the pointer and the keyboard the way a control
/// does. A plain `UIVisualEffectView` with a tap recogniser gets no pointer
/// effect and Tab cannot reach it, so the gear is drawn on this instead: the
/// system platter on hover, a halo around its own corners on focus, and Return
/// or Space opening it.
final class GlassControlView: UIVisualEffectView {
    var onActivate: (() -> Void)?
    private lazy var hover = PointerHighlight(cornerRadius: layer.cornerRadius, padding: 8)

    init(cornerRadius: CGFloat) {
        super.init(effect: nil)
        layer.cornerRadius = cornerRadius
        layer.cornerCurve = .continuous
        clipsToBounds = true
        if #available(iOS 26.0, *) {
            hover.attach(to: self)
        }
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var canBecomeFocused: Bool { isUserInteractionEnabled }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateFocusHalo()
    }

    /// The halo follows the plate rather than the layer's bounds, so focus reads
    /// the same here as on a bar button instead of as a recolour.
    private func updateFocusHalo() {
        guard bounds.width > 0, bounds.height > 0 else { return }
        focusEffect = UIFocusHaloEffect(path: UIBezierPath(roundedRect: bounds, cornerRadius: layer.cornerRadius))
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard isFocused, presses.contains(where: Self.activates) else {
            super.pressesBegan(presses, with: event)
            return
        }
        onActivate?()
    }

    private static func activates(_ press: UIPress) -> Bool {
        switch press.key?.keyCode {
        case .keyboardSpacebar, .keyboardReturnOrEnter, .keypadEnter: true
        default: false
        }
    }
}
