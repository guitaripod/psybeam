import AVFoundation
import Combine
import MidgarBoardUI
import MidgarCore
import MidgarPortal
import MidgarUI
import UIKit

/// The Settings sheet: MidgarUI's settings list with Psybeam's sections, inside a navigation controller so a language
/// row can push its picker. The list is rebuilt whenever something it shows changes: the minutes balance, either
/// language and the microphone mode.
final class SettingsViewController: UINavigationController {
    let viewModel: ConversationViewModel
    let credits: CreditsModel
    let onBrightnessChanged: () -> Void
    let onAutoDetectEnabled: () -> Void
    var onDismiss: (() -> Void)?
    /// Whether the sheet hides the screen under it: no longer as soon as it starts to leave, and again if a swipe down is
    /// let go halfway.
    var onCoverChange: ((Bool) -> Void)?

    private var cancellables = Set<AnyCancellable>()
    private var micModeTask: Task<Void, Never>?
    private var shownMicMode = SettingsViewController.currentMicModeName()
    private var shownBalance: Int?

    private lazy var list = MidgarSettingsViewController(
        title: String(localized: "Settings"),
        sections: makeSections(),
        portalCards: [MidgarEntryView(config: PsybeamMidgar.shared.portalConfig), MidgarFeedbackView(appStoreID: Links.appStoreID)],
        theme: .psybeam
    )

    init(
        viewModel: ConversationViewModel,
        credits: CreditsModel,
        onBrightnessChanged: @escaping () -> Void,
        onAutoDetectEnabled: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.credits = credits
        self.onBrightnessChanged = onBrightnessChanged
        self.onAutoDetectEnabled = onAutoDetectEnabled
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.tintColor = MidgarTheme.psybeam.uiAccent
        navigationBar.prefersLargeTitles = true
        list.navigationItem.rightBarButtonItem = UIBarButtonItem(
            systemItem: .done,
            primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        viewControllers = [list]
        shownBalance = credits.balance
        observeBalance()
        observeModelRegion()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isBeingDismissed { onCoverChange?(false) }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        onCoverChange?(true)
        MidgarSignals.noteScreen("settings")
        Task { await credits.refresh() }
        watchMicMode()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        micModeTask?.cancel()
        micModeTask = nil
        if presentingViewController == nil || isBeingDismissed {
            MicModePicker.shared.close()
            onDismiss?()
        }
    }

    /// Opens iOS's Mic Mode panel, or says where to allow the microphone when it is refused.
    func chooseMicMode() {
        Task {
            guard await !MicModePicker.shared.present() else { return }
            let alert = UIAlertController(
                title: String(localized: "Microphone is off"),
                message: String(localized: "Allow the microphone for Psybeam in the Settings app to choose Voice Isolation."),
                preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: String(localized: "Open Settings"), style: .default) { _ in
                guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                UIApplication.shared.open(url)
            })
            alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
            present(alert, animated: true)
        }
    }

    /// Rebuilds every row from the current state. Rows read their values when built, so a change is shown by building
    /// them again.
    func refreshList() {
        shownMicMode = Self.currentMicModeName()
        shownBalance = credits.balance
        list.sections = makeSections()
    }

    /// Keep the minutes row live: the credit store sheet (and in-session billing) change the wallet's balance while this
    /// screen stays presented, and dismissing a sheet doesn't re-fire `viewDidAppear` on the presenter, so the list
    /// follows the model's balance instead of only sampling it on appear.
    ///
    /// It rebuilds only for a balance the rows do not already show: the events also arrive while the sheet is still
    /// presenting, and a reload there recreates every cell, the SwiftUI card included, inside that animation.
    private func observeBalance() {
        credits.balanceChanges
            .receive(on: DispatchQueue.main)
            .sink { [weak self] balance in
                guard let self, balance != shownBalance else { return }
                refreshList()
            }
            .store(in: &cancellables)
    }

    /// The minutes section exists only where model features work, so the list follows Midgar's answer while the sheet
    /// stays presented.
    private func observeModelRegion() {
        NotificationCenter.default.publisher(for: MidgarModelRegion.didChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshList() }
            .store(in: &cancellables)
    }

    /// iOS offers no notification for the microphone mode, which the person changes in Control Center, so it is read
    /// once a second while the sheet is open and the list is rebuilt only when it changed.
    private func watchMicMode() {
        micModeTask?.cancel()
        micModeTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled else { return }
                if Self.currentMicModeName() != shownMicMode { refreshList() }
            }
        }
    }

    static func currentMicModeName() -> String {
        switch AVCaptureDevice.activeMicrophoneMode {
        case .voiceIsolation: String(localized: "Voice Isolation")
        case .wideSpectrum: String(localized: "Wide Spectrum")
        case .standard: String(localized: "Standard")
        @unknown default: String(localized: "Standard")
        }
    }
}
