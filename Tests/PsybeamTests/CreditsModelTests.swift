import Combine
import Foundation
import MidgarCredits
import Testing
@testable import Psybeam

/// The balance model, which needs neither StoreKit nor the gateway.
@MainActor
@Suite(.serialized)
struct CreditsModelTests {
    @Test func theBalanceIsReadAtStartAndFollowsTheWalletsEvents() async {
        let wallet = ScriptedWallet(credits: 3)
        let model = CreditsModel(source: wallet)
        let following = Task { await model.start() }
        #expect(await eventually { model.balance == 3 })

        await wallet.emit(.balanceChanged(MidgarCreditsBalance(credits: 23, updatedAt: Date())))
        #expect(await eventually { model.balance == 23 })

        await wallet.set(credits: 43)
        await wallet.emit(.purchaseCredited(packID: "medium", creditsAdded: 20))
        #expect(await eventually { model.balance == 43 })
        following.cancel()
    }

    @Test func aFailedReadKeepsTheLastBalanceAndReturnsNil() async {
        let wallet = ScriptedWallet(credits: 12)
        let model = CreditsModel(source: wallet)
        #expect(await model.refresh() == 12)

        await wallet.set(credits: 99, failing: true)
        let failed = await model.refresh()

        #expect(failed == nil)
        #expect(model.balance == 12)
    }

    @Test func aReadThatIsAlreadyRunningIsJoinedNotRepeated() async {
        let wallet = ScriptedWallet(credits: 8)
        let model = CreditsModel(source: wallet)

        async let first = model.refresh()
        async let second = model.refresh()
        let balances = await [first, second]

        #expect(balances == [8, 8])
        #expect(await wallet.reads == 1)
        #expect(await model.refresh() == 8)
        #expect(await wallet.reads == 2)
    }

    @Test func theChangesPublisherSendsOnlyWhenTheBalanceChanged() async {
        let wallet = ScriptedWallet(credits: 6)
        let model = CreditsModel(source: wallet)
        var seen: [Int] = []
        let subscription = model.balanceChanges.sink { seen.append($0) }

        await model.refresh()
        await model.refresh()
        await wallet.set(credits: 2)
        await model.refresh()
        model.forget()

        #expect(seen == [6, 2, 0])
        subscription.cancel()
    }

    @Test func aPlansMinutesAddToTheCreditsAndOtherAllowancesDoNot() async {
        let wallet = ScriptedWallet(credits: 4)
        let renews = Date(timeIntervalSince1970: 1_800_600_000)
        await wallet.set(allowances: [
            MidgarCreditsAllowance(id: "reading.v2", remaining: 50, limit: 50, resetsAt: nil),
            MidgarCreditsAllowance(id: PsybeamPacks.planAllowanceID, remaining: 117, limit: 120, resetsAt: renews),
        ])
        let model = CreditsModel(source: wallet)

        #expect(await model.refresh() == 121)
        #expect(model.balance == 121)
        #expect(model.credits == 4)
        #expect(model.hasPlan)
        #expect(model.plan?.limit == 120)
        #expect(model.plan?.resetsAt == renews)
    }

    @Test func aPlanThatEndsLeavesTheCreditsAndTellsTheScreens() async {
        let wallet = ScriptedWallet(credits: 10)
        await wallet.set(allowances: [MidgarCreditsAllowance(id: PsybeamPacks.planAllowanceID, remaining: 0, limit: 400, resetsAt: nil)])
        let model = CreditsModel(source: wallet)
        var seen: [Int] = []
        let subscription = model.balanceChanges.sink { seen.append($0) }

        await model.refresh()
        #expect(model.hasPlan)
        await wallet.set(allowances: [])
        await model.refresh()

        #expect(!model.hasPlan)
        #expect(model.balance == 10)
        #expect(seen == [10, 10])
        subscription.cancel()
    }

    @Test func theLowBalanceThresholdStaysFive() {
        #expect(CreditsModel.lowBalanceThreshold == 5)
    }

    @Test func aDeletedAccountsBalanceIsForgotten() async {
        let model = CreditsModel(source: ScriptedWallet(credits: 30))
        await model.refresh()

        model.forget()

        #expect(model.balance == 0)
    }

    @Test func aModelWithoutAWalletStaysAtZeroAndReadsNothing() async {
        let model = CreditsModel(source: nil)

        let read = await model.refresh()

        #expect(read == nil)
        #expect(model.balance == 0)
        #expect(model.source == nil)
    }
}
