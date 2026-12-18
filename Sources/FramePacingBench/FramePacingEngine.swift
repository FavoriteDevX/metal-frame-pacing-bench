import AppKit
import Metal
import QuartzCore

struct ShaderUniforms {
    var phase: Float
    var aspectRatio: Float
    var gpuStressIterations: UInt32
}

@MainActor
final class MetalSurfaceView: NSView {
    let metalLayer = CAMetalLayer()
    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let pipelineState: MTLRenderPipelineState
    private var displayLink: CADisplayLink?
    
    let analyzer = TelemetryAnalyzer()
    var gpuStressIterations: UInt32 = 16
    var onMetricsUpdated: ((String) -> Void)?
    
    private var frameCounter: UInt64 = 0
    private var lastPresentedTime: CFTimeInterval = 0
    private var phase: Float = 0.0
    
    override init(frame frameRect: NSRect) {
        guard let dev = MTLCreateSystemDefaultDevice(),
              let queue = dev.makeCommandQueue() else {
            fatalError("Metal is not supported on this device.")
        }
        self.device = dev
        self.commandQueue = queue
        
        // Compile Metal library from bundle or inline fallback
        let library: MTLLibrary
        if let bundleLib = try? dev.makeDefaultLibrary(bundle: .module) {
            library = bundleLib
        } else {
            fatalError("Failed to load Shaders.metal from bundle.")
        }
        
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = library.makeFunction(name: "vertex_main")
        desc.fragmentFunction = library.makeFunction(name: "fragment_main")
        desc.colorAttachments[0].pixelFormat = .bgra8Unorm
        
        do {
            self.pipelineState = try dev.makeRenderPipelineState(descriptor: desc)
        } catch {
            fatalError("Pipeline creation failed: \(error)")
        }
        
        super.init(frame: frameRect)
        self.wantsLayer = true
        self.layer = metalLayer
        
        metalLayer.device = device
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.framebufferOnly = true
        metalLayer.displaySyncEnabled = true
        metalLayer.maximumDrawableCount = 3
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        restartDisplayLink()
        updateDrawableSize()
    }
    
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updateDrawableSize()
    }
    
    func updateDrawableSize() {
        let scale = window?.backingScaleFactor ?? 2.0
        metalLayer.contentsScale = scale
        metalLayer.drawableSize = CGSize(
            width: bounds.width * scale,
            height: bounds.height * scale
        )
    }
    
    func restartDisplayLink() {
        displayLink?.invalidate()
        displayLink = nil
        lastPresentedTime = 0
        
        guard window != nil else { return }
        let link = self.displayLink(target: self, selector: #selector(step(_:)))
        link.add(to: .main, forMode: .common)
        self.displayLink = link
    }
    
    @objc private func step(_ link: CADisplayLink) {
        let cpuStart = CACurrentMediaTime()
        
        guard let drawable = metalLayer.nextDrawable() else { return }
        
        let dt = Float(link.targetTimestamp - link.timestamp)
        phase = (phase + dt * 0.45).truncatingRemainder(dividingBy: 1.0)
        
        var uniforms = ShaderUniforms(
            phase: phase,
            aspectRatio: Float(bounds.width / max(bounds.height, 1)),
            gpuStressIterations: gpuStressIterations
        )
        
        let passDesc = MTLRenderPassDescriptor()
        passDesc.colorAttachments[0].texture = drawable.texture
        passDesc.colorAttachments[0].loadAction = .clear
        passDesc.colorAttachments[0].storeAction = .store
        passDesc.colorAttachments[0].clearColor = MTLClearColor(red: 0.05, green: 0.05, blue: 0.07, alpha: 1.0)
        
        guard let cmdBuffer = commandQueue.makeCommandBuffer(),
              let encoder = cmdBuffer.makeRenderCommandEncoder(descriptor: passDesc) else {
            return
        }
        
        encoder.setRenderPipelineState(pipelineState)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<ShaderUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
        
        let currentIndex = frameCounter
        frameCounter += 1
        
        let linkTs = link.timestamp
        let targetTs = link.targetTimestamp
        let analyzerRef = self.analyzer
        
        drawable.addPresentedHandler { [weak self] presentedDrawable in
            let presentedTime = presentedDrawable.presentedTime
            let gpuDurationMs = (cmdBuffer.gpuEndTime - cmdBuffer.gpuStartTime) * 1000.0
            let cpuDurationMs = (CACurrentMediaTime() - cpuStart) * 1000.0
            
            Task { @MainActor [weak self] in
                guard let self else { return }
                let deltaMs = self.lastPresentedTime > 0
                    ? (presentedTime - self.lastPresentedTime) * 1000.0
                    : 0.0
                self.lastPresentedTime = presentedTime
                
                let sample = FrameSample(
                    frameIndex: currentIndex,
                    displayLinkTimestamp: linkTs,
                    targetTimestamp: targetTs,
                    cpuEncodeDurationMs: cpuDurationMs,
                    gpuExecutionDurationMs: gpuDurationMs,
                    actualPresentedTimestamp: presentedTime,
                    deltaMs: deltaMs
                )
                analyzerRef.record(sample)
                
                if currentIndex % 30 == 0, let screen = self.window?.screen {
                    let maxHz = screen.maximumFramesPerSecond
                    let actualHz = deltaMs > 0 ? 1000.0 / deltaMs : 0
                    let summary = String(
                        format: "Display: %@ | Advertised: %dHz | Measured: %.1fHz (%.2f ms) | GPU: %.2f ms",
                        screen.localizedName, maxHz, actualHz, deltaMs, gpuDurationMs
                    )
                    self.onMetricsUpdated?(summary)
                }
            }
        }
        
        cmdBuffer.present(drawable)
        cmdBuffer.commit()
    }
}
