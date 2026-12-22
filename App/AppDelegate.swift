import UIKit
import MidgarCore
import MidgarStage
import MidgarUI

enum OrientationCoordinator {
    static let mask: UIInterfaceOrientationMask = .allButUpsideDown
}

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        OrientationCoordinator.mask
    }

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        PsybeamMidgar.configureLogging()
        Task.detached(priority: .utility) { _ = DatabaseManager.shared }
        MidgarTheme.install(.psybeam)
        PsybeamMidgar.shared.start()
        MidgarHeroRenderer.prepare()
        ReviewPrompt.start()
        #if DEBUG
        MidgarFrameWatch.shared.startIfRequested()
        #endif
        MidgarLog.info("app launched", category: .app)
        return true
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(
            name: "Default Configuration",
            sessionRole: connectingSceneSession.role
        )
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}
