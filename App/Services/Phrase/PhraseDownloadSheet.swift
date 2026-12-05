import MidgarCore
import PsybeamCore
import SwiftUI
@preconcurrency import Translation
import UIKit

/// Gets a pair ready for Phrase mode: says what will be downloaded, installs Apple's speech models for both languages,
/// then asks the system to download the translation models, which shows Apple's own download sheet. Finishes with
/// whether the pair is ready.
enum PhraseDownloadSheet {
    @MainActor
    static func makeController(pair: LanguagePair, onFinish: @escaping @MainActor (Bool) -> Void) -> UIViewController {
        let model = PhraseDownloadModel(pair: pair)
        let host = UIHostingController(rootView: PhraseDownloadView(model: model))
        model.onFinish = { [weak host] ready in
            host?.dismiss(animated: true) { onFinish(ready) }
        }
        host.view.backgroundColor = .clear
        if let sheet = host.sheetPresentationController {
            sheet.detents = [.medium()]
            sheet.prefersGrabberVisible = true
        }
        return host
    }
}

@MainActor @Observable
final class PhraseDownloadModel {
    enum Step: Equatable {
        case offer
        case speech
        case translation(index: Int)
        case failed
    }

    let pair: LanguagePair
    var step = Step.offer
    var configuration: TranslationSession.Configuration?
    @ObservationIgnored var onFinish: (Bool) -> Void = { _ in }

    init(pair: LanguagePair) {
        self.pair = pair
    }

    var directions: [(String, String)] {
        [(pair.traveler, pair.local), (pair.local, pair.traveler)]
    }

    func begin() {
        step = .speech
        Task {
            do {
                try await PhraseSupport.installSpeechModels(for: pair)
                prepareTranslation(at: 0)
            } catch {
                MidgarLog.error("phrase speech download failed: \(error)", category: .translate)
                step = .failed
            }
        }
    }

    func prepareTranslation(at index: Int) {
        guard index < directions.count else {
            finish()
            return
        }
        let (from, to) = directions[index]
        step = .translation(index: index)
        configuration = TranslationSession.Configuration(
            source: Locale.Language(identifier: from), target: Locale.Language(identifier: to))
    }

    func prepared(index: Int, succeeded: Bool) {
        guard succeeded else {
            step = .failed
            return
        }
        prepareTranslation(at: index + 1)
    }

    func finish() {
        Task {
            let ready = await PhraseSupport.readiness(of: pair) == .ready
            MidgarLog.info("phrase download finished, ready \(ready)", category: .translate)
            onFinish(ready)
        }
    }

    func cancel() {
        onFinish(false)
    }
}

struct PhraseDownloadView: View {
    @Bindable var model: PhraseDownloadModel

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "iphone.and.arrow.forward.inward")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(.tint)
            Text("Phrase mode works on your iPhone")
                .font(.title2.bold())
                .multilineTextAlignment(.center)
            Text("To translate \(LanguageNames.inUILanguage(model.pair.traveler)) and \(LanguageNames.inUILanguage(model.pair.local)) without the internet, your iPhone downloads Apple’s speech and translation models for them once.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Spacer(minLength: 0)
            content
        }
        .padding(24)
        .translationTask(model.configuration) { session in
            let index: Int
            if case .translation(let current) = model.step { index = current } else { index = 0 }
            do {
                try await session.prepareTranslation()
                model.prepared(index: index, succeeded: true)
            } catch {
                MidgarLog.error("phrase translation download failed: \(error)", category: .translate)
                model.prepared(index: index, succeeded: false)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.step {
        case .offer:
            Button {
                model.begin()
            } label: {
                Text("Download").font(.headline).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            Button("Not now") { model.cancel() }
        case .speech, .translation:
            ProgressView()
            Text("Downloading…").font(.footnote).foregroundStyle(.secondary)
        case .failed:
            Text("The download didn’t finish. Check your connection and try again.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button {
                model.begin()
            } label: {
                Text("Try Again").font(.headline).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            Button("Not now") { model.cancel() }
        }
    }
}
