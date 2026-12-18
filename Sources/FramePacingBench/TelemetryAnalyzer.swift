import Foundation
import AppKit

struct FrameSample: Codable, Sendable {
    let frameIndex: UInt64
    let displayLinkTimestamp: CFTimeInterval
    let targetTimestamp: CFTimeInterval
    let cpuEncodeDurationMs: Double
    let gpuExecutionDurationMs: Double
    let actualPresentedTimestamp: CFTimeInterval
    let deltaMs: Double
}

struct ScreenDiagnostics: Codable, Sendable {
    let localizedName: String
    let maximumFramesPerSecond: Int
    let backingScaleFactor: CGFloat
    let frameWidth: Int
    let frameHeight: Int
    let nativePixelWidth: Int
    let nativePixelHeight: Int
    let edrPotentialHeadroom: CGFloat
}

struct BenchmarkReport: Codable, Sendable {
    let timestampISO8601: String
    let osVersion: String
    let screen: ScreenDiagnostics
    let gpuStressIterations: UInt32
    let totalFrames: Int
    let expectedIntervalMs: Double
    let meanDeltaMs: Double
    let stdDevJitterMs: Double
    let p50Ms: Double
    let p95Ms: Double
    let p99Ms: Double
    let maxSpikeMs: Double
    let droppedFramesOver1_5x: Int
    let samples: [FrameSample]
}

final class TelemetryAnalyzer: @unchecked Sendable {
    private var samples: [FrameSample] = []
    private let lock = NSLock()
    
    func record(_ sample: FrameSample) {
        lock.lock()
        samples.append(sample)
        lock.unlock()
    }
    
    func reset() {
        lock.lock()
        samples.removeAll(keepingCapacity: true)
        lock.unlock()
    }
    
    @MainActor
    func generateReport(for screen: NSScreen, gpuStress: UInt32) -> BenchmarkReport {
        lock.lock()
        let snapshot = samples
        lock.unlock()
        
        let deltas = snapshot.dropFirst().map { $0.deltaMs }.sorted()
        let count = deltas.count
        let maxFPS = max(screen.maximumFramesPerSecond, 60)
        let expectedMs = 1000.0 / Double(maxFPS)
        
        let mean = count > 0 ? deltas.reduce(0, +) / Double(count) : 0
        let variance = count > 1
            ? deltas.reduce(0) { $0 + pow($1 - mean, 2) } / Double(count - 1)
            : 0
        let stdDev = sqrt(variance)
        
        func percentile(_ p: Double) -> Double {
            guard count > 0 else { return 0 }
            let idx = min(Int(Double(count) * p), count - 1)
            return deltas[idx]
        }
        
        let drops = deltas.filter { $0 > expectedMs * 1.5 }.count
        
        let screenDiag = ScreenDiagnostics(
            localizedName: screen.localizedName,
            maximumFramesPerSecond: screen.maximumFramesPerSecond,
            backingScaleFactor: screen.backingScaleFactor,
            frameWidth: Int(screen.frame.width),
            frameHeight: Int(screen.frame.height),
            nativePixelWidth: Int(screen.frame.width * screen.backingScaleFactor),
            nativePixelHeight: Int(screen.frame.height * screen.backingScaleFactor),
            edrPotentialHeadroom: screen.maximumPotentialExtendedDynamicRangeColorComponentValue
        )
        
        return BenchmarkReport(
            timestampISO8601: ISO8601DateFormatter().string(from: Date()),
            osVersion: ProcessInfo.processInfo.operatingSystemVersionString,
            screen: screenDiag,
            gpuStressIterations: gpuStress,
            totalFrames: snapshot.count,
            expectedIntervalMs: expectedMs,
            meanDeltaMs: mean,
            stdDevJitterMs: stdDev,
            p50Ms: percentile(0.50),
            p95Ms: percentile(0.95),
            p99Ms: percentile(0.99),
            maxSpikeMs: deltas.last ?? 0,
            droppedFramesOver1_5x: drops,
            samples: snapshot
        )
    }
}
