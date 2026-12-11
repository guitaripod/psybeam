import MidgarCommerce
import MidgarCommerceUI
import UIKit

/// Asks for a rating at the end of a good moment, through the shared Midgar review framework (`docs/review-moments.md` in
/// the monorepo).
///
/// Psybeam's moment is a conversation that has ended: once it has gone quiet, its turns are weighed (`ConversationTally`),
/// and a conversation of several exchanges is the peak. A conversation is never interrupted: the ask waits for the quiet,
/// and a hold on a talk button drops an ask still waiting for its beat.
@MainActor
enum ReviewPrompt {
    nonisolated static let policy: MidgarReviewPolicy = {
        let storage = MidgarReviewFileStorage(appID: PsybeamMidgar.appID)
        LegacyReviewState.migrate(from: .standard, into: storage)
        return MidgarReviewPolicy(storage: storage)
    }()

    private static let prompter = MidgarReviewPrompter(policy: policy)

    /// Counts this launch and every return to the app as visits. Call it once at launch.
    static func start() {
        prompter.start()
    }

    /// Reports a purchase that failed, which holds the prompt back for a week.
    nonisolated static func notePurchaseFailure() {
        policy.notePurchaseFailure()
    }

    /// Reports a moment as its episode ends, from the screen it ended on.
    static func note(_ moment: MidgarReviewMoment?, from anchor: UIViewController?) {
        guard let moment else { return }
        prompter.note(moment, from: anchor)
    }

    /// A hold began on a talk button: an ask still waiting for its beat must not cover the buttons.
    static func holdBegan() {
        prompter.cancelPending()
    }
}
