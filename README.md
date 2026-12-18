<img width="1024" height="576" alt="image" src="https://github.com/user-attachments/assets/33715dc4-affe-4a47-ace3-3b7525fc29be" />

# metal-frame-pacing-bench

> **Reference Symptom:** *"M5 Pro external 5K 165Hz display: Window animations and scrolling UI appear to render at ~60Hz/jitter while cursor remains perfectly smooth."*

A lightweight, native **Swift 6 / Metal / AppKit** diagnostic benchmark designed to isolate, measure, and capture frame-pacing anomalies on Apple Silicon Macs connected to high-refresh-rate external displays (such as 5K @ 165Hz or 4K @ 240Hz).

---

## Why This Happens (Technical Context)

When macOS drives an external high-resolution, high-refresh-rate display over Thunderbolt / DisplayPort DSC, developers and users occasionally observe a split-pipeline symptom:

1. **Hardware Cursor Plane (`60Hz–165Hz` smooth):** The macOS WindowServer updates the hardware cursor overlay independently on a dedicated display controller plane, bypassing standard compositor bottlenecks.
2. **Application & Compositor Layer (`~60Hz` / erratic pacing):** Window animations, inertial scrolling (`NSScrollView`), and `CAMetalLayer` presentation callbacks experience dropped cadences or uneven frame intervals (`~16.6ms` spikes instead of a steady `6.06ms` at 165Hz).

Common root causes investigated with this tool include:
* **Aggressive GPU DVFS (Dynamic Voltage and Frequency Scaling):** Under light UI loads, the GPU remains in a low-power P-state, causing command buffers to miss the tight `6.06ms` vblank window at 5K resolution (`5120×2880` scaled).
* **`CADisplayLink` Screen Migration:** Stale refresh cadence or phase drift when moving windows between an internal ProMotion display (`120Hz`) and an external fixed/VRR display (`165Hz`).
* **DSC / Link Training Overhead:** Display Stream Compression bandwidth transitions affecting `MTLDrawable.presentedTime` regularity.

---

## What This Tool Measures

Unlike synthetic FPS counters that only measure CPU loop ticks, `metal-frame-pacing-bench` records **actual hardware presentation timestamps** via `MTLDrawable.addPresentedHandler`:

* **`CADisplayLink` vs. `presentedTime` Delta:** Measures the real interval (in milliseconds) between physical screen scans.
* **Sub-Pixel Visual Stutter Test:** Renders high-contrast vertical moving bars (UFO-style cadence test) that immediately expose micro-stutter and frame-skipping to the naked eye or a 240fps slow-motion camera.
* **Controllable GPU ALU Stress (`Low / Med / High`):** Dynamically adjusts fragment shader workload (`16` to `4096` iterations) to test whether forcing the GPU into a higher clock state resolves the ~60Hz cadence drop.
* **Screen Change Telemetry:** Automatically hooks into `NSWindow.didChangeScreenNotification` to reset buffers and rebind `CADisplayLink` when dragging the window across monitors.
* **Feedback Assistant JSON Export:** Dumps full per-frame metrics (`P50`, `P95`, `P99`, `StdDev Jitter`, `Dropped Frames > 1.5x`, and `NSScreen` metadata) to your Desktop.

---

## Quick Start

### Requirements
* macOS 15.0+ (Sequoia or later)
* Xcode 16+ or Swift 6.0 Command Line Tools
* Apple Silicon Mac (M1/M2/M3/M4/M5 series)

### Build & Run
```bash
git clone https://github.com<your-username>/metal-frame-pacing-bench.git
cd metal-frame-pacing-bench
swift run -c release
```

---

## Reproduction & Isolation Protocol

Follow these steps to capture clean telemetry for a bug report:

1. **Baseline on Internal Display:**
   * Launch the app on your MacBook's built-in ProMotion display (`120Hz`).
   * Let it run for ~10 seconds at **GPU Load: Low (16)**.
   * Confirm `Measured` stabilizes near `120.0Hz` (`~8.33 ms`).
2. **Migrate to External 5K @ 165Hz Display:**
   * Drag the window onto the external 5K 165Hz monitor.
   * Observe the HUD bar: check if `Advertised` reports `165Hz` while `Measured` fluctuates or drops toward `60–82Hz` (`12–16ms` spikes).
   * Move your mouse cursor across the moving vertical bars to visually contrast the smooth cursor against the jittering Metal surface.
3. **Test the GPU DVFS Hypothesis:**
   * Click **GPU Load: Low (16)** to cycle through **Med (512)** and **High (4096)**.
   * Note whether increasing GPU utilization locks the measured cadence to `165.0Hz` (`~6.06 ms`).
4. **Export Telemetry:**
   * Click **Export JSON Report** to save `frame-pacing-165hz-<timestamp>.json` to your Desktop.

---

## Sample Telemetry Output

```json
{
  "expectedIntervalMs": 6.0606060606060606,
  "gpuStressIterations": 16,
  "maxSpikeMs": 18.21,
  "meanDeltaMs": 9.84,
  "osVersion": "Version 15.x (Build XXXXX)",
  "p50Ms": 6.08,
  "p95Ms": 16.64,
  "p99Ms": 18.12,
  "screen": {
    "backingScaleFactor": 2.0,
    "localizedName": "External 5K Display",
    "maximumFramesPerSecond": 165,
    "nativePixelHeight": 2880,
    "nativePixelWidth": 5120
  },
  "stdDevJitterMs": 4.92
}
```

---

## Reporting Checklist (Apple Feedback Assistant)

When submitting findings using data from this repository, include:
* [ ] **Hardware & OS:** Mac chip variant (e.g., M5 Pro), macOS build number, and display model.
* [ ] **Connection Topology:** Direct Thunderbolt 4/5 cable, USB-C to DP 1.4/2.1, or dock/hub in between.
* [ ] **Display Settings:** Scaled resolution (e.g., *Looks like 2560×1440* vs. *3200×1800*), Variable Refresh Rate (VRR) toggle state, and HDR on/off.
* [ ] **Artifacts:** Exported `.json` report from this tool + a 240fps slow-motion phone recording showing the hardware cursor moving smoothly over the stuttering vertical bar.

---

