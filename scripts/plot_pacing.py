#!/usr/bin/env python3
"""
plot_pacing.py
Generates publication-ready frame pacing & jitter comparison charts from
metal-frame-pacing-bench JSON telemetry reports.

Usage:
    python3 scripts/plot_pacing.py report_internal.json report_external_165hz.json -o pacing_comparison.png
"""

import argparse
import json
from pathlib import Path
import matplotlib.pyplot as plt
import numpy as np


def load_report(file_path: Path) -> dict:
    with open(file_path, "r", encoding="utf-8") as f:
        return json.load(f)


def build_label(report: dict, fallback_name: str) -> str:
    screen = report.get("screen", {})
    name = screen.get("localizedName", fallback_name)
    max_hz = screen.get("maximumFramesPerSecond", 0)
    stress = report.get("gpuStressIterations", 0)
    p99 = report.get("p99Ms", 0.0)
    return f"{name} ({max_hz}Hz | GPU:{stress} | P99:{p99:.1f}ms)"


def plot_reports(report_paths: list[Path], output_path: Path, max_frames: int) -> None:
    plt.style.use("dark_background")
    fig, (ax_time, ax_box) = plt.subplots(
        2, 1, figsize=(12, 8), gridspec_kw={"height_ratios": [2.2, 1]}
    )
    fig.patch.set_facecolor("#0d1117")
    for ax in (ax_time, ax_box):
        ax.set_facecolor("#161b22")
        ax.grid(True, linestyle="--", alpha=0.25, color="#8b949e")

    palette = ["#00f2be", "#ff5940", "#58a6ff", "#d2a8ff"]
    box_data = []
    box_labels = []

    for idx, path in enumerate(report_paths):
        report = load_report(path)
        samples = report.get("samples", [])[1 : max_frames + 1]  # Skip first frame delta=0
        if not samples:
            print(f"Warning: No valid frame samples in {path}")
            continue

        deltas = np.array([s["deltaMs"] for s in samples], dtype=float)
        frames = np.arange(len(deltas))
        color = palette[idx % len(palette)]
        label = build_label(report, path.stem)

        ax_time.plot(
            frames,
            deltas,
            label=label,
            color=color,
            linewidth=1.3,
            alpha=0.9,
        )

        # Plot expected target interval line for each unique refresh rate
        expected_ms = report.get("expectedIntervalMs", 0.0)
        if expected_ms > 0:
            ax_time.axhline(
                expected_ms,
                color=color,
                linestyle=":",
                linewidth=1.0,
                alpha=0.5,
            )

        box_data.append(deltas)
        box_labels.append(
            f"{report.get('screen', {}).get('localizedName', path.stem)}\n"
            f"({report.get('screen', {}).get('maximumFramesPerSecond', '?')}Hz, Load {report.get('gpuStressIterations', '?')})"
        )

    # Reference 60Hz stutter threshold line (16.67 ms)
    ax_time.axhline(
        16.67,
        color="#f85149",
        linestyle="--",
        linewidth=1.2,
        alpha=0.75,
        label="60Hz Cadence Threshold (16.67 ms)",
    )

    ax_time.set_title(
        "CAMetalDrawable Presentation Delta (Frame-to-Frame Interval)",
        fontsize=13,
        fontweight="bold",
        color="#f0f6fc",
        pad=12,
    )
    ax_time.set_xlabel("Frame Index", fontsize=10, color="#c9d1d9")
    ax_time.set_ylabel("Presentation Delta (ms)", fontsize=10, color="#c9d1d9")
    ax_time.set_ylim(bottom=0)
    ax_time.legend(loc="upper right", frameon=True, facecolor="#0d1117", edgecolor="#30363d", fontsize=9)

    # Bottom panel: Horizontal Boxplot showing jitter spread & outliers
    bp = ax_box.boxplot(
        box_data,
        vert=False,
        patch_artist=True,
        labels=box_labels,
        showfliers=True,
        flierprops=dict(marker="o", markersize=3, alpha=0.5, markeredgecolor="#8b949e"),
        medianprops=dict(color="#ffffff", linewidth=1.8),
    )

    for patch, color in zip(bp["boxes"], palette):
        patch.set_facecolor(color)
        patch.set_alpha(0.6)
        patch.set_edgecolor(color)

    ax_box.axvline(16.67, color="#f85149", linestyle="--", linewidth=1.2, alpha=0.75)
    ax_box.set_title(
        "Frame Interval Distribution & Jitter Outliers (Lower & Tighter = Smoother)",
        fontsize=11,
        fontweight="bold",
        color="#f0f6fc",
        pad=10,
    )
    ax_box.set_xlabel("Frame Delta (ms)", fontsize=10, color="#c9d1d9")
    ax_box.tick_params(axis="y", labelsize=9, colors="#c9d1d9")

    plt.tight_layout()
    plt.savefig(output_path, dpi=200, facecolor=fig.get_facecolor())
    print(f"Saved chart to {output_path}")


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Plot frame pacing telemetry exported by metal-frame-pacing-bench."
    )
    parser.add_argument(
        "reports",
        nargs="+",
        type=Path,
        help="One or more exported .json telemetry files.",
    )
    parser.add_argument(
        "-o",
        "--output",
        type=Path,
        default=Path("pacing_comparison.png"),
        help="Output PNG file path (default: pacing_comparison.png).",
    )
    parser.add_argument(
        "--max-frames",
        type=int,
        default=400,
        help="Maximum number of frames to plot on the timeline (default: 400).",
    )
    args = parser.parse_args()
    plot_reports(args.reports, args.output, args.max_frames)


if __name__ == "__main__":
    main()
