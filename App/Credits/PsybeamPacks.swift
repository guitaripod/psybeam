import Foundation
import MidgarCommerce
import MidgarCredits

/// One plan Psybeam sells (Midgar D67): an auto-renewable subscription that includes talk minutes for every period it is
/// paid for. mako grants them from `apps.realtime_plan_minutes`, keyed by the same product id, so `minutes` here is what
/// the screens promise and mako's row is what is granted; the two change together.
nonisolated struct PsybeamPlan: Sendable, Equatable {
    let productID: String
    let minutes: Int
}

/// What Psybeam sells, in one place: the store configuration, the credits configuration and the tests all read this
/// table. The packs are mako's catalog for the `psybeam` tenant, and mako requires each product id to be its
/// `rc_product_prefix` (`com.guitaripod.psybeam.credits.`) plus the pack id. Prices are StoreKit's, from the App Store
/// records and `Products.storekit`. Changing an id, an amount or a price is the founder's decision.
nonisolated enum PsybeamPacks {
    static let small = MidgarCreditsPack(id: "small", productID: "com.guitaripod.psybeam.credits.small", credits: 45)
    static let medium = MidgarCreditsPack(id: "medium", productID: "com.guitaripod.psybeam.credits.medium", credits: 120)
    static let large = MidgarCreditsPack(id: "large", productID: "com.guitaripod.psybeam.credits.large", credits: 300)

    /// Every pack a transaction can carry. Medium and Large are no longer offered (D67): the plans sell their minutes
    /// for less, and they stay here so a purchase of one still in flight is finished and reaches the ledger, which
    /// credits it.
    static let all = [small, medium, large]

    /// The packs the store shows: one pack of minutes that never expire, beside the plans.
    static let offered = [small]

    static let productIDs = all.map(\.productID)

    static let week = PsybeamPlan(productID: "com.guitaripod.psybeam.plan.week", minutes: 120)
    static let month = PsybeamPlan(productID: "com.guitaripod.psybeam.plan.month", minutes: 400)

    /// The plans in the order the paywall shows them, the week first: a trip is what most people buy for.
    static let plans = [week, month]

    static let planProductIDs = plans.map(\.productID)

    /// The entitlement both plans grant, as the registry names it.
    static let planEntitlement = "plan"

    /// The id mako lists a plan's minutes under among the balance's allowances.
    static let planAllowanceID = "realtime.translate"

    /// The store sells the plans and every pack; only the plans grant an entitlement.
    static func storeConfiguration(directory: URL? = nil) -> MidgarStoreConfiguration {
        MidgarStoreConfiguration(
            appID: PsybeamMidgar.appID,
            productIDs: planProductIDs + productIDs,
            entitlementsByProduct: Dictionary(uniqueKeysWithValues: planProductIDs.map { ($0, planEntitlement) }),
            mode: .purchases,
            directory: directory
        )
    }

    /// The wallet's packs: only the offered ones, so the pack store shows nothing that is off sale. `isProductionLaunch`
    /// decides whether the Apple Ads attribution is reported: only the shipped app does, never a debug build, a test
    /// host or a demo capture.
    static func creditsConfiguration(
        directory: URL? = nil,
        attributionTokenProvider: any MidgarAdAttributionTokenProviding = MidgarAdServicesTokenProvider(),
        isProductionLaunch: @escaping @Sendable () -> Bool = { PsybeamMidgar.isProductionLaunch }
    ) -> MidgarCreditsConfiguration {
        MidgarCreditsConfiguration(
            packs: offered,
            directory: directory,
            attributionTokenProvider: attributionTokenProvider,
            isProductionLaunch: isProductionLaunch
        )
    }
}
