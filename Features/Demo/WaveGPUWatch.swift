#if DEBUG
import Foundation
import Metal
import QuartzCore
import MidgarCore

/// The aurora's GPU time per frame in the app's log, started by `PSYBEAM_GPU_WATCH=<seconds>` in a DEBUG launch: every
/// that many seconds one line gives the frames drawn and their mean and worst GPU milliseconds, so a device run shows what
/// the shader costs at the window's size without Instruments attached.
nonisolated final class WaveGPUWatch: @unchecked Sendable {
    static let requested: WaveGPUWatch? = ProcessInfo.processInfo.environment["PSYBEAM_GPU_WATCH"]
        .flatMap(TimeInterval.init)
        .flatMap { $0 > 0 ? WaveGPUWatch(interval: $0) : nil }

    private let interval: TimeInterval
    private let lock = NSLock()
    private var frames = 0
    private var total: CFTimeInterval = 0
    private var worst: CFTimeInterval = 0
    private var began = CACurrentMediaTime()
    private var size = CGSize.zero

    private init(interval: TimeInterval) {
        self.interval = interval
    }

    func observe(_ buffer: any MTLCommandBuffer, drawable: CGSize) {
        lock.lock()
        size = drawable
        lock.unlock()
        buffer.addCompletedHandler { [weak self] done in
            self?.note(done.gpuEndTime - done.gpuStartTime)
        }
    }

    private func note(_ gpu: CFTimeInterval) {
        lock.lock()
        defer { lock.unlock() }
        frames += 1
        total += gpu
        worst = max(worst, gpu)
        let now = CACurrentMediaTime()
        guard now - began >= interval else { return }
        let mean = total / Double(max(frames, 1)) * 1000
        let line = String(format: "Aurora GPU: %d frames in %.0f s at %.0fx%.0f px, mean %.2f ms, worst %.2f ms", frames, now - began, size.width, size.height, mean, worst * 1000)
        MidgarLog.notice("\(line)", category: .ui)
        frames = 0
        total = 0
        worst = 0
        began = now
    }
}
#endif
