import Combine
import Foundation
import PsybeamCore
import MidgarCore

/// One direction of the conversation: a `speaker` side, a dedicated WebRTC
/// session whose output language is the *other* side's, and the streamed
/// translation that the listener reads. Both legs share the mic (only the
/// holding leg is unmuted), so the two halves stay turn-gated.
///
/// The provider bills a live session for as long as it is open, so a leg holds
/// its connection only while the conversation is going: it hangs up once
/// `idleHangUp` passes without a hold, and the next hold or warm-up connects it
/// again (Midgar D56). In Phrase mode the leg drives the on-device call instead.
@MainActor
final class TranslationLeg {
    let statePublisher = PassthroughSubject<TranslationState, Never>()
    let textPublisher = PassthroughSubject<String, Never>()
    let sourcePublisher = PassthroughSubject<String, Never>()
    let finishedPublisher = PassthroughSubject<Void, Never>()
    let amplitudePublisher = PassthroughSubject<Float, Never>()

    let speaker: Side
    var pair: LanguagePair

    private let liveCall: any RealtimeCallProviding
    private let phraseCall: (any RealtimeCallProviding)?
    private(set) var mode: ConversationMode
    private let settleInterval: Duration
    private let idleHangUp: Duration

    /// How long an open connection waits for a hold before it hangs up. The provider bills every connected second and
    /// a person is billed only for talk, so each idle second is paid by the plan or pack (Midgar D67: 30 s made about
    /// 3.25 connected seconds per talked one in December 2026). Twelve seconds still covers the pause before a reply,
    /// and a later hold reconnects.
    nonisolated static let defaultIdleHangUp: Duration = .seconds(12)
    private var idleTask: Task<Void, Never>?
    private var connected = false
    private var holding = false
    private var holdGeneration = 0
    private var turn = 0
    private var finishedTurn: Int?
    private var connectTask: Task<CallError?, Never>?
    private var armingTask: Task<Void, Never>?
    private var reconnectTimer: Task<Void, Never>?
    private var settleTask: Task<Void, Never>?
    private var text = ""
    private var source = ""

    init(
        call: any RealtimeCallProviding,
        phraseCall: (any RealtimeCallProviding)? = nil,
        speaker: Side,
        pair: LanguagePair,
        mode: ConversationMode = .live,
        settleInterval: Duration = .milliseconds(1200),
        idleHangUp: Duration = TranslationLeg.defaultIdleHangUp
    ) {
        self.liveCall = call
        self.phraseCall = phraseCall
        self.speaker = speaker
        self.pair = pair
        self.mode = phraseCall == nil ? .live : mode
        self.settleInterval = settleInterval
        self.idleHangUp = idleHangUp
        observe(liveCall, as: .live)
        if let phraseCall { observe(phraseCall, as: .phrase) }
    }

    var isHolding: Bool { holding }

    /// Whether the leg holds an open connection or is opening one.
    var isConnectedOrConnecting: Bool { connected || connectTask != nil }

    private var call: any RealtimeCallProviding {
        mode == .phrase ? (phraseCall ?? liveCall) : liveCall
    }

    /// Connects ahead of a hold so it starts at once, and hangs up again if no hold follows within `idleHangUp`.
    func warmUp() {
        Task {
            guard await ensureConnected() == nil else { return }
            armIdleHangUp()
        }
    }

    /// Switches between live voice and Phrase mode. The connection of the mode being left is hung up; the new mode
    /// connects on the next warm-up or hold.
    func setMode(_ next: ConversationMode) {
        let next = phraseCall == nil ? .live : next
        guard next != mode else { return }
        let leaving = call
        let wasActive = isConnectedOrConnecting
        connectTask?.cancel()
        connectTask = nil
        reconnectTimer?.cancel()
        reconnectTimer = nil
        idleTask?.cancel()
        idleTask = nil
        connected = false
        holding = false
        mode = next
        statePublisher.send(.idle)
        if wasActive { Task { await leaving.hangUp() } }
    }

    /// After a hold ends or a warm-up connects, the open connection waits `idleHangUp` for the next hold.
    private func armIdleHangUp() {
        idleTask?.cancel()
        let wait = idleHangUp
        idleTask = Task { [weak self] in
            try? await Task.sleep(for: wait)
            guard !Task.isCancelled, let self else { return }
            self.hangUpIdle()
        }
    }

    /// Ends an open connection nobody is using. The caption on screen stays; the next hold connects again.
    private func hangUpIdle() {
        idleTask = nil
        guard !holding, isConnectedOrConnecting else { return }
        MidgarLog.info("leg(\(speaker)) idle, hanging up", category: .session)
        connectTask?.cancel()
        connectTask = nil
        reconnectTimer?.cancel()
        reconnectTimer = nil
        connected = false
        let call = call
        Task { await call.hangUp() }
    }

    /// Emit `.listening` only once the mic is genuinely live (`setMicActive`
    /// returned), never optimistically — a silently-dead warm session must not
    /// look like it's recording. The interim "arming"/"connecting" state shows
    /// only if that takes longer than a frame's worth of grace, so the common
    /// warm path goes straight to listening and still feels instant.
    func holdDown() {
        holdGeneration &+= 1
        turn &+= 1
        let gen = holdGeneration
        holding = true
        idleTask?.cancel()
        idleTask = nil
        settleTask?.cancel()
        text = ""
        source = ""
        textPublisher.send("")
        sourcePublisher.send("")
        armingTask?.cancel()
        armingTask = Task {
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled, self.holding, gen == self.holdGeneration else { return }
            self.statePublisher.send(self.connected ? .armed(turn: self.speaker) : .processing(from: self.speaker))
        }
        Task {
            let failure = await ensureConnected()
            guard holding, gen == holdGeneration else { return }
            armingTask?.cancel()
            if let failure {
                if let state = TranslationState.failure(for: failure, isOnline: NetworkMonitor.shared.isOnline) {
                    statePublisher.send(state)
                }
                holding = false
            } else {
                await call.setMicActive(true)
                guard holding, gen == holdGeneration else { return }
                statePublisher.send(.listening(turn: speaker, level: 0))
            }
        }
    }

    func holdUp() {
        guard holding else { return }
        holdGeneration &+= 1
        holding = false
        armingTask?.cancel()
        statePublisher.send(.idle)
        scheduleSettle()
        armIdleHangUp()
        let call = call
        Task { await call.setMicActive(false) }
    }

    /// Only re-mint when THIS leg's own output language actually changed, and
    /// only if it had a live or in-flight session worth replacing. A GPS or
    /// manual change to the *other* side's language updates the stored pair but
    /// must not tear this leg's warm session down. A cold leg simply adopts the
    /// new pair — `warmUp()`/`holdDown()` connects it with the right language —
    /// so we never mint a stale-language session just to cancel it on the next
    /// GPS result (the warm-up-before-GPS race).
    func setPair(_ newPair: LanguagePair) {
        let outputChanged = newPair.outputLanguage(for: speaker) != pair.outputLanguage(for: speaker)
        pair = newPair
        guard outputChanged else { return }
        let wasActive = connected || connectTask != nil
        connectTask?.cancel()
        connectTask = nil
        reconnectTimer?.cancel()
        reconnectTimer = nil
        connected = false
        guard wasActive else { return }
        statePublisher.send(.idle)
        Task {
            await call.hangUp()
            _ = await ensureConnected()
        }
    }

    func end() {
        connectTask?.cancel()
        connectTask = nil
        armingTask?.cancel()
        settleTask?.cancel()
        reconnectTimer?.cancel()
        reconnectTimer = nil
        idleTask?.cancel()
        idleTask = nil
        connected = false
        let call = call
        Task { await call.hangUp() }
    }

    /// Returns nil on success, or the precise `CallError` so the UI can show an
    /// honest, cause-specific state — never a guessed one.
    private func ensureConnected() async -> CallError? {
        if connected { return nil }
        if let connectTask { return await connectTask.value }
        let call = call
        let speaker = speaker
        let pair = pair
        let task = Task { () -> CallError? in
            do {
                try await call.connect(spec: TranslationSessionSpec(pair: pair, direction: speaker, sessionId: UUID().uuidString))
                return nil
            } catch is CancellationError {
                return Self.cancelled(speaker)
            } catch let error as URLError where error.code == .cancelled {
                return Self.cancelled(speaker)
            } catch let error as CallError {
                if error == .cancelled { return Self.cancelled(speaker) }
                MidgarLog.error("leg(\(speaker)) connect failed: \(error)", category: .session)
                return error
            } catch {
                MidgarLog.error("leg(\(speaker)) connect failed: \(error)", category: .session)
                return .network
            }
        }
        connectTask = task
        let result = await task.value
        connectTask = nil
        connected = (result == nil)
        return result
    }

    /// A connect torn down by a language change or session end is routine, not a
    /// failure: logged at debug to stay out of the error stream, and mapped to
    /// no UI state via `TranslationState.failure(for: .cancelled)`.
    private static func cancelled(_ speaker: Side) -> CallError {
        MidgarLog.debug("leg(\(speaker)) connect cancelled", category: .session)
        return .cancelled
    }

    /// Follows one call's streams. Only the call of the current mode is heard; the other one is only ever ending.
    private func observe(_ source: any RealtimeCallProviding, as kind: ConversationMode) {
        let states = source.states
        let transcripts = source.transcripts
        let levels = source.levels
        Task { [weak self] in
            for await state in states where self?.mode == kind { self?.handle(callState: state) }
        }
        Task { [weak self] in
            for await delta in transcripts where self?.mode == kind { self?.handle(delta: delta) }
        }
        Task { [weak self] in
            for await level in levels where self?.mode == kind { self?.amplitudePublisher.send(level) }
        }
    }

    private func handle(callState: CallState) {
        switch callState {
        case .live:
            connected = true
            reconnectTimer?.cancel()
            reconnectTimer = nil
        case .reconnecting:
            statePublisher.send(.reconnecting)
            startReconnectDeadline()
        case .failed(let error):
            reconnectTimer?.cancel()
            reconnectTimer = nil
            connected = false
            if holding, let state = TranslationState.failure(for: error, isOnline: NetworkMonitor.shared.isOnline) {
                statePublisher.send(state)
                holding = false
            }
        case .ended:
            connected = false
            reconnectTimer?.cancel()
            reconnectTimer = nil
        default:
            break
        }
    }

    /// ICE reconnect is routine, but it must not hang amber forever: if it hasn't
    /// recovered in 6s, tear the peer down so the next hold mints fresh, and show
    /// an honest failure (offline only if the OS confirms no path).
    private func startReconnectDeadline() {
        reconnectTimer?.cancel()
        reconnectTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard let self, !Task.isCancelled else { return }
            self.connected = false
            await self.call.hangUp()
            guard self.holding else { return }
            self.statePublisher.send(NetworkMonitor.shared.isOnline ? .error(.network) : .offline)
            self.holding = false
        }
    }

    private func handle(delta: TranscriptDelta) {
        if delta.side == speaker.other {
            text += delta.text
            textPublisher.send(text)
            if delta.isFinal {
                settleTask?.cancel()
                finishTurn()
            } else {
                scheduleSettle()
            }
        } else if delta.side == speaker {
            source += delta.text
            sourcePublisher.send(source)
        }
    }

    /// The transport streams `*_transcript.delta` and — verified live against
    /// `/v1/realtime/translations` — never sends a closing `.done`, so the only
    /// end-of-turn signal available is quiescence: the caption stopping for
    /// `settleInterval` after the hold was released. A still-held button is not a
    /// finished turn no matter how long the speaker pauses, and each release
    /// re-arms the timer so a turn whose translation landed before the release
    /// still completes.
    private func scheduleSettle() {
        settleTask?.cancel()
        let turn = turn
        let interval = settleInterval
        settleTask = Task { [weak self] in
            try? await Task.sleep(for: interval)
            guard !Task.isCancelled, let self, self.turn == turn, !self.holding else { return }
            self.finishTurn()
        }
    }

    private func finishTurn() {
        guard !text.isEmpty, finishedTurn != turn else { return }
        finishedTurn = turn
        MidgarSignals.noteValue()
        finishedPublisher.send(())
    }
}
