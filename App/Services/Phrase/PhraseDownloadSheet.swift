import MidgarCore
import PsybeamCore
import SwiftUI
@preconcurrency import Translation
import UIKit

/// Gets a pair ready for Phrase mode and shows how far it is: one row for each language's speech model and one for each
/// translation direction, each with its own state and percentage, under an overall progress bar. Speech models download
/// with the system's progress; translation models go through Apple's own download window, one direction at a time.
/// Finishes with whether the pair is ready.
enum PhraseDownloadSheet {
    @MainActor
    static func makeController(
        pair: LanguagePair, preset: PhraseDownloadModel.Preset? = nil, onFinish: @escaping @MainActor (Bool) -> Void
    ) -> UIViewController {
        let model = PhraseDownloadModel(pair: pair)
        model.preset = preset
        let host = UIHostingController(rootView: PhraseDownloadView(model: model))
        model.onFinish = { [weak host] ready in
            host?.dismiss(animated: true) { onFinish(ready) }
        }
        host.view.backgroundColor = .systemBackground
        host.modalPresentationStyle = .formSheet
        if let sheet = host.sheetPresentationController {
            sheet.detents = [.large()]
            sheet.prefersGrabberVisible = true
        }
        return host
    }
}

@MainActor @Observable
final class PhraseDownloadModel {
    enum Phase: Equatable {
        case checking
        case offer
        case downloading
        case done
        case failed
    }

    enum ItemState: Equatable {
        case ready
        case waiting
        case downloading(Double?)
        case confirming
        case failed
    }

    struct Item: Identifiable, Equatable {
        enum Kind: Equatable {
            case speech(String)
            case translation(String, String)
        }

        let kind: Kind
        var state: ItemState

        var id: String {
            switch kind {
            case .speech(let code): "speech-\(code)"
            case .translation(let from, let to): "translation-\(from)-\(to)"
            }
        }
    }

    /// A fixed state for screenshots and checks, shown instead of what the device has.
    typealias Preset = (phase: Phase, items: [Item])

    let pair: LanguagePair
    @ObservationIgnored var preset: Preset?
    var phase = Phase.checking
    var items: [Item] = []
    var configuration: TranslationSession.Configuration?
    @ObservationIgnored var onFinish: (Bool) -> Void = { _ in }
    @ObservationIgnored private var translating: Int?
    @ObservationIgnored private var work: Task<Void, Never>?

    init(pair: LanguagePair) {
        self.pair = pair
    }

    var readyCount: Int { items.filter { $0.state == .ready }.count }

    /// The share of the whole download that is done, counting each item as an equal part.
    var overall: Double {
        guard !items.isEmpty else { return 0 }
        let done = items.reduce(0.0) { sum, item in
            switch item.state {
            case .ready: sum + 1
            case .downloading(let fraction): sum + (fraction ?? 0.5)
            default: sum
            }
        }
        return min(done / Double(items.count), 1)
    }

    /// Reads which models are already on the device, so only the missing ones are offered.
    func load() async {
        if let preset {
            phase = preset.phase
            items = preset.items
            return
        }
        var found: [Item] = []
        for code in [pair.traveler, pair.local] {
            let installed = await PhraseSupport.speechInstalled(code)
            found.append(Item(kind: .speech(code), state: installed == true ? .ready : .waiting))
        }
        for (from, to) in [(pair.traveler, pair.local), (pair.local, pair.traveler)] {
            let installed = await PhraseSupport.translationInstalled(from: from, to: to)
            found.append(Item(kind: .translation(from, to), state: installed == true ? .ready : .waiting))
        }
        items = found
        phase = readyCount == items.count ? .done : .offer
    }

    func begin() {
        phase = .downloading
        for index in items.indices where items[index].state == .failed { items[index].state = .waiting }
        work = Task { await downloadSpeech() }
    }

    /// Downloads each missing speech model in turn, reporting the system's progress every fifth of a second, then
    /// hands over to the translation models.
    private func downloadSpeech() async {
        guard #available(iOS 26.0, *) else { return }
        for index in items.indices {
            guard case .speech(let code) = items[index].kind, items[index].state != .ready else { continue }
            items[index].state = .downloading(0)
            do {
                if let request = try await PhraseSupport.speechInstallation(for: code) {
                    MidgarLog.info("phrase: downloading speech model for \(code)", category: .translate)
                    let watch = Task { @MainActor [weak self] in
                        while !Task.isCancelled {
                            self?.items[index].state = .downloading(request.progress.fractionCompleted)
                            try? await Task.sleep(for: .milliseconds(200))
                        }
                    }
                    defer { watch.cancel() }
                    try await request.downloadAndInstall()
                }
                items[index].state = .ready
            } catch {
                MidgarLog.error("phrase speech download failed for \(code): \(error)", category: .translate)
                items[index].state = .failed
                phase = .failed
                return
            }
        }
        nextTranslation()
    }

    /// Asks the system for the next missing translation direction; the view's translation task runs it.
    private func nextTranslation() {
        guard let index = items.firstIndex(where: { if case .translation = $0.kind { $0.state != .ready } else { false } }),
              case .translation(let from, let to) = items[index].kind
        else {
            translating = nil
            configuration = nil
            Task { await finish() }
            return
        }
        translating = index
        items[index].state = .confirming
        configuration = TranslationSession.Configuration(
            source: Locale.Language(identifier: from), target: Locale.Language(identifier: to))
    }

    /// Runs Apple's download for the direction being prepared, then moves on.
    func prepare(_ session: TranslationSession) async {
        guard let index = translating else { return }
        do {
            items[index].state = .downloading(nil)
            try await session.prepareTranslation()
            items[index].state = .ready
            nextTranslation()
        } catch {
            MidgarLog.error("phrase translation download failed: \(error)", category: .translate)
            items[index].state = .failed
            phase = .failed
        }
    }

    private func finish() async {
        let ready = await PhraseSupport.readiness(of: pair) == .ready
        MidgarLog.info("phrase download finished, ready \(ready)", category: .translate)
        phase = ready ? .done : .failed
    }

    func start() {
        onFinish(true)
    }

    func cancel() {
        work?.cancel()
        onFinish(false)
    }
}

struct PhraseDownloadView: View {
    @Bindable var model: PhraseDownloadModel

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                header
                progress
                VStack(spacing: 0) {
                    ForEach(model.items) { item in
                        PhraseDownloadRow(item: item)
                        if item.id != model.items.last?.id { Divider().padding(.leading, 52) }
                    }
                }
                .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                footnote
                actions
            }
            .padding(.horizontal, 24)
            .padding(.top, 28)
            .padding(.bottom, 24)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .task { await model.load() }
        .translationTask(model.configuration) { session in
            await model.prepare(session)
        }
    }

    private var header: some View {
        VStack(spacing: 10) {
            Image(systemName: model.phase == .done ? "checkmark.circle.fill" : "arrow.down.circle.fill")
                .font(.system(size: 44, weight: .semibold))
                .foregroundStyle(model.phase == .done ? Color.green : Color.accentColor)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.pulse, isActive: model.phase == .downloading)
            Text(title)
                .font(.title2.bold())
                .multilineTextAlignment(.center)
            explanation
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    private var explanation: Text {
        let traveler = LanguageNames.inUILanguage(model.pair.traveler)
        let local = LanguageNames.inUILanguage(model.pair.local)
        if model.phase == .done {
            return Text("\(traveler) and \(local) now translate on this device, free and without the internet.")
        }
        return Text("To translate \(traveler) and \(local) without the internet, your iPhone downloads Apple’s speech and translation models for them once.")
    }

    private var title: LocalizedStringKey {
        switch model.phase {
        case .done: "Phrase mode is ready"
        case .downloading: "Getting Phrase mode ready"
        default: "Phrase mode works on your iPhone"
        }
    }

    @ViewBuilder
    private var progress: some View {
        if model.phase == .downloading || model.phase == .failed {
            VStack(spacing: 8) {
                ProgressView(value: model.overall)
                    .progressViewStyle(.linear)
                    .tint(model.phase == .failed ? .orange : .accentColor)
                    .animation(.easeOut(duration: 0.25), value: model.overall)
                HStack {
                    Text("\(model.readyCount) of \(model.items.count) ready")
                    Spacer()
                    Text(model.overall, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit()
                }
                .font(.footnote.weight(.medium))
                .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var footnote: some View {
        switch model.phase {
        case .offer:
            Label("Best on Wi‑Fi. It takes a minute or two, and stays on this device for next time.", systemImage: "wifi")
                .font(.footnote)
                .foregroundStyle(.secondary)
        case .downloading:
            if model.items.contains(where: { $0.state == .confirming }) {
                Label("Apple asks you to confirm each translation download in its own window.", systemImage: "hand.tap")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Label("Keep Psybeam open until the download finishes.", systemImage: "hourglass")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        case .failed:
            Text("The download didn’t finish. Check your connection and try again.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        case .checking, .done:
            EmptyView()
        }
    }

    @ViewBuilder
    private var actions: some View {
        switch model.phase {
        case .checking:
            ProgressView()
        case .offer:
            primary("Download") { model.begin() }
            Button("Not now") { model.cancel() }
        case .downloading:
            Button("Cancel") { model.cancel() }
        case .failed:
            primary("Try Again") { model.begin() }
            Button("Not now") { model.cancel() }
        case .done:
            primary("Start Phrase mode") { model.start() }
        }
    }

    private func primary(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.headline).frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }
}

/// One model in the download: what it is, and how far it has come.
struct PhraseDownloadRow: View {
    let item: PhraseDownloadModel.Item

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.tint)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body.weight(.semibold))
                Text(kindLabel).font(.footnote).foregroundStyle(.secondary)
                if case .downloading(let fraction?) = item.state {
                    ProgressView(value: fraction).progressViewStyle(.linear).padding(.top, 4)
                }
            }
            Spacer(minLength: 8)
            status
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }

    private var symbol: String {
        switch item.kind {
        case .speech: "waveform"
        case .translation: "character.bubble"
        }
    }

    private var title: String {
        switch item.kind {
        case .speech(let code): LanguageNames.inUILanguage(code)
        case .translation(let from, let to): "\(LanguageNames.inUILanguage(from)) → \(LanguageNames.inUILanguage(to))"
        }
    }

    private var kindLabel: LocalizedStringKey {
        switch item.kind {
        case .speech: "Speech recognition"
        case .translation: "Translation"
        }
    }

    @ViewBuilder
    private var status: some View {
        switch item.state {
        case .ready:
            Image(systemName: "checkmark.circle.fill")
                .font(.title3)
                .foregroundStyle(.green)
                .accessibilityLabel(Text("Ready"))
        case .waiting:
            Text("Waiting").font(.footnote).foregroundStyle(.secondary)
        case .downloading(let fraction?):
            Text(fraction, format: .percent.precision(.fractionLength(0)))
                .font(.footnote.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        case .downloading(nil):
            ProgressView()
        case .confirming:
            Text("Confirm").font(.footnote.weight(.semibold)).foregroundStyle(.tint)
        case .failed:
            Image(systemName: "exclamationmark.circle.fill")
                .font(.title3)
                .foregroundStyle(.orange)
                .accessibilityLabel(Text("Didn’t finish"))
        }
    }
}
