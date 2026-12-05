import AVFoundation
import Foundation

/// Reads a translation aloud in the system voice for its language, choosing the best quality voice the iPhone has.
@MainActor
final class PhraseVoice {
    private let synthesizer = AVSpeechSynthesizer()

    func speak(_ text: String, language: String) {
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = Self.bestVoice(for: language)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.95
        synthesizer.speak(utterance)
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
    }

    /// The premium voice for the language if one is installed, else the enhanced one, else the default.
    private static func bestVoice(for language: String) -> AVSpeechSynthesisVoice? {
        let base = language.split(separator: "-").first.map(String.init)?.lowercased() ?? language
        let candidates = AVSpeechSynthesisVoice.speechVoices().filter {
            $0.language.lowercased().hasPrefix(base)
        }
        let preferred = candidates.filter { $0.language.lowercased().hasPrefix(language.lowercased()) }
        let pool = preferred.isEmpty ? candidates : preferred
        return pool.max { $0.quality.rawValue < $1.quality.rawValue } ?? AVSpeechSynthesisVoice(language: language)
    }
}
