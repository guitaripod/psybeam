#if DEBUG
import Foundation
import PsybeamCore

/// DEBUG-only launch environment that forces the pre-session notice states a
/// simulator cannot reach on its own: `PSYBEAM_FORCE_OFFLINE=1` reports no
/// connection, `PSYBEAM_FORCE_BALANCE=<n>` reports that many minutes and
/// `PSYBEAM_DEBUG_PRESS=traveler|local` presses that talk button once the
/// screen has appeared, for reaching the first-hold microphone prompt, and
/// `PSYBEAM_DEBUG_LOCATION_OFFER=1` shows the location offer that a finished
/// walkthrough turn would, which a simulator cannot complete.
/// `PSYBEAM_DEBUG_MODE=live|phrase` switches the conversation mode, and
/// `PSYBEAM_DEBUG_HOLDS=traveler:6,local:5` holds each button for that many
/// seconds in turn, eight seconds apart, for a hands-free check on a device
/// while speech plays near it. `PSYBEAM_DEBUG_PHRASE_PAIRS=en:es,en:fi` logs
/// each pair's Phrase mode readiness. `PSYBEAM_DEBUG_MIC_MODE=1` opens and
/// closes the Mic Mode input before the holds, without the panel.
struct LaunchOverrides {
    static let current = LaunchOverrides(environment: ProcessInfo.processInfo.environment)

    let offline: Bool
    let balance: Int?
    let press: Side?
    let locationOffer: Bool
    let mode: ConversationMode?
    let holds: [(Side, Double)]
    let phrasePairs: [LanguagePair]
    let micMode: Bool

    init(environment: [String: String]) {
        offline = environment["PSYBEAM_FORCE_OFFLINE"] == "1"
        balance = environment["PSYBEAM_FORCE_BALANCE"].flatMap(Int.init)
        locationOffer = environment["PSYBEAM_DEBUG_LOCATION_OFFER"] == "1"
        press = environment["PSYBEAM_DEBUG_PRESS"].flatMap(Side.init(rawValue:))
        micMode = environment["PSYBEAM_DEBUG_MIC_MODE"] == "1"
        mode = environment["PSYBEAM_DEBUG_MODE"].flatMap(ConversationMode.init(rawValue:))
        holds = (environment["PSYBEAM_DEBUG_HOLDS"] ?? "").split(separator: ",").compactMap { item in
            let parts = item.split(separator: ":")
            guard parts.count == 2, let side = Side(rawValue: String(parts[0])), let seconds = Double(parts[1]) else { return nil }
            return (side, seconds)
        }
        phrasePairs = (environment["PSYBEAM_DEBUG_PHRASE_PAIRS"] ?? "").split(separator: ",").compactMap { item in
            let parts = item.split(separator: ":")
            guard parts.count == 2 else { return nil }
            return LanguagePair(traveler: String(parts[0]), local: String(parts[1]))
        }
    }
}
#endif
