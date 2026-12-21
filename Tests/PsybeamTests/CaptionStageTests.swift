import PsybeamCore
import Testing
import UIKit
@testable import Psybeam

/// What the caption area shows as turns open, stream, end empty and come late.
@MainActor
@Suite(.serialized)
struct CaptionStageTests {
    private struct NoSessions: TranslationProviding {
        func requestSession(pair: LanguagePair, direction: Side) async throws -> SessionToken { throw CancellationError() }
        func reportUsage(sessionId: String, secondsUsed: Int, connectedSeconds: Int) async {}
    }

    private func shown() throws -> (ConversationViewController, UIWindow) {
        let viewModel = ConversationViewModel(
            travelerCall: RealtimeCallService(translationProvider: NoSessions()),
            localCall: RealtimeCallService(translationProvider: NoSessions()))
        let conversation = ConversationViewController(viewModel: viewModel, credits: CreditsModel(source: nil))
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = conversation
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        return (conversation, window)
    }

    private func open(_ screen: ConversationViewController, _ speaker: Side) {
        screen.beginHold(speaker)
        screen.handleText("", speaker: speaker)
        screen.showSource("")
    }

    private func speak(_ screen: ConversationViewController, _ speaker: Side, said: String, read: String) {
        open(screen, speaker)
        screen.showSource(said)
        screen.handleText(read, speaker: speaker)
        screen.endHold()
        screen.onTurnFinished(speaker)
    }

    @Test("The invitation faces its speaker and the translation its listener")
    func facing() throws {
        let (screen, window) = try shown()
        open(screen, .local)
        #expect(screen.promptLabel.transform == ConversationViewController.facing(.local))
        #expect(screen.captionHero == .prompt)
        screen.handleText("Bonjour", speaker: .traveler)
        #expect(screen.translatedLabel.transform == ConversationViewController.facing(.local))
        #expect(screen.promptLabel.alpha == 0)
        #expect(screen.captionHero == .translation)
        window.isHidden = true
    }

    @Test("A hold with nothing said brings the last turn back whole")
    func emptyHold() throws {
        let (screen, window) = try shown()
        speak(screen, .traveler, said: "Hello", read: "Bonjour")
        open(screen, .local)
        #expect(screen.sourceLabel.text == "")
        screen.endHold()
        #expect(screen.translatedLabel.text == "Bonjour")
        #expect(screen.sourceLabel.text == "Hello")
        #expect(screen.translatedLabel.alpha == 1)
        #expect(screen.promptLabel.alpha == 0)
        #expect(screen.pendingTurns.isEmpty)
        window.isHidden = true
    }

    @Test("Words that come after the button is let go are waited for")
    func lateWords() throws {
        let (screen, window) = try shown()
        open(screen, .traveler)
        screen.showSource("Hello")
        screen.endHold()
        #expect(screen.captionHero == .prompt)
        #expect(screen.awaitedWords != nil)
        screen.handleText("Bonjour", speaker: .traveler)
        #expect(screen.awaitedWords == nil)
        #expect(screen.sourceLabel.text == "Hello")
        screen.onTurnFinished(.traveler)
        #expect(screen.turns == [ConversationTurn(speaker: .traveler, said: "Hello", read: "Bonjour")])
        window.isHidden = true
    }

    @Test("A turn that finishes under the next hold keeps its own words")
    func overlappingTurns() throws {
        let (screen, window) = try shown()
        open(screen, .traveler)
        screen.showSource("Hello")
        screen.handleText("Bonjour", speaker: .traveler)
        screen.endHold()
        open(screen, .local)
        screen.onTurnFinished(.traveler)
        #expect(screen.turns == [ConversationTurn(speaker: .traveler, said: "Hello", read: "Bonjour")])
        window.isHidden = true
    }

    @Test("A long translation stays between the top bar and the talk buttons")
    func longTranslation() throws {
        let (screen, window) = try shown()
        let read = String(repeating: "Le dernier train part dans dix minutes. ", count: 9)
        speak(screen, .traveler, said: String(repeating: "The last train leaves in ten minutes. ", count: 9), read: read)
        screen.convoRoot.layoutIfNeeded()
        #expect(screen.statusLabel.frame.minY >= screen.gearGlass.frame.maxY)
        #expect(screen.sourceLabel.frame.maxY <= screen.cloudBadge.frame.minY)
        #expect(screen.translatedLabel.bounds.height >= screen.translatedLabel.intrinsicContentSize.height - 1)
        let size = screen.translatedLabel.font.pointSize
        open(screen, .local)
        screen.endHold()
        #expect(screen.translatedLabel.font.pointSize == size)
        window.isHidden = true
    }

    @Test("Refreshing the idle screen leaves its caption alone")
    func restingIsStable() throws {
        let (screen, window) = try shown()
        let caption = screen.restingCaption
        #expect(caption != nil)
        screen.refreshResting()
        #expect(screen.restingCaption === caption)
        window.isHidden = true
    }
}
