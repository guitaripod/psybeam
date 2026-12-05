import Foundation
import PsybeamCore

/// Raw values align with `UIUserInterfaceStyle` (unspecified/light/dark) so a
/// stored mode maps straight onto a window override.
nonisolated enum AppearanceMode: Int, CaseIterable {
    case system = 0
    case light = 1
    case dark = 2
}

nonisolated enum AppSettings {
    private static var defaults: UserDefaults { .standard }

    private enum Key {
        static let travelerLanguage = "psybeam.travelerLanguage"
        static let localLanguage = "psybeam.localLanguage"
        static let autoDetectLocation = "psybeam.autoDetectLocation"
        static let locationOffered = "psybeam.locationOffered"
        static let keepScreenBright = "psybeam.keepScreenBright"
        static let turnChime = "psybeam.turnChime"
        static let appearance = "psybeam.appearance"
        static let aiConsentGranted = "psybeam.aiConsentGranted"
        static let pendingSessionId = "psybeam.pendingSessionId"
        static let pendingReservedMinutes = "psybeam.pendingReservedMinutes"
        static let pendingSessions = "psybeam.pendingSessions"
        static let talkCarrySeconds = "psybeam.talkCarrySeconds"
        static let conversationMode = "psybeam.conversationMode"
        static let completedTurns = "psybeam.completedTurns"
        static let firstRunStage = "psybeam.firstRunStage"
    }

    /// Progress through the destination picker and the try-it-yourself coach.
    /// Unset on a fresh install and on updates from before the walkthrough.
    static var firstRunStage: FirstRunStage {
        get { FirstRunStage.resolve(stored: defaults.string(forKey: Key.firstRunStage), completedTurns: completedTurns) }
        set { defaults.set(newValue.rawValue, forKey: Key.firstRunStage) }
    }

    /// Translation turns that actually produced text. The rating prompt waits for the second.
    static var completedTurns: Int {
        get { defaults.integer(forKey: Key.completedTurns) }
        set { defaults.set(newValue, forKey: Key.completedTurns) }
    }

    /// Realtime sessions mako opened that have not been settled yet, oldest first. A session is added when mako opens
    /// it and removed once mako has settled it, so whatever is left at launch belongs to a run that ended mid-call. The
    /// single id builds before 1.3.0 kept is read as part of the list.
    static var pendingSessions: [String] {
        var sessions = defaults.stringArray(forKey: Key.pendingSessions) ?? []
        if let legacy = defaults.string(forKey: Key.pendingSessionId), !sessions.contains(legacy) {
            sessions.insert(legacy, at: 0)
        }
        return sessions
    }

    static func rememberPendingSession(_ sessionId: String) {
        var sessions = pendingSessions
        guard !sessions.contains(sessionId) else { return }
        sessions.append(sessionId)
        defaults.set(Array(sessions.suffix(32)), forKey: Key.pendingSessions)
    }

    static func forgetPendingSession(_ sessionId: String) {
        defaults.set(pendingSessions.filter { $0 != sessionId }, forKey: Key.pendingSessions)
        if defaults.string(forKey: Key.pendingSessionId) == sessionId {
            defaults.removeObject(forKey: Key.pendingSessionId)
            defaults.removeObject(forKey: Key.pendingReservedMinutes)
        }
    }

    /// Clears every unsettled session, for an account that was deleted.
    static func forgetAllPendingSessions() {
        defaults.removeObject(forKey: Key.pendingSessions)
        defaults.removeObject(forKey: Key.pendingSessionId)
        defaults.removeObject(forKey: Key.pendingReservedMinutes)
    }

    /// Seconds talked that mako has not yet charged as a whole minute (D56), as mako last reported them.
    static var talkCarrySeconds: Int {
        get { defaults.integer(forKey: Key.talkCarrySeconds) }
        set { defaults.set(newValue, forKey: Key.talkCarrySeconds) }
    }

    /// Live voice through the cloud, or free on-device Phrase mode (D56).
    static var conversationMode: ConversationMode {
        get { defaults.string(forKey: Key.conversationMode).flatMap(ConversationMode.init(rawValue:)) ?? .live }
        set { defaults.set(newValue.rawValue, forKey: Key.conversationMode) }
    }

    static var appearance: AppearanceMode {
        get { AppearanceMode(rawValue: defaults.integer(forKey: Key.appearance)) ?? .system }
        set { defaults.set(newValue.rawValue, forKey: Key.appearance) }
    }

    /// Pre-audio consent to cloud third-party-AI translation (App Review 5.1.2(i)).
    /// Defaults to false — no audio reaches OpenAI until this is granted.
    static var aiConsentGranted: Bool {
        get { defaults.bool(forKey: Key.aiConsentGranted) }
        set { defaults.set(newValue, forKey: Key.aiConsentGranted) }
    }

    static var travelerLanguage: String {
        get { defaults.string(forKey: Key.travelerLanguage) ?? (Locale.current.language.languageCode?.identifier ?? "en") }
        set { defaults.set(newValue, forKey: Key.travelerLanguage) }
    }

    /// Never the traveler's own language: a missing or colliding value, such as
    /// the en↔en pair an at-home GPS fix stored before 1.1.1, reads as the
    /// default destination for the traveler's language.
    static var localLanguage: String {
        get { LanguagePair.local(stored: defaults.string(forKey: Key.localLanguage), traveler: travelerLanguage) }
        set { defaults.set(newValue, forKey: Key.localLanguage) }
    }

    static var autoDetectLocation: Bool {
        get { (defaults.object(forKey: Key.autoDetectLocation) as? Bool) ?? true }
        set { defaults.set(newValue, forKey: Key.autoDetectLocation) }
    }

    /// Whether the one-time offer to suggest their language by location has
    /// been shown, whatever the answer.
    static var locationOffered: Bool {
        get { defaults.bool(forKey: Key.locationOffered) }
        set { defaults.set(newValue, forKey: Key.locationOffered) }
    }

    static var keepScreenBright: Bool {
        get { (defaults.object(forKey: Key.keepScreenBright) as? Bool) ?? true }
        set { defaults.set(newValue, forKey: Key.keepScreenBright) }
    }

    static var turnChime: Bool {
        get { (defaults.object(forKey: Key.turnChime) as? Bool) ?? true }
        set { defaults.set(newValue, forKey: Key.turnChime) }
    }
}
