import MidgarCore
import UIKit

final class TalkButton: UIVisualEffectView {
    let languageLabel = UILabel()
    private let icon = UIImageView()
    private let hintLabel = UILabel()
    private let accent: UIColor
    private var isActive = false
    private var isBeckoning = false
    private var pressAccepted = false
    private let micSymbol: String
    private var scale: CGFloat = 0
    private lazy var hover = PointerHighlight(cornerRadius: layer.cornerRadius)

    /// Asked on touch-down; returning false (no consent yet, mic denied) keeps
    /// the button at rest instead of lighting it up for a hold that never started.
    var onPress: (() -> Bool)?
    var onRelease: (() -> Void)?

    init(accent: UIColor, hint: String, micSymbol: String) {
        self.accent = accent
        self.micSymbol = micSymbol
        super.init(effect: nil)
        if #available(iOS 26.0, *) {
            let glass = UIGlassEffect()
            glass.isInteractive = true
            effect = glass
        } else {
            effect = UIBlurEffect(style: .systemThinMaterialDark)
        }
        translatesAutoresizingMaskIntoConstraints = false
        layer.cornerRadius = 26
        layer.cornerCurve = .continuous
        clipsToBounds = true
        layer.borderWidth = 2
        layer.borderColor = accent.withAlphaComponent(0.55).cgColor
        contentView.backgroundColor = Self.restingFill

        icon.tintColor = accent
        icon.contentMode = .center

        languageLabel.textColor = .white
        languageLabel.textAlignment = .center
        languageLabel.adjustsFontSizeToFitWidth = true
        languageLabel.minimumScaleFactor = 0.6

        hintLabel.text = hint
        hintLabel.textColor = UIColor.white.withAlphaComponent(0.72)
        hintLabel.textAlignment = .center

        let stack = UIStackView(arrangedSubviews: [icon, languageLabel, hintLabel])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: contentView.leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -8),
        ])

        let press = UILongPressGestureRecognizer(target: self, action: #selector(handlePress(_:)))
        press.minimumPressDuration = 0
        addGestureRecognizer(press)
        isExclusiveTouch = true
        isMultipleTouchEnabled = false

        isAccessibilityElement = true
        accessibilityTraits = .button
        hover.attach(to: self)
        setScale(1)
    }

    /// Sets the icon and type to `scale` times their phone size, so a tablet's larger buttons carry type to match.
    func setScale(_ scale: CGFloat) {
        guard scale != self.scale else { return }
        self.scale = scale
        icon.image = UIImage(systemName: micSymbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 26 * scale, weight: .semibold))
        languageLabel.font = .systemFont(ofSize: (21 * scale).rounded(), weight: .bold)
        hintLabel.font = .systemFont(ofSize: (12 * scale).rounded(), weight: .semibold)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func setActive(_ active: Bool) {
        isActive = active
        icon.removeAllSymbolEffects()
        layer.removeAnimation(forKey: Self.beckonKey)
        if active {
            if !Motion.isReduced { icon.addSymbolEffect(.pulse, options: .repeat(.continuous)) }
        } else {
            startBeckonIfNeeded()
        }
        Motion.settle(duration: active ? 0.22 : 0.34, bounce: active ? 0.2 : 0.3) {
            self.transform = active && !Motion.isReduced ? CGAffineTransform(scaleX: 1.06, y: 1.06) : .identity
            self.layer.borderColor = self.accent.withAlphaComponent(active ? 1.0 : 0.55).cgColor
            self.layer.borderWidth = active ? 3 : 2
            self.icon.tintColor = active ? .white : self.accent
            self.contentView.backgroundColor = active ? self.fill(at: 0) : Self.restingFill
        }
    }

    /// While held, the plate fills with its colour as the voice rises, so the thumb's own button shows it is being heard.
    func setLevel(_ level: Float) {
        guard isActive else { return }
        UIView.animate(withDuration: 0.12, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState, .curveLinear]) {
            self.contentView.backgroundColor = self.fill(at: CGFloat(min(max(level, 0), 1)))
        }
    }

    private static let restingFill = UIColor(white: 0.04, alpha: 0.42)

    private func fill(at level: CGFloat) -> UIColor {
        deepAccent.withAlphaComponent(0.55 + 0.35 * level)
    }

    /// The side's colour dark enough for the white name to stay readable on it.
    private lazy var deepAccent: UIColor = {
        var (red, green, blue): (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
        accent.getRed(&red, green: &green, blue: &blue, alpha: nil)
        return UIColor(red: red * 0.42, green: green * 0.42, blue: blue * 0.42, alpha: 1)
    }()

    /// The first-run coach's pointer: a slow breathing glow that says "this
    /// one" without looking like a live hold. Paused while the button is held.
    func setBeckoning(_ beckoning: Bool) {
        guard beckoning != isBeckoning else { return }
        isBeckoning = beckoning
        guard !isActive else { return }
        icon.removeAllSymbolEffects()
        layer.removeAnimation(forKey: Self.beckonKey)
        startBeckonIfNeeded()
    }

    private static let beckonKey = "psybeam.beckon"

    private func startBeckonIfNeeded() {
        guard isBeckoning else { return }
        if !Motion.isReduced { icon.addSymbolEffect(.breathe, options: .repeat(.continuous)) }
        let glow = CABasicAnimation(keyPath: "borderColor")
        glow.preferredFrameRateRange = MidgarFrameRate.ambient.range()
        glow.fromValue = accent.withAlphaComponent(0.55).cgColor
        glow.toValue = accent.cgColor
        glow.duration = 0.9
        glow.autoreverses = true
        glow.repeatCount = .infinity
        glow.isRemovedOnCompletion = false
        glow.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(glow, forKey: Self.beckonKey)
    }

    @objc private func handlePress(_ gesture: UILongPressGestureRecognizer) {
        switch gesture.state {
        case .began:
            beginHold()
        case .ended, .cancelled, .failed:
            endHold()
        default:
            break
        }
    }

    /// With a hardware keyboard the focused plate takes Space the way a thumb
    /// takes the screen: down starts the hold through the gate a touch goes
    /// through, and up ends it, so the keyboard never bypasses consent, the
    /// microphone, the coach or a turn already settling.
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard isFocused, presses.contains(where: { $0.key?.keyCode == .keyboardSpacebar || $0.key?.keyCode == .keyboardReturnOrEnter }) else {
            super.pressesBegan(presses, with: event)
            return
        }
        beginHold()
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard presses.contains(where: { $0.key?.keyCode == .keyboardSpacebar || $0.key?.keyCode == .keyboardReturnOrEnter }) else {
            super.pressesEnded(presses, with: event)
            return
        }
        endHold()
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        endHold()
        super.pressesCancelled(presses, with: event)
    }

    private func beginHold() {
        guard !pressAccepted else { return }
        pressAccepted = onPress?() ?? false
        if pressAccepted { setActive(true) }
    }

    private func endHold() {
        guard pressAccepted else { return }
        pressAccepted = false
        setActive(false)
        onRelease?()
    }

    /// VoiceOver's double tap is over at once, too short to speak in, so there one double tap starts the turn and the next
    /// ends it.
    override func accessibilityActivate() -> Bool {
        pressAccepted ? endHold() : beginHold()
        accessibilityTraits = pressAccepted ? [.button, .selected] : .button
        return true
    }

    override var canBecomeFocused: Bool { true }

    /// The plate is not a control, so the focus ring is its own to draw: the
    /// system halo, around the corners it already has.
    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0 else { return }
        focusEffect = UIFocusHaloEffect(path: UIBezierPath(roundedRect: bounds, cornerRadius: layer.cornerRadius))
    }
}
