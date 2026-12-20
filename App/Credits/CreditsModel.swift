import Combine
import Foundation
import MidgarCore
import MidgarCredits
import MidgarCreditsUI
import Observation

/// The minutes a person can talk, for the screens: Settings shows them, the conversation decides from them whether to
/// tell the person they are running low, and the store sheet is built on its source. They are the minutes left in the
/// person's plan period (Midgar D67, the allowance mako lists under ``PsybeamPacks/planAllowanceID``) plus the wallet's
/// credits, one credit a minute. It is read at launch, when the app
/// comes to the foreground, after a realtime session settles and after a purchase, and it follows what
/// ``MidgarCredits/events()`` reports, so a purchase made in the store sheet reaches every screen without anyone
/// telling them. UIKit screens bind to ``balanceChanges``, which sends the minutes whenever they, the credits or the plan
/// changed.
///
/// The source is nil where the app reaches no Midgar service (a test host), and the balance then stays 0.
@MainActor @Observable
final class CreditsModel {
    /// A balance below this tells the person they are running low.
    nonisolated static let lowBalanceThreshold = 5

    @ObservationIgnored let source: (any MidgarCreditStoreSource)?
    @ObservationIgnored let balanceChanges = PassthroughSubject<Int, Never>()
    @ObservationIgnored private var reading: Task<Int?, Never>?

    /// The minutes the person can talk now: what is left of their plan period plus their credits.
    private(set) var balance = 0

    /// The wallet's credits alone, minutes that never expire.
    private(set) var credits = 0

    /// The person's plan period as mako last reported it, or nil without a plan.
    private(set) var plan: MidgarCreditsAllowance?

    var hasPlan: Bool {
        plan != nil
    }

    init(source: (any MidgarCreditStoreSource)?) {
        self.source = source
    }

    /// The model of the running app: the Midgar wallet, a fixed demo wallet in a DEBUG demo capture, or no wallet in a
    /// test host.
    static func live() -> CreditsModel {
        #if DEBUG
        if ProcessInfo.processInfo.environment["PSYBEAM_DEMO"] != nil {
            return CreditsModel(source: DemoCreditsSource())
        }
        #endif
        guard let wallet = PsybeamMidgar.shared.credits else {
            return CreditsModel(source: nil)
        }
        return CreditsModel(
            source: ObservedCreditsSource(wallet: wallet, purchaseFailed: ObservedCreditsSource.recordPurchaseFailure))
    }

    /// Reads the balance, then follows the wallet's events until the stream ends. Run it for the life of the app.
    func start() async {
        await refresh()
        await observe()
    }

    /// Drops the balance of an account that was deleted, so no screen shows credits the wallet no longer holds.
    func forget() {
        apply(MidgarCreditsBalance(credits: 0, updatedAt: .now))
    }

    /// Reads the balance from the wallet and returns it, or nil when there is no wallet or the read failed, which keeps
    /// the last balance known. A read that is already running is joined instead of repeated.
    @discardableResult
    func refresh() async -> Int? {
        if let reading {
            return await reading.value
        }
        guard source != nil else {
            return nil
        }
        let task = Task { await read() }
        reading = task
        let balance = await task.value
        reading = nil
        return balance
    }

    /// Reads the minutes after a purchase or restore on the plan paywall, and again after short waits while no plan is
    /// listed yet: a plan reaches mako through the ledger a moment after StoreKit hands it over.
    func refreshUntilPlanArrives(waits: [Duration] = [.zero, .seconds(2), .seconds(4), .seconds(8)]) async {
        for wait in waits {
            try? await Task.sleep(for: wait)
            await refresh()
            if hasPlan {
                return
            }
        }
    }

    func handle(_ event: MidgarCreditsEvent) async {
        switch event {
        case .balanceChanged(let changed):
            apply(changed)
        case .purchaseCredited:
            if let known = await source?.balance {
                apply(known)
            }
        }
    }

    private func read() async -> Int? {
        do {
            guard let read = try await source?.refresh() else {
                return nil
            }
            apply(read)
            return balance
        } catch {
            MidgarLog.notice("credits balance read failed: \(error)", category: .auth)
            return nil
        }
    }

    private func observe() async {
        guard let source else {
            return
        }
        for await event in await source.events() {
            await handle(event)
        }
    }

    private func apply(_ read: MidgarCreditsBalance) {
        let plan = read.allowances.first { $0.id == PsybeamPacks.planAllowanceID }
        let minutes = read.credits + (plan?.remaining ?? 0)
        let changed = minutes != balance || read.credits != credits || plan != self.plan
        credits = read.credits
        self.plan = plan
        guard changed else {
            return
        }
        balance = minutes
        balanceChanges.send(minutes)
    }
}
