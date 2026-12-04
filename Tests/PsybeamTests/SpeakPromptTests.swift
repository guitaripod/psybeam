import Testing

@testable import Psybeam

@MainActor
struct SpeakPromptTests {
    @Test func everyNordicSpeakerIsPromptedInTheirOwnLanguage() {
        #expect(ConversationViewController.speakPrompt(for: "sv-SE") == "Tala nu")
        #expect(ConversationViewController.speakPrompt(for: "da-DK") == "Tal nu")
        #expect(ConversationViewController.speakPrompt(for: "nb-NO") == "Snakk nå")
        #expect(ConversationViewController.speakPrompt(for: "no") == "Snakk nå")
        #expect(ConversationViewController.speakPrompt(for: "nn-NO") == "Snakk no")
        #expect(ConversationViewController.speakPrompt(for: "fi-FI") == "Puhu nyt")
        #expect(ConversationViewController.speakPrompt(for: "is-IS") == "Talaðu núna")
    }
}
