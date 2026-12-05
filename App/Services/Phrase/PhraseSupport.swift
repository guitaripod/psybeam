import Foundation
import MidgarCore
import PsybeamCore
import Speech
@preconcurrency import Translation

/// Whether Phrase mode can run, and for which language pairs (Midgar D56). Phrase mode needs iOS 26's on-device speech
/// recognition, which some iPhones lack, plus Apple's speech and translation models for both languages on the device.
nonisolated enum PhraseSupport {
    /// What a pair needs before Phrase mode can translate it.
    enum Readiness: Sendable, Equatable {
        case ready
        case needsDownload
        case unsupported
    }

    /// Whether this iPhone can run Phrase mode at all.
    static var isAvailable: Bool {
        guard #available(iOS 26.0, *) else { return false }
        return SpeechTranscriber.isAvailable
    }

    /// Whether both languages of the pair can be heard and translated both ways on this iPhone now, after a download,
    /// or not at all.
    static func readiness(of pair: LanguagePair) async -> Readiness {
        guard #available(iOS 26.0, *), isAvailable else { return .unsupported }
        var readiness = Readiness.ready
        for code in [pair.traveler, pair.local] {
            guard let transcriber = await transcriber(for: code) else { return .unsupported }
            if await AssetInventory.status(forModules: [transcriber]) != .installed { readiness = .needsDownload }
        }
        let availability = LanguageAvailability()
        for (from, to) in [(pair.traveler, pair.local), (pair.local, pair.traveler)] {
            switch await availability.status(from: Locale.Language(identifier: from), to: Locale.Language(identifier: to)) {
            case .installed: break
            case .supported: readiness = .needsDownload
            default: return .unsupported
            }
        }
        return readiness
    }

    /// Whether the speech model for one language is on the device: nil when on-device recognition does not speak it.
    static func speechInstalled(_ code: String) async -> Bool? {
        guard #available(iOS 26.0, *), let transcriber = await transcriber(for: code) else { return nil }
        return await AssetInventory.status(forModules: [transcriber]) == .installed
    }

    /// Whether the translation model for one direction is on the device: nil when Apple does not translate it.
    static func translationInstalled(from: String, to: String) async -> Bool? {
        switch await LanguageAvailability().status(from: Locale.Language(identifier: from), to: Locale.Language(identifier: to)) {
        case .installed: true
        case .supported: false
        default: nil
        }
    }

    /// The system's download of the speech model for one language, whose `progress` reports how far it is; nil when
    /// nothing needs downloading.
    @available(iOS 26.0, *)
    static func speechInstallation(for code: String) async throws -> AssetInstallationRequest? {
        guard let transcriber = await transcriber(for: code) else { return nil }
        return try await AssetInventory.assetInstallationRequest(supporting: [transcriber])
    }

    /// The transcriber for a language, or nil when on-device recognition does not speak it.
    @available(iOS 26.0, *)
    static func transcriber(for code: String) async -> SpeechTranscriber? {
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: code)) else { return nil }
        return SpeechTranscriber(locale: locale, preset: .transcription)
    }
}
