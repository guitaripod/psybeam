import AVFoundation
import Foundation
import Speech

/// The microphone for Phrase mode: an audio engine whose input is converted to the analyzer's format and handed on as
/// it arrives, with the loudness of each buffer for the wave. It is `@unchecked Sendable` because the engine and the
/// converter are only touched in `start` and `stop`, which the owning actor calls one at a time, and on the engine's
/// own audio thread inside the tap.
nonisolated final class PhraseMicrophone: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private var converter: AVAudioConverter?

    /// Starts recording. Each converted buffer goes to `onBuffer`, each buffer's level (0 to 1) to `onLevel`.
    func start(
        analyzerFormat: AVAudioFormat,
        onBuffer: @escaping @Sendable (AVAudioPCMBuffer) -> Void,
        onLevel: @escaping @Sendable (Float) -> Void
    ) throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP])
        try session.setActive(true)
        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        converter = AVAudioConverter(from: inputFormat, to: analyzerFormat)
        let converter = converter
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 2048, format: inputFormat) { buffer, _ in
            onLevel(Self.level(of: buffer))
            guard let converted = Self.convert(buffer, with: converter, to: analyzerFormat) else { return }
            onBuffer(converted)
        }
        engine.prepare()
        try engine.start()
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        converter = nil
    }

    /// The buffer in the analyzer's format, or the buffer itself when the formats already match.
    private static func convert(_ buffer: AVAudioPCMBuffer, with converter: AVAudioConverter?, to format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard let converter, buffer.format != format else { return buffer }
        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 16
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        nonisolated(unsafe) var consumed = false
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            if consumed {
                status.pointee = .noDataNow
                return nil
            }
            consumed = true
            status.pointee = .haveData
            return buffer
        }
        return error == nil && output.frameLength > 0 ? output : nil
    }

    /// The buffer's loudness as a 0 to 1 level, from its RMS in decibels.
    private static func level(of buffer: AVAudioPCMBuffer) -> Float {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for index in 0..<Int(buffer.frameLength) { sum += samples[index] * samples[index] }
        let rms = (sum / Float(buffer.frameLength)).squareRoot()
        let decibels = 20 * log10(max(rms, 0.000_01))
        return max(0, min(1, (decibels + 50) / 50))
    }
}
