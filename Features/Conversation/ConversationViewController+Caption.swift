import PsybeamCore
import UIKit

/// The words in the middle of the screen. One of two labels holds the stage at a time: the invitation to speak while a
/// turn opens, then the translation. The status above, the line that was heard below and the card behind them all follow
/// whichever it is.
extension ConversationViewController {
    /// What the status, the source line and the card are laid out around.
    enum CaptionHero {
        case prompt
        case translation
    }

    /// Text always faces the one who reads it: the other person sits across the phone, so theirs is upside down for you.
    static func facing(_ reader: Side) -> CGAffineTransform {
        reader == .local ? CGAffineTransform(rotationAngle: .pi) : .identity
    }

    /// Empty text means a turn is opening, which is the cue to invite its speaker in *their own* language: the recorded
    /// one, not the device's. The first words replace the invitation, facing the listener.
    func handleText(_ text: String, speaker: Side) {
        if text.isEmpty {
            invite(speaker)
        } else {
            showTranslation(text, to: speaker.other)
        }
    }

    private func invite(_ speaker: Side) {
        let language = speaker == .traveler ? displayedPair.traveler : displayedPair.local
        promptLabel.text = Self.speakPrompt(for: language)
        promptLabel.textColor = speaker == .traveler ? travelerAccent : localAccent
        promptLabel.accessibilityLanguage = language
        setHero(.prompt)
        promptLabel.enter(at: Self.facing(speaker))
        Motion.fade(duration: 0.12) { self.translatedLabel.alpha = 0 }
        relayout()
    }

    /// Streams the translation in. Its first words take the stage from the invitation, or from the last turn when the
    /// button was let go before they came; the rest dissolve in as they arrive.
    private func showTranslation(_ text: String, to listener: Side) {
        let opens = !turnProducedText || restingCaption != nil || captionReader != listener
        hasTranslation = true
        turnProducedText = true
        restingCaption = nil
        awaitedWords?.cancel()
        awaitedWords = nil
        captionSource = heardText
        if opens {
            translatedLabel.leaveFadingCopy()
        } else {
            translatedLabel.dissolveNextChange(duration: 0.12)
        }
        setHero(.translation)
        if opens { setSourceLine(heardText) }
        translatedLabel.attributedText = nil
        translatedLabel.textColor = .white
        translatedLabel.textAlignment = .center
        translatedLabel.font = fittedCaptionFont(for: text)
        translatedLabel.text = text
        translatedLabel.accessibilityLanguage = listener == .traveler ? displayedPair.traveler : displayedPair.local
        if opens {
            captionReader = listener
            translatedLabel.enter(at: Self.facing(listener))
            Motion.fade(duration: 0.12) { self.promptLabel.alpha = 0 }
        }
        relayout()
    }

    /// The words the speaker has said so far, always upright.
    func showSource(_ text: String) {
        heardText = text
        if turnProducedText { captionSource = text }
        setSourceLine(text)
        refitCaption()
        relayout()
    }

    func setSourceLine(_ text: String) {
        let shown = sourceLabel.text ?? ""
        guard shown != text else { return }
        if shown.isEmpty || text.isEmpty {
            sourceLabel.leaveFadingCopy()
            sourceLabel.text = text
            if !text.isEmpty { sourceLabel.enter(at: .identity) }
        } else {
            sourceLabel.dissolveNextChange(duration: 0.12)
            sourceLabel.text = text
        }
    }

    /// Let go before any translation came. When something was heard its words are usually a moment behind, always so in
    /// Phrase mode, so the screen waits for them instead of flashing the last turn in between.
    func awaitWords(of speaker: Side) {
        guard !heardText.isEmpty else {
            giveUpOnWords(of: speaker)
            return
        }
        Motion.fade { self.promptLabel.alpha = 0.35 }
        awaitedWords?.cancel()
        awaitedWords = Task { [weak self] in
            try? await Task.sleep(for: Self.patienceForWords)
            guard !Task.isCancelled else { return }
            self?.giveUpOnWords(of: speaker)
        }
    }

    private func giveUpOnWords(of speaker: Side) {
        awaitedWords = nil
        pendingTurns.remove(speaker)
        restoreResting()
    }

    static let patienceForWords: Duration = .milliseconds(2500)

    /// The invitation steps back and the last reply, or the idle hint, returns.
    func restoreResting() {
        setHero(.translation)
        refreshResting()
        if hasTranslation {
            setSourceLine(captionSource)
            refitCaption()
        }
        Motion.fade {
            self.promptLabel.alpha = 0
            self.translatedLabel.alpha = 1
        }
        relayout()
    }

    /// Shows a caption of the app's own, facing the operator. The same caption again changes nothing, so refreshing the
    /// screen never makes it blink.
    func showResting(_ caption: NSAttributedString) {
        guard restingCaption != caption else { return }
        translatedLabel.leaveFadingCopy()
        restingCaption = caption
        captionReader = .traveler
        translatedLabel.accessibilityLanguage = nil
        translatedLabel.attributedText = caption
        translatedLabel.enter(at: Self.facing(.traveler))
        relayout()
    }

    /// The closing beat of a turn: a small swell, so the caption reads as finished and not as paused mid-sentence.
    func settleCaption() {
        guard !Motion.isReduced else { return }
        let resting = Self.facing(captionReader)
        Motion.settle(duration: 0.18, bounce: 0) {
            self.translatedLabel.transform = resting.scaledBy(x: 1.035, y: 1.035)
        } completion: { _ in
            Motion.settle(duration: 0.4, bounce: 0.35) { self.translatedLabel.transform = Self.facing(self.captionReader) }
        }
    }

    func setStatus(_ text: String, color: UIColor) {
        guard text != shownStatus else {
            if !text.isEmpty { statusLabel.textColor = color }
            return
        }
        let wasShown = !shownStatus.isEmpty
        shownStatus = text
        cardTop.constant = text.isEmpty ? Self.cardTopWithoutStatus : Self.cardTopWithStatus
        if !text.isEmpty {
            if wasShown { statusLabel.dissolveNextChange() }
            statusLabel.text = text
            statusLabel.textColor = color
        }
        Motion.fade { self.statusLabel.alpha = text.isEmpty ? 0 : 1 }
        relayout()
    }

    func setHero(_ hero: CaptionHero) {
        guard hero != captionHero else { return }
        captionHero = hero
        NSLayoutConstraint.deactivate(hero == .prompt ? translationHeroConstraints : promptHeroConstraints)
        NSLayoutConstraint.activate(hero == .prompt ? promptHeroConstraints : translationHeroConstraints)
    }

    /// Moves everything to where the words now put it, together. Before the first layout there is nothing to move from.
    func relayout() {
        guard view.window != nil, appliedPlan != nil else { return }
        Motion.settle(duration: 0.36, bounce: 0.08) { self.convoRoot.layoutIfNeeded() }
    }

    /// The source line and the coach share the caption's room, so the type is measured again when either changes.
    func refitCaption() {
        guard hasTranslation, captionHero == .translation, restingCaption == nil, let text = translatedLabel.text, !text.isEmpty else { return }
        let font = fittedCaptionFont(for: text)
        guard font.pointSize != translatedLabel.font.pointSize else { return }
        translatedLabel.dissolveNextChange()
        translatedLabel.font = font
    }

    private func fittedCaptionFont(for text: String) -> UIFont {
        let base = appliedPlan?.captionPointSize ?? ConversationLayoutPlan.phoneCaptionPointSize
        guard let plan = appliedPlan else { return .systemFont(ofSize: base, weight: .bold) }
        let width = plan.captionColumn.upperBound - plan.captionColumn.lowerBound
        let size = CaptionFit.pointSize(for: text, base: base, room: CGSize(width: width, height: captionHeight(for: plan, width: width)))
        return .systemFont(ofSize: size, weight: .bold)
    }

    /// The height left for the caption between the top bar and the controls once the status, the source line and the
    /// coach have theirs.
    private func captionHeight(for plan: ConversationLayoutPlan, width: CGFloat) -> CGFloat {
        let insets = convoRoot.safeAreaInsets
        let notice = shownNotice == nil ? 0 : noticeButton.bounds.height + 12
        let top = insets.top + Self.topBarHeight + notice
        let controls = plan.arrangement == .stacked
            ? Self.stackedBottomClearance + plan.buttonRowHeight + cloudBadge.intrinsicContentSize.height
            : Self.sideBottomClearance
        let bottom = convoRoot.bounds.height - insets.bottom - controls
        let status = statusLabel.font.lineHeight + 2 * Self.statusGap
        let source = (sourceLabel.text ?? "").isEmpty ? 0 : fittingHeight(of: sourceLabel, width: width)
        let coach = coachLabel.alpha == 0 ? 0 : fittingHeight(of: coachLabel, width: width)
        return max(bottom - top - status - source - coach - Self.sourceGap - Self.statusGap, 60)
    }

    private func fittingHeight(of label: UILabel, width: CGFloat) -> CGFloat {
        label.textRect(
            forBounds: CGRect(x: 0, y: 0, width: width, height: .greatestFiniteMagnitude), limitedToNumberOfLines: label.numberOfLines
        ).height
    }

    static let statusGap: CGFloat = 22
    static let sourceGap: CGFloat = 16
    static let cardTopWithStatus: CGFloat = -22
    /// With no status showing, the card's top comes down to leave the margin its foot has.
    static let cardTopWithoutStatus: CGFloat = 1
    private static let topBarHeight: CGFloat = 8 + 46 + 8
    private static let stackedBottomClearance: CGFloat = 24 + 10 + 16
    private static let sideBottomClearance: CGFloat = 24
}
