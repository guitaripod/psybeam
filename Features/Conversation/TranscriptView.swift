import PsybeamCore
import UIKit

/// One finished exchange: what was said, in the speaker's own language, and
/// what the listener read on the big caption.
struct ConversationTurn: Equatable, Sendable {
    let speaker: Side
    let said: String
    let read: String
}

/// The conversation so far, as a quiet column of past turns. On a wide canvas
/// it fills the leading edge beside the live caption, so re-reading what was
/// just said costs no navigation at all; in a sheet it is the same list for a
/// window too narrow to hold both.
final class TranscriptView: UIView {
    private let headerLabel = UILabel()
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let emptyLabel = UILabel()
    private var turns: [ConversationTurn] = []
    private let showsHeader: Bool

    init(showsHeader: Bool) {
        self.showsHeader = showsHeader
        super.init(frame: .zero)
        headerLabel.isHidden = !showsHeader
        build()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// A new turn slides in under the others; anything else on the list stays as it is.
    func show(_ turns: [ConversationTurn]) {
        let shown = self.turns
        guard turns != shown else { return }
        self.turns = turns
        emptyLabel.setShown(turns.isEmpty)
        let dropped = shown.count + 1 - turns.count
        guard window != nil, !isHidden, !shown.isEmpty, (0...1).contains(dropped),
              Array(shown.dropFirst(dropped)) == Array(turns.dropLast())
        else {
            tableView.reloadData()
            scrollToLatest(animated: false)
            return
        }
        tableView.performBatchUpdates {
            if dropped == 1 { tableView.deleteRows(at: [IndexPath(row: 0, section: 0)], with: .fade) }
            tableView.insertRows(at: [IndexPath(row: turns.count - 1, section: 0)], with: .fade)
        }
        scrollToLatest()
    }

    func scrollToLatest(animated: Bool = true) {
        guard !turns.isEmpty else { return }
        tableView.layoutIfNeeded()
        let last = IndexPath(row: turns.count - 1, section: 0)
        guard tableView.numberOfRows(inSection: 0) > last.row else { return }
        tableView.scrollToRow(at: last, at: .bottom, animated: animated && window != nil)
    }

    private func build() {
        backgroundColor = UIColor(white: 0.04, alpha: 0.5)
        layer.cornerRadius = 26
        layer.cornerCurve = .continuous
        layer.borderWidth = 1
        layer.borderColor = UIColor.white.withAlphaComponent(0.12).cgColor
        clipsToBounds = true

        headerLabel.text = String(localized: "Transcript").uppercased()
        headerLabel.font = .systemFont(ofSize: 11, weight: .bold)
        headerLabel.textColor = UIColor.white.withAlphaComponent(0.45)
        headerLabel.translatesAutoresizingMaskIntoConstraints = false

        tableView.backgroundColor = .clear
        tableView.separatorStyle = .none
        tableView.showsVerticalScrollIndicator = false
        tableView.alwaysBounceVertical = true
        tableView.contentInset = UIEdgeInsets(top: 2, left: 0, bottom: 8, right: 0)
        tableView.register(TranscriptCell.self, forCellReuseIdentifier: TranscriptCell.reuseIdentifier)
        tableView.dataSource = self
        tableView.delegate = self
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 72
        tableView.translatesAutoresizingMaskIntoConstraints = false

        emptyLabel.text = String(localized: "Your conversation appears here as you speak.")
        emptyLabel.font = .systemFont(ofSize: 13, weight: .medium)
        emptyLabel.textColor = UIColor.white.withAlphaComponent(0.4)
        emptyLabel.numberOfLines = 0
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false

        addSubview(headerLabel)
        addSubview(tableView)
        addSubview(emptyLabel)

        NSLayoutConstraint.activate([
            headerLabel.topAnchor.constraint(equalTo: topAnchor, constant: showsHeader ? 16 : -22),
            headerLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            headerLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -12),

            tableView.topAnchor.constraint(equalTo: headerLabel.bottomAnchor, constant: 10),
            tableView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            tableView.trailingAnchor.constraint(equalTo: trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),

            emptyLabel.topAnchor.constraint(equalTo: tableView.topAnchor, constant: 6),
            emptyLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            emptyLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
        ])
    }
}

extension TranscriptView: UITableViewDataSource {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        turns.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: TranscriptCell.reuseIdentifier, for: indexPath)
        (cell as? TranscriptCell)?.show(turns[indexPath.row])
        return cell
    }
}

/// A turn's long press — or the pointer's secondary click — offers the two lines
/// the row shows, in the order they were read: the translation, then what was
/// actually said. Touch and the trackpad reach the same menu.
extension TranscriptView: UITableViewDelegate {
    func tableView(_ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath, point: CGPoint) -> UIContextMenuConfiguration? {
        guard turns.indices.contains(indexPath.row) else { return nil }
        let turn = turns[indexPath.row]
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in
            Self.menu(for: turn)
        }
    }

    private static func menu(for turn: ConversationTurn) -> UIMenu {
        var actions: [UIAction] = []
        if !turn.read.isEmpty {
            actions.append(copyAction(String(localized: "Copy Translation"), turn.read))
        }
        if !turn.said.isEmpty, turn.said != turn.read {
            actions.append(copyAction(String(localized: "Copy Original"), turn.said))
            actions.append(copyAction(String(localized: "Copy Both"), turn.said + "\n" + turn.read))
        }
        return UIMenu(children: actions)
    }

    private static func copyAction(_ title: String, _ text: String) -> UIAction {
        UIAction(title: title, image: UIImage(systemName: "doc.on.doc")) { _ in
            UIPasteboard.general.string = text
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }
}

private final class TranscriptCell: UITableViewCell {
    static let reuseIdentifier = "TranscriptCell"

    private let bar = UIView()
    private let captionLabel = UILabel()
    private let sourceLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        selectionStyle = .none
        build()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ turn: ConversationTurn) {
        let tint = turn.speaker == .traveler
            ? UIColor(red: 0.34, green: 0.74, blue: 1.0, alpha: 1)
            : UIColor(red: 0.42, green: 1.0, blue: 0.72, alpha: 1)
        bar.backgroundColor = tint
        let readable = turn.speaker == .traveler ? turn.said : turn.read
        let other = turn.speaker == .traveler ? turn.read : turn.said
        captionLabel.text = readable
        sourceLabel.text = other == readable ? nil : other
    }

    private func build() {
        bar.layer.cornerRadius = 1.5
        bar.translatesAutoresizingMaskIntoConstraints = false

        captionLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        captionLabel.textColor = UIColor.white.withAlphaComponent(0.92)
        captionLabel.numberOfLines = 3
        captionLabel.translatesAutoresizingMaskIntoConstraints = false
        captionLabel.castLegibilityShadow()

        sourceLabel.font = .systemFont(ofSize: 12, weight: .regular)
        sourceLabel.textColor = UIColor.white.withAlphaComponent(0.55)
        sourceLabel.numberOfLines = 2
        sourceLabel.translatesAutoresizingMaskIntoConstraints = false
        sourceLabel.castLegibilityShadow()

        contentView.addSubview(bar)
        contentView.addSubview(captionLabel)
        contentView.addSubview(sourceLabel)

        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            bar.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 5),
            bar.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -5),
            bar.widthAnchor.constraint(equalToConstant: 3),

            captionLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 4),
            captionLabel.leadingAnchor.constraint(equalTo: bar.trailingAnchor, constant: 10),
            captionLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -6),

            sourceLabel.topAnchor.constraint(equalTo: captionLabel.bottomAnchor, constant: 3),
            sourceLabel.leadingAnchor.constraint(equalTo: captionLabel.leadingAnchor),
            sourceLabel.trailingAnchor.constraint(equalTo: captionLabel.trailingAnchor),
            sourceLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8),
        ])
    }
}
