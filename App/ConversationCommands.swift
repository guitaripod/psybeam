import UIKit

/// The iPad's menu bar, and the shortcuts a hardware keyboard reaches on any
/// device: Settings, the languages, the transcript, both translation modes and
/// the minutes. Every item lands on `AppDelegate`, the end of the responder
/// chain, and acts on the conversation the key window is showing, so the menu
/// never advertises a shortcut the screen in front cannot honour.
enum ConversationCommands {
    struct Item {
        let title: String
        let action: Selector
        let input: String?
        let modifiers: UIKeyModifierFlags

        init(_ title: String, _ action: Selector, input: String? = nil, modifiers: UIKeyModifierFlags = .command) {
            self.title = title
            self.action = action
            self.input = input
            self.modifiers = modifiers
        }

        var element: UIMenuElement {
            guard let input else { return UICommand(title: title, action: action) }
            return UIKeyCommand(title: title, action: action, input: input, modifierFlags: modifiers)
        }
    }

    static let settings = Item(String(localized: "Settings…"), #selector(AppDelegate.psybeamShowSettings(_:)), input: ",")

    static let swap = Item(
        String(localized: "Swap Languages"), #selector(AppDelegate.psybeamSwapLanguages(_:)), input: "s",
        modifiers: [.command, .shift])

    static let transcript = Item(String(localized: "Show Transcript"), #selector(AppDelegate.psybeamShowTranscript(_:)), input: "t")

    static let live = Item(String(localized: "Live Voice"), #selector(AppDelegate.psybeamUseLiveMode(_:)), input: "1")

    static let phrase = Item(String(localized: "Phrase Mode"), #selector(AppDelegate.psybeamUsePhraseMode(_:)), input: "2")

    static let minutes = Item(
        String(localized: "Buy Minutes…"), #selector(AppDelegate.psybeamBuyMinutes(_:)), input: "m",
        modifiers: [.command, .shift])

    static var conversation: [Item] { [swap, transcript, live, phrase, minutes] }

    static var all: [Item] { [settings] + conversation }

    /// Settings joins the app menu; the conversation's own commands get a menu
    /// beside View. File and Format have nothing behind them here, and a menu bar
    /// full of dead items is worse than none, so they go.
    static func build(into builder: any UIMenuBuilder) {
        guard builder.system == .main else { return }
        let settingsMenu = UIMenu(options: .displayInline, children: [settings.element])
        if builder.menu(for: .preferences) != nil {
            builder.replace(menu: .preferences, with: settingsMenu)
        } else if builder.menu(for: .about) != nil {
            builder.insertSibling(settingsMenu, afterMenu: .about)
        }
        if builder.menu(for: .file) != nil { builder.remove(menu: .file) }
        if builder.menu(for: .format) != nil { builder.remove(menu: .format) }
        let menu = UIMenu(
            title: String(localized: "Conversation"),
            identifier: UIMenu.Identifier("com.guitaripod.psybeam.conversation"),
            children: conversation.map(\.element)
        )
        if builder.menu(for: .view) != nil {
            builder.insertSibling(menu, afterMenu: .view)
        } else if builder.menu(for: .application) != nil {
            builder.insertSibling(menu, afterMenu: .application)
        }
    }
}

extension AppDelegate {
    /// Escape is not a menu command — no menu lists it — but it still has to work
    /// with a sheet in front, and a sheet leaves the conversation out of the
    /// responder chain. The app delegate is in it either way, and the sheet's own
    /// answer (Not now, for both the gate and the destination picker) comes first.
    override var keyCommands: [UIKeyCommand]? {
        [
            UIKeyCommand(
                title: String(localized: "Cancel"), action: #selector(psybeamCancel(_:)),
                input: UIKeyCommand.inputEscape, modifierFlags: [])
        ]
    }

    override func buildMenu(with builder: any UIMenuBuilder) {
        super.buildMenu(with: builder)
        ConversationCommands.build(into: builder)
    }

    /// A sheet in front takes the conversation's commands with it, and a shortcut
    /// the screen cannot honour is dimmed rather than pressed into nothing.
    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        guard ConversationCommands.all.contains(where: { $0.action == action }) else {
            return super.canPerformAction(action, withSender: sender)
        }
        guard let conversation else { return false }
        switch action {
        case #selector(psybeamShowSettings(_:)), #selector(psybeamSwapLanguages(_:)), #selector(psybeamUseLiveMode(_:)):
            return conversation.presentedViewController == nil
        case #selector(psybeamUsePhraseMode(_:)):
            return conversation.presentedViewController == nil && conversation.offersPhraseMode
        case #selector(psybeamBuyMinutes(_:)):
            return conversation.presentedViewController == nil && conversation.features.offersPurchases
        case #selector(psybeamShowTranscript(_:)):
            return !conversation.turns.isEmpty
        default:
            return true
        }
    }

    /// The mode items read as a pair of radios: the one the screen translates with
    /// is ticked.
    override func validate(_ command: UICommand) {
        super.validate(command)
        guard command.action == #selector(psybeamUseLiveMode(_:)) || command.action == #selector(psybeamUsePhraseMode(_:)) else { return }
        let isLive = conversation?.mode != .phrase
        command.state = command.action == #selector(psybeamUseLiveMode(_:)) ? (isLive ? .on : .off) : (isLive ? .off : .on)
    }

    @objc func psybeamShowSettings(_ sender: Any?) { conversation?.openSettings() }
    @objc func psybeamSwapLanguages(_ sender: Any?) { conversation?.swapLanguages() }
    @objc func psybeamShowTranscript(_ sender: Any?) { conversation?.showTranscript() }
    @objc func psybeamUseLiveMode(_ sender: Any?) { conversation?.choose(.live) }
    @objc func psybeamUsePhraseMode(_ sender: Any?) { conversation?.choose(.phrase) }
    @objc func psybeamBuyMinutes(_ sender: Any?) { conversation?.openMinutes() }

    /// Escape puts away what is on top: a sheet, with the answer its own buttons
    /// give it, and otherwise a hold left running.
    @objc func psybeamCancel(_ sender: Any?) {
        guard var presented = keyWindow?.rootViewController?.presentedViewController else {
            conversation?.cancelHeldTurn()
            return
        }
        while let over = presented.presentedViewController {
            presented = over
        }
        if let picker = presented as? DestinationPickerViewController {
            picker.skip()
        } else if let consent = presented as? ConsentViewController {
            consent.decline()
        } else {
            presented.dismiss(animated: true)
        }
    }

    private var keyWindow: UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }
    }

    /// The conversation the key window is showing. The app is a single scene, one
    /// window and one screen, which is why the menu can reach it directly.
    private var conversation: ConversationViewController? {
        (keyWindow?.rootViewController as? UINavigationController)?.viewControllers.first
            as? ConversationViewController
    }
}
