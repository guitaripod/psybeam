import PsybeamCore
import UIKit

/// The conversation's rooms at the foot of the iPhone Duo's side bar: the
/// transcript, the swap, the settings and the minutes. They are plain
/// `UIBarButtonItem`s with an icon and a title, because a custom view never
/// goes vertical, and the toolbar exists only while the bars run down an edge,
/// since a horizontal toolbar would otherwise cost a row above the thumb.
extension ConversationViewController {
    func installBarChrome() {
        VerticalBar.observe(self) { (self: ConversationViewController) in self.updateBarChrome() }
        updateBarChrome()
    }

    func updateBarChrome() {
        let vertical = VerticalBar.isPresent(in: traitCollection)
        navigationController?.setToolbarHidden(!vertical, animated: false)
        gearGlass.alpha = vertical ? 0 : 1
        gearGlass.isUserInteractionEnabled = !vertical
        gearGlass.isAccessibilityElement = !vertical
        toolbarItems = vertical ? footerItems() : nil
    }

    private func footerItems() -> [UIBarButtonItem] {
        var items = [
            barItem(String(localized: "Transcript"), "text.bubble", #selector(showTranscript)),
            barItem(String(localized: "Swap"), "arrow.left.arrow.right", #selector(swapLanguages)),
            barItem(String(localized: "Settings"), "gearshape", #selector(openSettings)),
        ]
        if features.offersPurchases {
            items.append(barItem(minutesTitle, "hourglass", #selector(openMinutes)))
        }
        return items
    }

    private var minutesTitle: String {
        let minutes = credits.balance
        return minutes > 0 ? String(localized: "\(minutes) min") : String(localized: "Minutes")
    }

    private func barItem(_ title: String, _ symbol: String, _ action: Selector) -> UIBarButtonItem {
        UIBarButtonItem(
            title: title,
            image: UIImage(systemName: symbol),
            target: self,
            action: action
        )
    }

    /// Where the transcript is a column beside the caption, the item takes the
    /// reader to the latest turn; where the window is too narrow to hold both,
    /// it opens the same list as a sheet.
    @objc func showTranscript() {
        impact.impactOccurred()
        guard (appliedPlan?.transcriptWidth ?? 0) > 0 else {
            presentTranscriptSheet()
            return
        }
        transcriptRail.scrollToLatest()
    }

    func presentTranscriptSheet() {
        guard presentedViewController == nil else { return }
        let sheet = TranscriptSheetViewController(turns: turns)
        let nav = UINavigationController(rootViewController: sheet)
        nav.overrideUserInterfaceStyle = .dark
        presentSheet(nav) {
            $0.detents = [.medium(), .large()]
            $0.prefersGrabberVisible = true
        }
    }

    @objc func openMinutes() {
        impact.impactOccurred()
        presentStoreIfPossible(placement: .entry)
    }

    /// The minutes item is a live balance, so it is rebuilt when the wallet
    /// reports a new one.
    func refreshMinutesItem() {
        guard VerticalBar.isPresent(in: traitCollection) else { return }
        toolbarItems = footerItems()
    }
}

/// The transcript as a sheet, for the outer display and any window too narrow
/// to carry a column of history beside the caption.
final class TranscriptSheetViewController: UIViewController {
    private let transcript = TranscriptView(showsHeader: false)
    private let turns: [ConversationTurn]

    init(turns: [ConversationTurn]) {
        self.turns = turns
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "Transcript")
        view.backgroundColor = UIColor(white: 0.05, alpha: 1)
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            systemItem: .done,
            primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })

        transcript.translatesAutoresizingMaskIntoConstraints = false
        transcript.show(turns)
        view.addSubview(transcript)
        NSLayoutConstraint.activate([
            transcript.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            transcript.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 20),
            transcript.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -20),
            transcript.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12),
        ])
    }
}
