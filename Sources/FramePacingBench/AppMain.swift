import AppKit
import Foundation

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow!
    private var metalView: MetalSurfaceView!
    private var statusLabel: NSTextField!
    
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        let rect = NSRect(x: 150, y: 150, width: 1280, height: 760)
        window = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Metal Frame Pacing Bench (CADisplayLink vs CAMetalDrawable)"
        
        let container = NSView(frame: rect)
        
        metalView = MetalSurfaceView(frame: NSRect(x: 0, y: 48, width: rect.width, height: rect.height - 48))
        metalView.autoresizingMask = [.width, .height]
        container.addSubview(metalView)
        
        // Bottom HUD Bar
        let hudBar = NSView(frame: NSRect(x: 0, y: 0, width: rect.width, height: 48))
        hudBar.autoresizingMask = [.width, .maxYMargin]
        
        statusLabel = NSTextField(labelWithString: "Initializing telemetry...")
        statusLabel.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .medium)
        statusLabel.frame = NSRect(x: 16, y: 14, width: 760, height: 20)
        hudBar.addSubview(statusLabel)
        
        let stressButton = NSButton(title: "GPU Load: Low (16)", target: self, action: #selector(toggleGPUStress(_:)))
        stressButton.bezelStyle = .rounded
        stressButton.frame = NSRect(x: rect.width - 330, y: 10, width: 155, height: 28)
        stressButton.autoresizingMask = [.minXMargin]
        hudBar.addSubview(stressButton)
        
        let exportButton = NSButton(title: "Export JSON Report", target: self, action: #selector(exportReport))
        exportButton.bezelStyle = .rounded
        exportButton.frame = NSRect(x: rect.width - 165, y: 10, width: 150, height: 28)
        exportButton.autoresizingMask = [.minXMargin]
        hudBar.addSubview(exportButton)
        
        container.addSubview(hudBar)
        window.contentView = container
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        
        metalView.onMetricsUpdated = { [weak self] text in
            self?.statusLabel.stringValue = text
        }
        
        NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeScreenNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.metalView.analyzer.reset()
                self?.metalView.updateDrawableSize()
                self?.metalView.restartDisplayLink()
            }
        }
    }
    
    @objc private func toggleGPUStress(_ sender: NSButton) {
        switch metalView.gpuStressIterations {
        case 16:
            metalView.gpuStressIterations = 512
            sender.title = "GPU Load: Med (512)"
        case 512:
            metalView.gpuStressIterations = 4096
            sender.title = "GPU Load: High (4096)"
        default:
            metalView.gpuStressIterations = 16
            sender.title = "GPU Load: Low (16)"
        }
        metalView.analyzer.reset()
    }
    
    @objc private func exportReport() {
        guard let screen = window.screen else { return }
        let report = metalView.analyzer.generateReport(
            for: screen,
            gpuStress: metalView.gpuStressIterations
        )
        
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        
        guard let data = try? encoder.encode(report) else { return }
        let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first!
        let filename = "frame-pacing-\(screen.maximumFramesPerSecond)hz-\(Int(Date().timeIntervalSince1970)).json"
        let fileURL = desktop.appendingPathComponent(filename)
        
        try? data.write(to: fileURL)
        statusLabel.stringValue = "Exported report to Desktop/\(filename) (P99: \(String(format: "%.2f", report.p99Ms)) ms)"
    }
}
