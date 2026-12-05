import Combine
import Foundation
import PsybeamCore

@MainActor
final class ConversationViewModel {
    let travelerLeg: TranslationLeg
    let localLeg: TranslationLeg

    let languagePublisher = PassthroughSubject<LanguagePair, Never>()
    let activeSidePublisher = PassthroughSubject<Side?, Never>()
    let amplitudePublisher = PassthroughSubject<Float, Never>()
    let modePublisher = PassthroughSubject<ConversationMode, Never>()

    private(set) var pair: LanguagePair
    private var languageLocked = false
    private var activeSide: Side?
    private var cancellables = Set<AnyCancellable>()

    private var warmUpArmed = false
    private var warmedUp = false
    private var languageResolved = false
    private var warmUpFallback: Task<Void, Never>?

    init(
        travelerCall: any RealtimeCallProviding,
        localCall: any RealtimeCallProviding,
        travelerPhrase: (any RealtimeCallProviding)? = nil,
        localPhrase: (any RealtimeCallProviding)? = nil
    ) {
        let pair = LanguagePair(traveler: AppSettings.travelerLanguage, local: AppSettings.localLanguage)
        self.pair = pair
        let mode = AppSettings.conversationMode
        self.travelerLeg = TranslationLeg(call: travelerCall, phraseCall: travelerPhrase, speaker: .traveler, pair: pair, mode: mode)
        self.localLeg = TranslationLeg(call: localCall, phraseCall: localPhrase, speaker: .local, pair: pair, mode: mode)
        wireAmplitude()
        wireTurnTaking()
    }

    var mode: ConversationMode { travelerLeg.mode }

    /// Whether this iPhone can run Phrase mode at all.
    var offersPhraseMode: Bool { PhraseSupport.isAvailable }

    func setMode(_ next: ConversationMode) {
        let next = offersPhraseMode ? next : .live
        guard next != mode else { return }
        AppSettings.conversationMode = next
        travelerLeg.setMode(next)
        localLeg.setMode(next)
        activeSide = nil
        activeSidePublisher.send(nil)
        modePublisher.send(next)
        if warmedUp { travelerLeg.warmUp() }
    }

    /// A touch anywhere on the screen means someone is about to talk: the leg most likely needed next connects if it
    /// hung up while idle.
    func nudge() {
        guard warmedUp else { return }
        travelerLeg.warmUp()
    }

    func start() {
        languagePublisher.send(pair)
    }

    /// Warm-connect your leg so the first hold-to-talk is instant; theirs connects once your turn ends, when their
    /// answer is coming (Midgar D56: an open connection is billed whether anyone talks). When GPS
    /// auto-detect is on, the local language is about to change from the stored
    /// value to the detected one; connecting now would mint a session in the
    /// wrong language and tear it straight down on the GPS result — wasting a
    /// mint and (before the server reservation sweep) leaking the up-front
    /// charge. So the first warm-up waits for the first GPS resolution, or a
    /// short fallback when no location ever arrives (denied/restricted/no fix),
    /// then connects with the language that will actually be used.
    func warmUp() {
        warmUpArmed = true
        if warmedUp || languageIsSettled {
            performWarmUp()
        } else {
            scheduleWarmUpFallback()
        }
    }

    private var languageIsSettled: Bool {
        !AppSettings.autoDetectLocation || languageLocked || languageResolved
    }

    private func scheduleWarmUpFallback() {
        guard warmUpFallback == nil else { return }
        warmUpFallback = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard let self, !Task.isCancelled else { return }
            self.warmUpFallback = nil
            if self.warmUpArmed, !self.warmedUp { self.performWarmUp() }
        }
    }

    private func performWarmUp() {
        warmedUp = true
        warmUpFallback?.cancel()
        warmUpFallback = nil
        travelerLeg.warmUp()
    }

    /// The side that answers is warmed as the other one finishes, so the reply starts without a wait.
    private func wireTurnTaking() {
        travelerLeg.finishedPublisher
            .sink { [weak self] in self?.localLeg.warmUp() }
            .store(in: &cancellables)
        localLeg.finishedPublisher
            .sink { [weak self] in self?.travelerLeg.warmUp() }
            .store(in: &cancellables)
    }

    func end() {
        warmUpArmed = false
        warmUpFallback?.cancel()
        warmUpFallback = nil
        travelerLeg.end()
        localLeg.end()
        activeSide = nil
        activeSidePublisher.send(nil)
    }

    func holdDown(_ speaker: Side) {
        let leg = speaker == .traveler ? travelerLeg : localLeg
        let other = speaker == .traveler ? localLeg : travelerLeg
        if other.isHolding { other.holdUp() }
        leg.holdDown()
        activeSide = speaker
        activeSidePublisher.send(speaker)
    }

    func holdUp(_ speaker: Side) {
        let leg = speaker == .traveler ? travelerLeg : localLeg
        leg.holdUp()
        if activeSide == speaker {
            activeSide = nil
            activeSidePublisher.send(nil)
        }
    }

    func setLocalLanguage(_ code: String) {
        languageLocked = true
        apply(pair.choosingLocal(code))
    }

    func setTravelerLanguage(_ code: String) {
        languageLocked = true
        apply(pair.choosingTraveler(code))
    }

    func swapLanguages() {
        languageLocked = true
        apply(pair.swapped)
    }

    #if DEBUG
    /// Shows a demo's pair everywhere the view model is read, Settings
    /// included, without storing it or letting GPS replace it.
    func showDemoPair(_ demoPair: LanguagePair) {
        languageLocked = true
        pair = demoPair
        updateLegs()
    }
    #endif

    /// Without location access no fix is coming, so warm-up must not wait for one.
    func stopWaitingForLocation() {
        languageResolved = true
    }

    /// A GPS fix counts toward settling the language even when it is ignored
    /// for resolving to your own language: being at home is a real answer, and
    /// warm-up should stop waiting for one.
    func applyDetectedLanguage(_ code: String) {
        guard AppSettings.autoDetectLocation, !languageLocked else { return }
        languageResolved = true
        if let detected = pair.applyingDetectedLocal(code) { apply(detected) }
        if warmUpArmed, !warmedUp { performWarmUp() }
    }

    /// Their language is stored on every change, even when only yours moved:
    /// an unstored one is derived from yours, so a later change to yours, or a
    /// repaired same-language pair, would otherwise come back as a different
    /// destination on the next launch. Yours is stored only once it changes, so
    /// it keeps following the device language until you choose one.
    private func apply(_ next: LanguagePair) {
        guard next != pair else { return }
        if next.traveler != pair.traveler { AppSettings.travelerLanguage = next.traveler }
        AppSettings.localLanguage = next.local
        pair = next
        updateLegs()
        languagePublisher.send(pair)
    }

    private func updateLegs() {
        travelerLeg.setPair(pair)
        localLeg.setPair(pair)
    }

    private func wireAmplitude() {
        travelerLeg.amplitudePublisher
            .sink { [weak self] level in if self?.activeSide == .traveler { self?.amplitudePublisher.send(level) } }
            .store(in: &cancellables)
        localLeg.amplitudePublisher
            .sink { [weak self] level in if self?.activeSide == .local { self?.amplitudePublisher.send(level) } }
            .store(in: &cancellables)
    }
}
