import Foundation
import MidgarCommerce
import MidgarCore
import MidgarCredits
import StoreKitTest
import SwiftUI
import Testing
import UIKit
@testable import Psybeam

extension GatewayBacked {
    /// Psybeam's store sheet as someone sees it, on a real StoreKit with the app's own configuration: the plan paywall
    /// with both plans priced, and the minute pack behind it. With `MIDGAR_SNAPSHOT_DIR` in the test runner's environment
    /// (`TEST_RUNNER_MIDGAR_SNAPSHOT_DIR` on the xcodebuild line) every page is written there as a PNG, which is how the
    /// plans' App Review screenshot is made.
    @MainActor
    @Suite(.timeLimit(.minutes(3)))
    struct StoreSheetShots {
        private static let configurationURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Products.storekit")

        @Test(arguments: [UIUserInterfaceStyle.light, .dark])
        func thePaywallSellsBothPlansAtTheirPrices(style: UIUserInterfaceStyle) async throws {
            let stage = try Stage(configurationURL: Self.configurationURL)
            let plans = try await stage.store.products().filter { PsybeamPacks.planProductIDs.contains($0.id) }

            #expect(Dictionary(uniqueKeysWithValues: plans.map { ($0.id, $0.displayPrice) }) == [
                PsybeamPacks.week.productID: "$9.99", PsybeamPacks.month.productID: "$29.99",
            ])
            try await stage.show(opensOnPack: false, style: style, named: "plans-\(Stage.name(of: style))")
            await stage.stop()
        }

        @Test func thePackOpensForSomeoneWhoHoldsAPlan() async throws {
            let stage = try Stage(configurationURL: Self.configurationURL)
            let offers = try await stage.credits.offers()

            #expect(offers.map(\.product.displayPrice) == ["$4.99"])
            try await stage.show(opensOnPack: true, style: .light, named: "pack-light")
            await stage.stop()
        }
    }
}

/// One StoreKit session, store and wallet for a capture, and the window the sheet is shown in.
@MainActor
private struct Stage {
    let store: MidgarStore
    let credits: MidgarCredits
    let session: SKTestSession
    let directory: URL

    init(configurationURL: URL) throws {
        session = try SKTestSession(contentsOf: configurationURL)
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
        GatewayStub.reset()
        GatewayStub.setBalance(4)
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("psybeam-shots-" + UUID().uuidString, isDirectory: true)
        let configuration = GatewayStub.httpConfiguration()
        let identity = StubIdentity()
        store = MidgarStore(
            configuration: PsybeamPacks.storeConfiguration(directory: directory),
            identity: identity,
            http: MidgarHTTPClient(configuration: configuration))
        credits = MidgarCredits(
            configuration: PsybeamPacks.creditsConfiguration(directory: directory),
            http: configuration,
            identity: identity,
            purchasing: store)
    }

    /// Shows the sheet full screen in its own window, as the store presents it, and writes what the window draws once
    /// the products have loaded and the stage has settled.
    func show(opensOnPack: Bool, style: UIUserInterfaceStyle, named name: String) async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.overrideUserInterfaceStyle = style
        window.rootViewController = UIHostingController(rootView: CreditStoreSheet(
            store: store, source: credits, opensOnPack: opensOnPack, placement: .entry, purchased: {}))
        window.makeKeyAndVisible()
        try await Task.sleep(for: .seconds(4))
        window.rootViewController?.view.layoutIfNeeded()
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        window.isHidden = true
        try Self.write(try #require(image.pngData()), named: name)
    }

    func stop() async {
        await credits.stop()
        await store.stop()
        session.clearTransactions()
        try? FileManager.default.removeItem(at: directory)
    }

    static func name(of style: UIUserInterfaceStyle) -> String {
        style == .dark ? "dark" : "light"
    }

    /// Writes the capture into `MIDGAR_SNAPSHOT_DIR`, or nowhere when the run did not ask for captures.
    private static func write(_ png: Data, named name: String) throws {
        guard let folder = ProcessInfo.processInfo.environment["MIDGAR_SNAPSHOT_DIR"], !folder.isEmpty else { return }
        let url = URL(fileURLWithPath: folder, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try png.write(to: url.appendingPathComponent(name + ".png"))
    }
}
