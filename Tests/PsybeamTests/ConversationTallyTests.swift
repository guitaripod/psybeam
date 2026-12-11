import MidgarCommerce
import PsybeamCore
import Testing
@testable import Psybeam

struct ConversationTallyTests {
    private func tally(traveler: Int, local: Int) -> ConversationTally {
        var tally = ConversationTally()
        for _ in 0..<traveler { tally.count(.traveler) }
        for _ in 0..<local { tally.count(.local) }
        return tally
    }

    @Test func aQuietScreenWithNoTurnsCarriesNothing() {
        #expect(ConversationTally().moment == nil)
    }

    @Test func turnsFromOneSideOnlyAddToTheMomentum() {
        #expect(tally(traveler: 4, local: 0).moment == .minor(.completion))
        #expect(tally(traveler: 0, local: 1).moment == .minor(.completion))
    }

    @Test func oneOrTwoExchangesAreAGoodMoment() {
        #expect(tally(traveler: 1, local: 1).moment == .good(.completion))
        #expect(tally(traveler: 5, local: 2).moment == .good(.completion))
    }

    @Test func severalExchangesAreThePeak() {
        #expect(tally(traveler: 3, local: 3).moment == .peak(.completion))
        #expect(tally(traveler: 3, local: 7).moment == .peak(.completion))
        #expect(tally(traveler: 3, local: 7).exchanges == 3)
    }
}
