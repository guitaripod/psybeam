/// How a conversation is translated (Midgar D56). Live voice streams speech to the cloud model, which answers in the
/// speaker's own voice as they talk and is paid by the minute. Phrase mode runs on the iPhone: it hears the whole
/// phrase, translates it with Apple's models and reads it out in the system voice, offline and free.
public enum ConversationMode: String, Sendable, CaseIterable {
    case live
    case phrase

    /// Whether a turn in this mode spends paid minutes.
    public var spendsMinutes: Bool { self == .live }

    /// Whether this mode sends speech off the device, which needs the cloud AI consent first (App Review 5.1.2(i)).
    public var needsCloudConsent: Bool { self == .live }

    /// Whether the connection and minutes notices apply: Phrase mode needs neither.
    public var showsSessionNotice: Bool { self == .live }
}
