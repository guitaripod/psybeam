import AVFoundation
import MidgarCore
import UIKit
import WebRTC

/// Opens iOS's Mic Mode panel from Settings. iOS fills that panel only while the app is recording through voice
/// processing, and live legs hang up when nobody talks, so with no call holding the microphone the panel would rise as
/// an empty blur. The picker then keeps a silent voice-processed input open, nothing recorded or sent, until the person
/// comes back from the panel, Settings closes, or half a minute passes.
final class MicModePicker {
    static let shared = MicModePicker()

    private let input = SilentVoiceInput()
    private var observers: [NSObjectProtocol] = []
    private var deadline: Task<Void, Never>?
    private var leftForPanel = false

    /// Shows the panel, first asking for the microphone when it was never asked for. Returns false when the microphone
    /// is refused, so the caller can say where to allow it.
    func present(showingPanel: Bool = true) async -> Bool {
        guard await AVAudioApplication.requestRecordPermission() else { return false }
        if !RTCAudioSession.sharedInstance().isActive {
            do {
                try openInput()
                closeWhenDone()
            } catch {
                MidgarLog.error("mic mode input failed: \(error)", category: .audio)
            }
        }
        if showingPanel { AVCaptureDevice.showSystemUserInterface(.microphoneModes) }
        return true
    }

    /// Closes the input if it is open. Settings calls it as it goes, so a live leg never meets it.
    func close() {
        deadline?.cancel()
        deadline = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        guard input.isRunning else { return }
        input.stop()
        if !RTCAudioSession.sharedInstance().isActive {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        MidgarLog.info("mic mode input closed", category: .audio)
    }

    private func openInput() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetoothHFP])
        try session.setActive(true)
        do {
            try input.start()
        } catch {
            input.stop()
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            throw error
        }
        MidgarLog.info("mic mode input open", category: .audio)
    }

    /// Closes the input once the app is active again after the panel, or after thirty seconds at the latest.
    private func closeWhenDone() {
        observers.forEach(NotificationCenter.default.removeObserver)
        leftForPanel = false
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.leftForPanel = true }
            },
            center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.leftForPanel else { return }
                    self.close()
                }
            },
        ]
        deadline?.cancel()
        deadline = Task { [weak self] in
            try? await Task.sleep(for: .seconds(30))
            guard !Task.isCancelled else { return }
            self?.close()
        }
    }
}

/// A voice-processed microphone input whose buffers are dropped, which is what makes iOS offer the microphone modes.
/// It is nonisolated because the engine delivers buffers on its own audio thread; `@unchecked Sendable` holds because
/// only the main actor calls `start` and `stop`, one at a time.
nonisolated final class SilentVoiceInput: @unchecked Sendable {
    private let engine = AVAudioEngine()

    var isRunning: Bool { engine.isRunning }

    func start() throws {
        let node = engine.inputNode
        try node.setVoiceProcessingEnabled(true)
        node.removeTap(onBus: 0)
        node.installTap(onBus: 0, bufferSize: 1024, format: node.outputFormat(forBus: 0)) { _, _ in }
        engine.prepare()
        try engine.start()
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        try? engine.inputNode.setVoiceProcessingEnabled(false)
    }
}
