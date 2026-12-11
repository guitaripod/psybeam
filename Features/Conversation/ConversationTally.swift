import MidgarCommerce
import PsybeamCore

/// The finished turns of one conversation, as the rating prompt weighs it once the conversation has gone quiet. An exchange
/// is a turn each way: several of them make the peak, one or two a good moment, and turns from one side only add to the
/// momentum.
nonisolated struct ConversationTally: Equatable {
    static let severalExchanges = 3

    private(set) var turns: [Side: Int] = [:]

    mutating func count(_ speaker: Side) {
        turns[speaker, default: 0] += 1
    }

    var exchanges: Int {
        Side.allCases.map { turns[$0] ?? 0 }.min() ?? 0
    }

    var moment: MidgarReviewMoment? {
        guard !turns.isEmpty else { return nil }
        if exchanges >= Self.severalExchanges { return .peak(.completion) }
        return exchanges > 0 ? .good(.completion) : .minor(.completion)
    }
}
