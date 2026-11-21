#!/usr/bin/env python3
"""Compare the working tree's Metal renderer to a Git revision on this Mac."""
import argparse
import hashlib
import json
from pathlib import Path
import statistics
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]
SOURCES = (
    "Sources/Controls/WallpaperSettings.swift",
    "Sources/Renderer/FluidFrame.swift",
    "Sources/Renderer/FluidSolver.swift",
    "Resources/Fluid.metal",
)
PRESETS = ("eco", "balanced", "high")


def build(output, version, revision):
    directory = output / version
    directory.mkdir()
    paths = []
    for rel in SOURCES:
        data = ((ROOT / rel).read_bytes() if version == "current" else
                subprocess.check_output(["git", "-C", ROOT, "show", f"{revision}:{rel}"]))
        path = directory / Path(rel).name
        path.write_bytes(data)
        paths.append(path)
    subprocess.run(["xcrun", "swiftc", "-swift-version", "5", "-O", "-whole-module-optimization",
                    *paths[:-1], ROOT / "Tests/RenderBenchmark.swift", "-o", directory / "compare"],
                   check=True)
    return {path.name: hashlib.sha256(path.read_bytes()).hexdigest() for path in paths}


def command(output, version, phase):
    directory = output / version
    return [directory / "compare", directory / "Fluid.metal", phase]


def hashes(output, version):
    target = output / f"{version}-hashes.jsonl"
    with target.open("w") as stream:
        subprocess.run(command(output, version, "quality"), stdout=stream, check=True)
    rows = [json.loads(line) for line in target.read_text().splitlines()]
    return {(r["preset"], r["effects"], r["frame"]): r["sha256"] for r in rows}


def paired_timing(output, frames, pair):
    versions = ["baseline", "current"]
    children = {}
    rows = {version: [] for version in versions}

    def ready(version):
        for line in children[version].stdout:
            if line.strip() == "READY":
                return True
            rows[version].append(json.loads(line))
        return False

    try:
        for version in versions:
            args = command(output, version, "benchmark") + [str(frames), "interleave"]
            if pair % 2:
                args.append("reverse")
            children[version] = subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                                 text=True, bufsize=1)
        if not all(ready(version) for version in versions):
            raise RuntimeError("Failed to initialize both Metal processes")
        # Alternating short batches limit bias from clock-rate and other foreground-load changes.
        batch = 0
        while True:
            states = []
            for version in (versions if (pair + batch) % 2 == 0 else reversed(versions)):
                writer = children[version].stdin
                writer.write("go\n")
                writer.flush()
                states.append(ready(version))
            if states == [False, False]:
                break
            if not all(states):
                raise RuntimeError("Renderer processes ended at different frames")
            batch += 1
        for version, process in children.items():
            if process.wait() != 0 or len(rows[version]) != len(PRESETS):
                raise RuntimeError(f"Incomplete timings from {version}")
            filename = output / f"round-{pair+1}-{version}.jsonl"
            filename.write_text("".join(json.dumps(record) + "\n" for record in rows[version]))
    finally:
        for process in children.values():
            if process.poll() is None:
                process.terminate()
            process.wait()
    return {version: {r["preset"]: r for r in records} for version, records in rows.items()}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--baseline", default="v0.2.0", help="Git revision (default v0.2.0)")
    parser.add_argument("--pairs", default=6, type=int, help="Alternating rounds (default 6)")
    parser.add_argument("--frames", default=1200, type=int, help="Frames per preset per round (default 1200)")
    options = parser.parse_args()
    if options.pairs < 1 or options.frames <= 40:
        parser.error("use at least one pair and more than 40 frames to allow warm-up")
    revision = subprocess.check_output(
        ["git", "-C", ROOT, "rev-parse", "--verify", "--end-of-options", f"{options.baseline}^{{commit}}"],
        text=True).strip()
    build_directory = ROOT / "build"
    build_directory.mkdir(exist_ok=True)
    output = Path(tempfile.mkdtemp(prefix="renderer-comparison-", dir=build_directory))
    print(f"Raw results and source snapshots: {output}", flush=True)
    versions = ("baseline", "current")
    manifest = {v: build(output, v, revision) for v in versions}
    manifest["baseline_commit"] = revision
    (output / "sources.json").write_text(json.dumps(manifest, indent=2) + "\n")
    baseline, current = [hashes(output, v) for v in versions]
    mismatches = sorted(k for k in baseline.keys() | current.keys() if baseline.get(k) != current.get(k))
    if len(baseline) != 84 or mismatches:
        raise SystemExit(f"Quality check failed. {len(baseline)} baseline images, differences: {mismatches}")
    print(f"Matched {len(baseline)} native-resolution 3024×1964 BGRA frame hashes.", flush=True)
    trials = []
    for pair in range(options.pairs):
        trials.append(paired_timing(output, options.frames, pair))
        print(f"Completed {pair + 1} / {options.pairs} paired rounds.", flush=True)
    print("Milliseconds per frame, median of round medians. Negative change means faster.")
    print("Preset      Metric               Baseline     Current    Paired change")
    for preset in PRESETS:
        for metric in ("gpu_ms", "encode_cpu_ms"):
            base = [run["baseline"][preset][metric]["p50"] for run in trials]
            new = [run["current"][preset][metric]["p50"] for run in trials]
            ratios = [100 * (n / b - 1) for b, n in zip(base, new)]
            print(f"{preset:<11} {metric:<18} {statistics.median(base):>8.4f}    "
                  f"{statistics.median(new):>8.4f} {statistics.median(ratios):>12.2f}%")


if __name__ == "__main__":
    main()
