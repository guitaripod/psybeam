import AVFoundation
import Foundation
import MidgarCore
import PsybeamCore
import Speech
@preconcurrency import Translation

/// One direction of Phrase mode, entirely on the iPhone (Midgar D56): while the button is held, Apple's on-device
/// speech recognition hears the speaker; on release the phrase is translated with Apple's on-device model and read
/// aloud in the system voice. It speaks the same streams as the live call, so `TranslationLeg` drives it unchanged:
/// what was heard arrives as the speaker's source line, the translation as one final caption.
///
/// Nothing leaves the device and nothing is billed. `connect` fails with `.languagesMissing` until the speech and
/// translation models for the pair are installed, which `PhraseDownloadSheet` does with the person's agreement.
@available(iOS 26.0, *)
actor PhraseCallService: RealtimeCallProviding {
    nonisolated let states: AsyncStream<CallState>
    nonisolated let transcripts: AsyncStream<TranscriptDelta>
    nonisolated let levels: AsyncStream<Float>

    private let stateCont: AsyncStream<CallState>.Continuation
    private let transcriptCont: AsyncStream<TranscriptDelta>.Continuation
    private let levelCont: AsyncStream<Float>.Continuation
    private let voice: PhraseVoice

    private var spec: TranslationSessionSpec?
    private var spoken: String?
    private var analyzerFormat: AVAudioFormat?
    private var translation: TranslationSession?
    private var microphone: PhraseMicrophone?
    private var analyzer: SpeechAnalyzer?
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var heard: Task<String, Never>?
    private var turn = 0

    init(voice: PhraseVoice) {
        self.voice = voice
        (states, stateCont) = AsyncStream.makeStream()
        (transcripts, transcriptCont) = AsyncStream.makeStream()
        (levels, levelCont) = AsyncStream.makeStream()
    }

    func connect(spec: TranslationSessionSpec) async throws {
        stateCont.yield(.connecting)
        let spoken = spec.pair.outputLanguage(for: spec.direction.other)
        let target = spec.pair.outputLanguage(for: spec.direction)
        guard let transcriber = await PhraseSupport.transcriber(for: spoken) else { throw CallError.unsupportedLanguage }
        guard await AssetInventory.status(forModules: [transcriber]) == .installed else { throw CallError.languagesMissing }
        let from = Locale.Language(identifier: spoken)
        let to = Locale.Language(identifier: target)
        switch await LanguageAvailability().status(from: from, to: to) {
        case .installed: break
        case .supported: throw CallError.languagesMissing
        default: throw CallError.unsupportedLanguage
        }
        try Task.checkCancellation()
        self.spoken = spoken
        self.analyzerFormat = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber])
        self.translation = TranslationSession(installedSource: from, target: to)
        self.spec = spec
        MidgarLog.info("phrase ready \(spoken)→\(target)", category: .translate)
        stateCont.yield(.live(turn: spec.direction))
    }

    func setMicActive(_ active: Bool) async {
        if active {
            await startListening()
        } else {
            await finishPhrase()
        }
    }

    func setTurn(_ side: Side) async {}

    func bargeIn() async {}

    func hangUp() async {
        turn &+= 1
        stopListening()
        heard?.cancel()
        heard = nil
        await voice.stop()
        spoken = nil
        translation = nil
        spec = nil
        levelCont.yield(0)
        stateCont.yield(.ended)
    }

    /// Opens the microphone and starts recognizing. Each finished segment goes out as the source line as it is heard.
    /// Every phrase gets its own transcriber: Speech traps when a module that served one analyzer is handed to another.
    private func startListening() async {
        guard let spec, let spoken, let analyzerFormat else { return }
        await voice.stop()
        stopListening()
        guard let transcriber = await PhraseSupport.transcriber(for: spoken) else {
            stateCont.yield(.failed(.unsupportedLanguage))
            return
        }
        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let microphone = PhraseMicrophone()
        let levels = levelCont
        do {
            try await analyzer.start(inputSequence: stream)
            try microphone.start(
                analyzerFormat: analyzerFormat,
                onBuffer: { continuation.yield(AnalyzerInput(buffer: $0)) },
                onLevel: { levels.yield($0) })
        } catch {
            MidgarLog.error("phrase microphone failed: \(error)", category: .audio)
            continuation.finish()
            stateCont.yield(.failed(.network))
            return
        }
        self.analyzer = analyzer
        self.microphone = microphone
        MidgarLog.info("phrase listening \(spoken)", category: .translate)
        self.input = continuation
        let transcripts = transcriptCont
        let side = spec.direction
        heard = Task {
            var text = ""
            do {
                for try await result in transcriber.results where result.isFinal {
                    let piece = String(result.text.characters)
                    text += piece
                    transcripts.yield(TranscriptDelta(side: side, text: piece, isFinal: false))
                }
            } catch {
                MidgarLog.notice("phrase recognition ended: \(error)", category: .translate)
            }
            return text
        }
    }

    private func stopListening() {
        microphone?.stop()
        microphone = nil
        input?.finish()
        input = nil
    }

    /// Ends the phrase: waits for the last words, translates them and reads the translation out. A turn that heard
    /// nothing produces nothing, as a live turn with no speech does.
    private func finishPhrase() async {
        guard let analyzer, let spec, let translation else { return }
        let thisTurn = turn
        stopListening()
        self.analyzer = nil
        try? await analyzer.finalizeAndFinishThroughEndOfInput()
        let said = (await heard?.value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        heard = nil
        levelCont.yield(0)
        MidgarLog.info("phrase heard \(said.count) characters", category: .translate)
        guard !said.isEmpty, thisTurn == turn else { return }
        do {
            let translated = try await translation.translate(said).targetText
            guard thisTurn == turn else { return }
            transcriptCont.yield(TranscriptDelta(side: spec.direction.other, text: translated, isFinal: true))
            await voice.speak(translated, language: spec.pair.outputLanguage(for: spec.direction))
        } catch {
            MidgarLog.error("phrase translation failed: \(error)", category: .translate)
            stateCont.yield(.failed(.server("translation")))
        }
    }
}
