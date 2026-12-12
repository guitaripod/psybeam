import MidgarCore
import PsybeamCore
import UIKit

extension ConversationViewController {
    var mode: ConversationMode { viewModel.mode }

    var offersPhraseMode: Bool { viewModel.offersPhraseMode }

    /// The badge above the talk buttons says where the speech goes. Where Phrase mode runs it is also the switch
    /// between the two modes, so the stranger's sign and the operator's choice are one control.
    func configureModeSwitch() {
        modeButton.translatesAutoresizingMaskIntoConstraints = false
        modeButton.showsMenuAsPrimaryAction = true
        modeButton.isHidden = !viewModel.offersPhraseMode
        convoRoot.addSubview(modeButton)
        NSLayoutConstraint.activate([
            modeButton.leadingAnchor.constraint(equalTo: cloudBadgePill.leadingAnchor, constant: -8),
            modeButton.trailingAnchor.constraint(equalTo: cloudBadgePill.trailingAnchor, constant: 8),
            modeButton.topAnchor.constraint(equalTo: cloudBadgePill.topAnchor, constant: -10),
            modeButton.bottomAnchor.constraint(equalTo: cloudBadgePill.bottomAnchor, constant: 10),
        ])
        viewModel.modePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.modeChanged() }
            .store(in: &cancellables)
        refreshModeSwitch()
    }

    func refreshModeSwitch() {
        configureCloudBadge()
        modeButton.menu = makeModeMenu()
        modeButton.accessibilityLabel = cloudBadge.accessibilityLabel
        modeButton.accessibilityHint = String(localized: "Switches between live voice and Phrase mode")
        cloudBadge.isAccessibilityElement = modeButton.isHidden
    }

    func makeModeMenu() -> UIMenu {
        let live = UIAction(
            title: String(localized: "Live voice"),
            subtitle: String(localized: "Cloud AI, in your own voice, as you speak. Uses minutes."),
            image: UIImage(systemName: "cloud.fill"),
            state: mode == .live ? .on : .off
        ) { [weak self] _ in self?.choose(.live) }
        let phrase = UIAction(
            title: String(localized: "Phrase mode"),
            subtitle: String(localized: "On this iPhone, phrase by phrase. Free, works offline."),
            image: UIImage(systemName: "iphone"),
            state: mode == .phrase ? .on : .off
        ) { [weak self] _ in self?.choose(.phrase) }
        return UIMenu(title: String(localized: "How Psybeam translates"), children: [live, phrase])
    }

    /// Switches mode. Phrase mode first checks the pair: ready switches at once, a missing download asks for it, and a
    /// pair Apple's models do not speak says so and stays live.
    func choose(_ next: ConversationMode) {
        guard next != mode else { return }
        impact.impactOccurred()
        guard next == .phrase else {
            viewModel.setMode(.live)
            return
        }
        let pair = viewModel.pair
        Task {
            switch await PhraseSupport.readiness(of: pair) {
            case .ready:
                viewModel.setMode(.phrase)
            case .needsDownload:
                presentPhraseDownload(switchingMode: true)
            case .unsupported:
                presentPhraseUnsupported(pair)
            }
        }
    }

    func modeChanged() {
        MidgarLog.info("conversation mode \(mode.rawValue)", category: .ui)
        if mode == .phrase { MidgarSignals.noteFeature("phrase_mode") }
        refreshModeSwitch()
        refreshNotice()
        refreshResting()
        setStatus("", color: .clear)
        warmUpIfMicGranted()
    }

    /// Asks to download what Phrase mode needs for the current pair, then switches to it (or reconnects it) once
    /// the pair is ready.
    func presentPhraseDownload(switchingMode: Bool) {
        guard presentedViewController == nil else { return }
        let sheet = PhraseDownloadSheet.makeController(pair: viewModel.pair) { [weak self] ready in
            guard let self, ready else { return }
            if switchingMode || self.mode == .phrase {
                if self.mode != .phrase { self.viewModel.setMode(.phrase) } else { self.warmUpIfMicGranted() }
                self.setStatus("", color: .clear)
            }
        }
        present(sheet, animated: true)
    }

    func presentPhraseUnsupported(_ pair: LanguagePair) {
        let alert = UIAlertController(
            title: nil,
            message: String(localized: "Phrase mode can’t translate between \(LanguageNames.inUILanguage(pair.traveler)) and \(LanguageNames.inUILanguage(pair.local)) on this iPhone yet. Live voice can."),
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .default))
        present(alert, animated: true)
    }
}
