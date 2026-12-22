import MidgarCommerce
import MidgarCommerceUI
import MidgarCore
import MidgarCreditsUI
import MidgarUI
import SwiftUI
import UIKit

/// What Psybeam sells, in one sheet (Midgar D67): the plans first, on MidgarKit's plan paywall with its legal footer and
/// the week chosen, and the pack of minutes that never expire one tap away. Someone who already holds a plan opens on
/// the pack, which tops the plan up. `shortfall` is how many more minutes an action needs, or nil when the person opened
/// the store themselves or the failing call did not say, and `placement` where it was opened from, which it counts itself
/// as shown with.
struct CreditStoreSheet: View {
    let store: MidgarStore?
    let source: any MidgarCreditStoreSource
    let opensOnPack: Bool
    let placement: MidgarSignal.Placement
    var shortfall: Int?
    let purchased: @MainActor () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var showsPack = false

    var body: some View {
        NavigationStack {
            Group {
                if opensOnPack || store == nil {
                    pack
                } else if let store {
                    MidgarPlanPaywall(configuration: Self.configuration, store: store, placement: placement) { event in
                        guard event.isSuccess else { return }
                        purchased()
                        dismiss()
                    }
                }
            }
            .navigationDestination(isPresented: $showsPack) { pack }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Close")) { dismiss() }
                }
                if !opensOnPack, store != nil {
                    ToolbarItem(placement: .primaryAction) {
                        Button(String(localized: "Minute Pack")) { showsPack = true }
                    }
                }
            }
        }
    }

    private var pack: some View {
        MidgarCreditStoreView(
            credits: source,
            shortfall: shortfall,
            allowanceTitles: [PsybeamPacks.planAllowanceID: String(localized: "Plan minutes")],
            allowancesTitle: String(localized: "Your plan"),
            unit: .minutes,
            stage: CreditStoreStage.stage,
            placement: placement
        )
        .navigationTitle(String(localized: "Minutes"))
        .navigationBarTitleDisplayMode(.inline)
    }

    /// The plan paywall: the week first, because a trip is what most people buy for, and the month for someone who
    /// travels often or lives abroad. Every number on it is the plan table's. The pitch is a headline and two benefits,
    /// so both plans stay above the fold on an iPhone.
    static var configuration: MidgarPlanPaywallConfiguration {
        MidgarPlanPaywallConfiguration(
            productIDs: PsybeamPacks.planProductIDs,
            links: MidgarPaywallLinks(termsOfUse: Links.termsOfUse, privacyPolicy: Links.privacyPolicy),
            hero: MidgarPaywallHero(
                title: String(localized: "Talk with anyone"),
                artwork: .stage(CreditStoreStage.stage),
                features: [
                    MidgarPaywallFeature(
                        symbol: "waveform", title: String(localized: "Live voice translation"),
                        detail: String(localized: "You speak, they hear you in their language")),
                    MidgarPaywallFeature(
                        symbol: "clock.arrow.circlepath", title: String(localized: "Minutes that refill"),
                        detail: String(localized: "\(PsybeamPacks.week.minutes) a week for a trip, or \(PsybeamPacks.month.minutes) a month")),
                ]),
            featuredProductID: PsybeamPacks.week.productID,
            accent: MidgarColor(lightHex: 0x5B4BE0, darkHex: 0x7C5CFF),
            promisesTrialReminder: false,
            planNames: [
                PsybeamPacks.week.productID: String(localized: "Week · \(PsybeamPacks.week.minutes) minutes"),
                PsybeamPacks.month.productID: String(localized: "Month · \(PsybeamPacks.month.minutes) minutes"),
            ],
            offersCodeRedemption: true)
    }
}

extension CreditStoreSheet {
    /// The sheet as UIKit presents it: a hosting controller that opens at large height for the plans and at medium
    /// height for the pack, which grows to large. Without a store (a demo capture) it opens on the pack. Nil where the
    /// app has no wallet (a test host).
    /// `configuresSheet` is false where the caller presents it full screen, since asking a hosting controller for its
    /// sheet controller fixes it to a page sheet for good. `onCoverChange` says whether the sheet hides the screen under it.
    static func makeController(
        credits: CreditsModel, placement: MidgarSignal.Placement, shortfall: Int? = nil, configuresSheet: Bool = true,
        onCoverChange: ((Bool) -> Void)? = nil
    ) -> UIViewController? {
        guard let source = credits.source else {
            return nil
        }
        let store = PsybeamMidgar.shared.store
        let opensOnPack = credits.hasPlan || store == nil
        let sheet = CreditStoreSheet(
            store: store, source: source, opensOnPack: opensOnPack, placement: placement, shortfall: shortfall,
            purchased: { Task { await credits.refreshUntilPlanArrives() } })
        let host = CreditStoreHost(rootView: sheet)
        host.onCoverChange = onCoverChange
        if configuresSheet, let controller = host.sheetPresentationController {
            controller.detents = opensOnPack ? [.medium(), .large()] : [.large()]
            controller.prefersGrabberVisible = true
        }
        return host
    }
}

/// The store's hosting controller, which says whether it hides the screen under it: no longer as soon as it starts to
/// leave, and again if a swipe down is let go halfway.
final class CreditStoreHost: UIHostingController<CreditStoreSheet> {
    var onCoverChange: ((Bool) -> Void)?

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        onCoverChange?(true)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isBeingDismissed { onCoverChange?(false) }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard isBeingDismissed || presentingViewController == nil else { return }
        onCoverChange?(false)
    }
}
