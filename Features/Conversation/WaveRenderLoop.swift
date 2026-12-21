import Metal
import QuartzCore

/// What the main thread asks of the aurora. The drawing thread reads it once a frame.
nonisolated struct WaveInputs {
    var style = WaveStyle.idle
    var level: Float = 0
    var bloom = false
    var drawableSize = CGSize.zero
    var running = false
    var rate: Float = 30
    /// Reduce Motion: the aurora drifts slowly and does not surge with the voice.
    var calm = false
}

/// Draws the aurora on a thread of its own, paced by a display link on that thread's run loop. Waiting there for a
/// drawable costs the interface nothing, and the main thread only ever takes a lock to change ``WaveInputs``.
nonisolated final class WaveRenderLoop: NSObject, @unchecked Sendable {
    private let renderer: WaveRenderer
    private let lock = NSLock()
    private var inputs = WaveInputs()
    private var thread: Thread?
    private var layer: CAMetalLayer?
    private var link: CADisplayLink?
    private var askedRate: Float = 0

    init(renderer: WaveRenderer) {
        self.renderer = renderer
    }

    // MARK: From the main thread

    func start(on layer: CAMetalLayer) {
        guard thread == nil else { return }
        self.layer = layer
        let thread = Thread { [self] in
            let link = CADisplayLink(target: self, selector: #selector(frame(_:)))
            link.isPaused = true
            link.add(to: .current, forMode: .default)
            lock.withLock { self.link = link }
            while RunLoop.current.run(mode: .default, before: .distantFuture) {}
        }
        thread.name = "cc.midgarcorp.psybeam.aurora"
        thread.qualityOfService = .userInteractive
        self.thread = thread
        thread.start()
    }

    /// Changes what the aurora shows and wakes the drawing thread to follow it.
    func update(_ change: (inout WaveInputs) -> Void) {
        lock.withLock { change(&inputs) }
        guard let thread else { return }
        perform(#selector(follow), on: thread, with: nil, waitUntilDone: false)
    }

    /// Ends the display link on its own thread, which lets that thread's run loop return and the thread finish.
    func stop() {
        guard let thread else { return }
        self.thread = nil
        perform(#selector(end), on: thread, with: nil, waitUntilDone: false)
    }

    // MARK: On the drawing thread

    @objc private func follow() {
        let (running, rate) = lock.withLock { (inputs.running, inputs.rate) }
        guard let link else { return }
        if rate != askedRate {
            askedRate = rate
            link.preferredFrameRateRange = CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
        }
        link.isPaused = !running
    }

    @objc private func end() {
        link?.invalidate()
        link = nil
        CFRunLoopStop(CFRunLoopGetCurrent())
    }

    /// Each frame is drawn inside a pool of its own, because nothing else on this thread empties one and a drawable a
    /// pool still holds cannot be handed out again.
    @objc private func frame(_ link: CADisplayLink) {
        let snapshot = lock.withLock {
            let taken = inputs
            inputs.bloom = false
            return taken
        }
        guard snapshot.running, let layer else {
            link.isPaused = true
            return
        }
        autoreleasepool {
            renderer.draw(on: layer, inputs: snapshot)
        }
    }
}

/// The aurora's shader and the eased state it is fed. Used only on the drawing thread.
nonisolated final class WaveRenderer {
    private let queue: any MTLCommandQueue
    private let pipeline: any MTLRenderPipelineState
    private var uniforms = WaveUniforms()
    private var accumulatedTime: Float = 0
    private var lastFrameTime = CACurrentMediaTime()

    private var current = WaveStyle.idle
    private var amp: Float = 0.12
    private var smoothedLevel: Float = 0
    private var bloomLevel: Float = 0

    init?(device: any MTLDevice) {
        guard
            let queue = device.makeCommandQueue(),
            let library = device.makeDefaultLibrary(),
            let vertexFn = library.makeFunction(name: "wave_vertex"),
            let fragmentFn = library.makeFunction(name: "wave_fragment")
        else { return nil }
        self.queue = queue
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertexFn
        descriptor.fragmentFunction = fragmentFn
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: descriptor) else { return nil }
        self.pipeline = pipeline
    }

    func draw(on layer: CAMetalLayer, inputs: WaveInputs) {
        let size = inputs.drawableSize
        guard size.width > 0, size.height > 0 else { return }
        if layer.drawableSize != size { layer.drawableSize = size }

        let now = CACurrentMediaTime()
        var delta = Float(now - lastFrameTime)
        lastFrameTime = now
        if delta <= 0 || delta > 0.1 { delta = 1.0 / 60.0 }
        accumulatedTime += inputs.calm ? delta * 0.3 : delta
        if inputs.bloom, !inputs.calm { bloomLevel = 1 }
        ease(toward: inputs.style, level: inputs.calm ? 0 : inputs.level, delta: delta)
        uniforms.colorA = current.colorA
        uniforms.colorB = current.colorB
        uniforms.colorAccent = current.accent
        uniforms.amplitude = amp
        uniforms.time = accumulatedTime
        uniforms.resolution = SIMD2(Float(size.width), Float(size.height))

        guard let drawable = layer.nextDrawable(), let buffer = queue.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<WaveUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        buffer.present(drawable)
        #if DEBUG
        WaveGPUWatch.requested?.observe(buffer, drawable: size)
        #endif
        buffer.commit()
    }

    private func ease(toward target: WaveStyle, level: Float, delta: Float) {
        let colorK = 1 - exp(-delta * 3.0)
        current.colorA += (target.colorA - current.colorA) * colorK
        current.colorB += (target.colorB - current.colorB) * colorK
        current.accent += (target.accent - current.accent) * colorK
        current.baseAmplitude += (target.baseAmplitude - current.baseAmplitude) * colorK

        if bloomLevel > 0 { bloomLevel = max(0, bloomLevel - delta * 2.0) }
        smoothedLevel += (max(level, bloomLevel) - smoothedLevel) * (1 - exp(-delta * 6.0))
        let desired = max(current.baseAmplitude, min(1.0, smoothedLevel * 1.5))
        let rate: Float = desired > amp ? 6.5 : 2.0
        amp += (desired - amp) * (1 - exp(-delta * rate))
    }
}
