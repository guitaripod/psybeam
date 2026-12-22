import MidgarCore
import PsybeamCore
import UIKit

extension ConversationViewController {
    var isOnline: Bool {
        #if DEBUG
        if LaunchOverrides.current.offline { return false }
        #endif
        return NetworkMonitor.shared.isOnline
    }

    func connectivityChanged() {
        if isOnline, knownBalance == nil, sessionStarted { refreshBalance() }
        refreshNotice()
    }

    /// Reads the balance for the upfront notice. A failed read leaves the
    /// balance unknown, which shows nothing: the hold still reports the truth.
    func refreshBalance() {
        #if DEBUG
        if let forced = LaunchOverrides.current.balance {
            knownBalance = forced
            refreshNotice()
            return
        }
        #endif
        Task {
            guard let balance = await credits.refresh() else {
                MidgarLog.notice("balance check failed", category: .ui)
                return
            }
            knownBalance = balance
            refreshNotice()
        }
    }

    /// The upfront state of the session: offline, out of minutes, or running
    /// low. Users with minutes and a connection see nothing at all.
    func refreshNotice() {
        let notice = isDemo || !sessionStarted || !features.showsSessionNotice || !mode.showsSessionNotice ? nil : SessionNotice.evaluate(
            isOnline: isOnline, balance: knownBalance, lowThreshold: CreditsModel.lowBalanceThreshold)
        guard notice != shownNotice else { return }
        shownNotice = notice
        if let notice {
            MidgarLog.info("session notice \(notice)", category: .ui)
            configureNotice(notice)
        }
        slideNotice(in: notice != nil)
        refitCaption()
        noticeButton.isUserInteractionEnabled = (notice?.offersStore ?? false) || (notice != nil && offersPhraseInstead(of: notice))
        if let text = noticeButton.accessibilityLabel, notice != nil {
            UIAccessibility.post(notification: .announcement, argument: text)
        }
    }

    /// The notice comes down from under the top bar and goes back up behind it.
    private func slideNotice(in shown: Bool) {
        let tucked = Motion.isReduced ? CGAffineTransform.identity : CGAffineTransform(translationX: 0, y: -14)
        if shown, noticeButton.alpha == 0 { UIView.performWithoutAnimation { noticeButton.transform = tucked } }
        Motion.settle {
            self.noticeButton.alpha = shown ? 1 : 0
            self.noticeButton.transform = shown ? .identity : tucked
        }
    }

    func configureNotice(_ notice: SessionNotice) {
        let (text, symbol, tint): (String, String, UIColor) = switch notice {
        case .offline where offersPhraseInstead(of: notice):
            (String(localized: "No connection. Tap to use Phrase mode, which works offline."), "wifi.slash", amber)
        case .offline:
            (String(localized: "No connection. Translation needs the internet."), "wifi.slash", amber)
        case .outOfMinutes where offersPhraseInstead(of: notice):
            (String(localized: "You’re out of minutes. Tap to buy more or use free Phrase mode."), "hourglass", errorRed)
        case .outOfMinutes:
            (String(localized: "You’re out of minutes. Tap to buy more."), "hourglass", errorRed)
        case .lowMinutes(let minutes):
            (String(localized: "\(minutes) minutes left. Tap to top up."), "hourglass.bottomhalf.filled", amber)
        }
        var config = UIButton.Configuration.plain()
        config.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold))
        config.imagePadding = 8
        config.imageColorTransformer = UIConfigurationColorTransformer { _ in tint }
        config.attributedTitle = AttributedString(text, attributes: AttributeContainer([
            .font: UIFontMetrics(forTextStyle: .subheadline).scaledFont(for: .systemFont(ofSize: 14, weight: .semibold), maximumPointSize: 22),
            .foregroundColor: UIColor.white,
        ]))
        config.titleAlignment = .leading
        config.contentInsets = NSDirectionalEdgeInsets(top: 9, leading: 14, bottom: 9, trailing: 16)
        config.background.backgroundColor = UIColor(white: 0.05, alpha: 0.72)
        config.background.strokeColor = tint.withAlphaComponent(0.6)
        config.background.strokeWidth = 1
        config.background.cornerRadius = 18
        noticeButton.configuration = config
        noticeButton.accessibilityLabel = text
        let actionable = notice.offersStore || offersPhraseInstead(of: notice)
        noticeButton.accessibilityTraits = actionable ? .button : .staticText
        noticeButton.menu = noticeMenu(for: notice)
        noticeButton.showsMenuAsPrimaryAction = noticeButton.menu != nil
    }

    /// Out of minutes or offline, Phrase mode still translates, so the notice offers it where this iPhone runs it.
    func offersPhraseInstead(of notice: SessionNotice?) -> Bool {
        guard viewModel.offersPhraseMode, let notice else { return false }
        switch notice {
        case .offline, .outOfMinutes: return true
        case .lowMinutes: return false
        }
    }

    /// The notice's choices when it offers Phrase mode: offline it switches at once; out of minutes it asks whether
    /// to buy minutes or switch.
    func noticeMenu(for notice: SessionNotice) -> UIMenu? {
        guard offersPhraseInstead(of: notice) else { return nil }
        let phrase = UIAction(title: String(localized: "Use free Phrase mode"), image: UIImage(systemName: "iphone")) { [weak self] _ in
            self?.choose(.phrase)
        }
        guard case .outOfMinutes = notice else { return UIMenu(children: [phrase]) }
        let buy = UIAction(title: String(localized: "Buy minutes"), image: UIImage(systemName: "cart")) { [weak self] _ in
            self?.presentStoreIfPossible()
        }
        return UIMenu(children: [buy, phrase])
    }

    /// On a 402 from /start (out of credits) the leg surfaces `.quotaExhausted`; present the credit store so the user can
    /// top up minutes. The 402 of a session start does not say how many credits the session needed, so the store opens
    /// without a shortfall; a call that reports one passes it. Running out or low is what opens it, unless the caller says
    /// the person came for it themselves.
    func presentStoreIfPossible(shortfall: Int? = nil, placement: MidgarSignal.Placement = .limit) {
        let fullScreen = VerticalBar.isPresent(in: traitCollection)
        guard features.offersPurchases, presentedViewController == nil,
              let store = CreditStoreSheet.makeController(
                credits: credits, placement: placement, shortfall: shortfall, configuresSheet: !fullScreen,
                onCoverChange: { [weak self] covering in self?.visualizer.setPaused(covering, for: .covered) })
        else { return }
        visualizer.setPaused(true, for: .covered)
        presentSheet(store)
    }
}
