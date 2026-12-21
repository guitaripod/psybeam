import Metal
import QuartzCore
import simd
import UIKit

nonisolated struct WaveUniforms {
    var colorA: SIMD4<Float> = .zero
    var colorB: SIMD4<Float> = .zero
    var colorAccent: SIMD4<Float> = .zero
    var resolution: SIMD2<Float> = .zero
    var time: Float = 0
    var amplitude: Float = 0
    var mode: Float = 0
}

nonisolated struct WaveStyle: Equatable, Sendable {
    var colorA: SIMD4<Float>
    var colorB: SIMD4<Float>
    var accent: SIMD4<Float>
    var baseAmplitude: Float

    static let idle = WaveStyle(
        colorA: [0.03, 0.04, 0.11, 1], colorB: [0.09, 0.11, 0.28, 1],
        accent: [0.32, 0.45, 0.95, 1], baseAmplitude: 0.12
    )
    static let listening = WaveStyle(
        colorA: [0.02, 0.07, 0.20, 1], colorB: [0.03, 0.26, 0.60, 1],
        accent: [0.34, 0.82, 1.0, 1], baseAmplitude: 0.30
    )
    static let processing = WaveStyle(
        colorA: [0.16, 0.09, 0.02, 1], colorB: [0.55, 0.30, 0.05, 1],
        accent: [1.0, 0.66, 0.22, 1], baseAmplitude: 0.42
    )
    static let speaking = WaveStyle(
        colorA: [0.02, 0.12, 0.08, 1], colorB: [0.03, 0.36, 0.24, 1],
        accent: [0.42, 1.0, 0.72, 1], baseAmplitude: 0.32
    )
    static let error = WaveStyle(
        colorA: [0.18, 0.03, 0.05, 1], colorB: [0.50, 0.08, 0.12, 1],
        accent: [1.0, 0.32, 0.36, 1], baseAmplitude: 0.22
    )
}

/// The aurora behind the conversation. It is drawn on a thread of its own (``WaveRenderLoop``): drawn from the main
/// thread, every frame waited there for a drawable the display had not yet given back, which on an iPhone XS was 94%
/// of the main thread's time and held every screen above it, Settings included, at 40 fps.
final class WaveVisualizerView: UIView {
    /// Why the aurora is not drawing. It draws only while nothing holds it, so a sheet that covers it stays covered
    /// when the app comes back to the foreground underneath.
    enum PauseReason: Hashable {
        case background
        case covered
        case offscreen
    }

    /// One pixel for every two points: the aurora is soft noise whose finest swirl spans some 40 points, so the display
    /// scales it up without a visible difference, for a quarter of the shader's work at one pixel per point and a
    /// thirty-sixth of it at 3x.
    static let renderScale: CGFloat = 0.5

    /// What the launch screen shows (`LaunchBackground`), so the app opens into the aurora without a flash.
    static let ground = UIColor(red: 0.02, green: 0.03, blue: 0.08, alpha: 1)

    /// The aurora drifts slowly enough that half the frames are indistinguishable while nothing is being heard or
    /// said; a turn gets the full rate back, because the wave then follows the voice.
    static func frameRate(for style: WaveStyle) -> Float {
        style == .idle || style == .error ? 30 : 60
    }

    override class var layerClass: AnyClass { CAMetalLayer.self }

    private let loop: WaveRenderLoop
    private(set) var pauseReasons: Set<PauseReason> = [.offscreen]
    private(set) var drawableSize = CGSize.zero

    var isPaused: Bool { !pauseReasons.isEmpty }

    init() {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = WaveRenderer(device: device) else {
            fatalError("Metal unavailable")
        }
        loop = WaveRenderLoop(renderer: renderer)
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        backgroundColor = Self.ground
        if let layer = layer as? CAMetalLayer {
            layer.device = device
            layer.pixelFormat = .bgra8Unorm
            layer.framebufferOnly = true
            layer.isOpaque = true
            loop.start(on: layer)
        }
        apply(.idle)
        followReduceMotion()
        NotificationCenter.default.addObserver(
            self, selector: #selector(followReduceMotion), name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
    }

    @objc private func followReduceMotion() {
        let calm = Motion.isReduced
        loop.update { $0.calm = calm }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    deinit {
        loop.stop()
    }

    func apply(_ style: WaveStyle) {
        loop.update {
            $0.style = style
            $0.rate = Self.frameRate(for: style)
        }
    }

    func setLevel(_ level: Float) {
        loop.update { $0.level = level }
    }

    func bloom() {
        loop.update { $0.bloom = true }
    }

    func setPaused(_ paused: Bool, for reason: PauseReason) {
        if paused { pauseReasons.insert(reason) } else { pauseReasons.remove(reason) }
        let running = pauseReasons.isEmpty
        loop.update { $0.running = running }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        setPaused(window == nil, for: .offscreen)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = CGSize(width: bounds.width * Self.renderScale, height: bounds.height * Self.renderScale)
        guard size != drawableSize, size.width > 0, size.height > 0 else { return }
        drawableSize = size
        loop.update { $0.drawableSize = size }
    }
}
