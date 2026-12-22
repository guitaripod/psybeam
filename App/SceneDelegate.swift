import PsybeamCore
import Combine
import Foundation
import UIKit
import MidgarBoardUI
import MidgarCore
import MidgarUI

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private let credits = CreditsModel.live()
    private var creditsObservers: Set<AnyCancellable> = []
    private var didReportAdAttribution = false

    /// The Duo reports its new geometry about a tenth of a second before the first layout at the
    /// new size, and UIKit animates none of that move between displays. MidgarDisplayMove takes the
    /// picture before the layout and dissolves it into the new one; a window whose size did not
    /// change is left alone.
    @available(iOS 26.0, *)
    func windowScene(
        _ windowScene: UIWindowScene, didUpdateEffectiveGeometry previousEffectiveGeometry: UIWindowScene.Geometry
    ) {
        guard !windowScene.effectiveGeometry.isInteractivelyResizing else { return }
        MidgarDisplayMove.perform(in: window)
    }

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }

        if connectionOptions.urlContexts.contains(where: { Self.isWalkthroughLink($0.url) }) {
            AppSettings.firstRunStage = .chooseDestination
        }
        NetworkMonitor.shared.start()
        observeCreditsEvents()
        Task { await credits.start() }

        let window = UIWindow(windowScene: windowScene)
        window.overrideUserInterfaceStyle = UIUserInterfaceStyle(rawValue: AppSettings.appearance.rawValue) ?? .unspecified
        window.rootViewController = makeRoot()
        self.window = window
        window.makeKeyAndVisible()
        #if DEBUG
        sizeWindowForVerificationIfAsked(window)
        #endif

        MidgarBugBoard.handle(connectionOptions)
        reportAdAttributionOnce()
        MidgarLog.info("scene connected", category: .app)
    }

    /// The one quick action on the app's Home Screen icon opens the bug board.
    func windowScene(
        _ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void
    ) {
        completionHandler(MidgarBugBoard.handle(shortcutItem))
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        reportAdAttributionOnce()
        Task { await credits.refresh() }
        Task { await PsybeamMidgar.shared.refreshModelRegion() }
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        guard URLContexts.contains(where: { Self.isWalkthroughLink($0.url) }),
              let conversation
        else { return }
        MidgarLog.info("walkthrough link opened", category: .app)
        conversation.replayWalkthrough()
    }

    /// The conversation screen at the root of the navigation controller that
    /// gives it the system's side bar on the Duo.
    private var conversation: ConversationViewController? {
        (window?.rootViewController as? UINavigationController)?.viewControllers.first as? ConversationViewController
    }

    /// `psybeam://try`, the in-app event's deep link, replays the destination
    /// picker and try-it-yourself coach. A cold launch through it only has to
    /// reset the stored stage: the conversation screen then runs the walkthrough
    /// on its own once consent is settled.
    private static func isWalkthroughLink(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "psybeam" && url.host?.lowercased() == "try"
    }

    /// Reports the install attribution once per launch, driven from scene
    /// connection rather than scene activation.
    ///
    /// It must not wait for `sceneDidBecomeActive`: on the only launch that can
    /// ever produce an attribution, the first one after an ad-driven install, a
    /// permission alert is typically on screen, and a presented system alert keeps
    /// the scene `inactive` until the user answers it. The AdServices token is
    /// short-lived, so deferring capture until then loses the install. Nothing
    /// here touches the launch critical path: the wallet does the work on its own
    /// actor and remembers mako's verdict, so an install is settled once. A test
    /// host, a demo capture and a debug build have no wallet or say it is not a
    /// production launch, and report nothing.
    private func reportAdAttributionOnce() {
        guard !didReportAdAttribution, let wallet = PsybeamMidgar.shared.credits else { return }
        didReportAdAttribution = true
        Task {
            let result = await wallet.reportAdAttributionOnce()
            MidgarLog.info("ad attribution \(result.logDescription)", category: .auth)
        }
    }

    /// The balance transitions are the only app-visible trace of the wallet, so each change is written to the file log.
    private func observeCreditsEvents() {
        credits.balanceChanges
            .sink { MidgarLog.info("credits balance \($0)", category: .auth) }
            .store(in: &creditsObservers)
    }

    private func makeRoot() -> UIViewController {
        let credits = credits
        let provider = CreditsTranslationProvider(client: AICreditsManager.shared.client, onSettled: { await credits.refresh() })
        let travelerCall = RealtimeCallService(translationProvider: provider)
        let localCall = RealtimeCallService(translationProvider: provider)
        let phrase = Self.makePhraseCalls()
        let viewModel = ConversationViewModel(
            travelerCall: travelerCall, localCall: localCall, travelerPhrase: phrase?.traveler, localPhrase: phrase?.local)
        Task { await provider.settlePendingIfNeeded() }
        let conversation = ConversationViewController(viewModel: viewModel, credits: credits)
        let navigation = UINavigationController(rootViewController: conversation)
        navigation.setNavigationBarHidden(true, animated: false)
        return navigation
    }

    /// The on-device calls of Phrase mode, one per direction sharing one voice, on an iPhone that can run it.
    private static func makePhraseCalls() -> (traveler: any RealtimeCallProviding, local: any RealtimeCallProviding)? {
        guard #available(iOS 26.0, *), PhraseSupport.isAvailable else { return nil }
        let voice = PhraseVoice()
        return (PhraseCallService(voice: voice), PhraseCallService(voice: voice))
    }

    #if DEBUG
    /// `PSYBEAM_WINDOW=1194x834` lays the window out at that size, turned a quarter when it is wider than the screen,
    /// since a simulator in windowed mode refuses a programmatic rotation and no simctl command resizes a window. A
    /// window narrower than 680 points gets the compact width an iPad gives a split that size.
    private func sizeWindowForVerificationIfAsked(_ window: UIWindow) {
        guard let spec = ProcessInfo.processInfo.environment["PSYBEAM_WINDOW"] else { return }
        let sides = spec.split(separator: "x").compactMap { Double($0) }
        guard sides.count == 2 else { return }
        let screen = window.windowScene?.screen.bounds ?? window.bounds
        window.bounds = CGRect(x: 0, y: 0, width: sides[0], height: sides[1])
        window.center = CGPoint(x: screen.midX, y: screen.midY)
        if sides[0] > screen.width { window.transform = CGAffineTransform(rotationAngle: .pi / 2) }
        if sides[0] < 680 { window.rootViewController?.traitOverrides.horizontalSizeClass = .compact }
    }
    #endif
}
