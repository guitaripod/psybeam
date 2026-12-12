import UIKit

/// The keys the conversation answers itself. Escape's own handler lives on
/// `AppDelegate`, because a sheet in front leaves this screen out of the
/// responder chain; this is what that handler calls once nothing is in front.
extension ConversationViewController {
    /// Ends a hold a keyboard started but whose key-up never came, through the
    /// same path a lifted thumb takes, so the turn settles like any other.
    @objc func cancelHeldTurn() {
        guard let speaker = heldSide else { return }
        pressEnded(speaker)
    }
}

