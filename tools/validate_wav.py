#!/usr/bin/env python3

import argparse
import json
import math
import os
import struct
import sys
import wave
from dataclasses import dataclass


@dataclass
class ValidationResult:
    ok: bool
    errors: list
    warnings: list
    info: dict


def read_riff_header(path: str) -> dict:
    # Minimal RIFF/WAV sanity checks (doesn't fully parse chunks)
    with open(path, "rb") as f:
        head = f.read(12)
        if len(head) < 12:
            return {"riff_ok": False, "reason": "file too small for RIFF header"}
        riff, size, wave_id = struct.unpack("<4sI4s", head)
        return {
            "riff": riff.decode("ascii", errors="replace"),
            "wave": wave_id.decode("ascii", errors="replace"),
            "declared_riff_size": int(size),
            "riff_ok": riff == b"RIFF" and wave_id == b"WAVE",
        }


def validate_wav(path: str,
                 expect_sr: int | None,
                 expect_channels: int | None,
                 expect_sampwidth: int | None,
                 min_duration: float | None,
                 max_duration: float | None,
                 silence_threshold: int,
                 max_silence_fraction: float | None,
                 min_rms: float | None) -> ValidationResult:
    errors: list[str] = []
    warnings: list[str] = []

    if not os.path.exists(path):
        return ValidationResult(False, ["file does not exist"], [], {})

    st = os.stat(path)
    info: dict = {
        "path": os.path.abspath(path),
        "file_size_bytes": int(st.st_size),
        "riff": read_riff_header(path),
    }

    try:
        wf = wave.open(path, "rb")
    except Exception as e:
        return ValidationResult(False, [f"wave open failed: {e}"], [], info)

    with wf:
        nch = wf.getnchannels()
        sr = wf.getframerate()
        sw = wf.getsampwidth()
        nframes = wf.getnframes()
        comptype = wf.getcomptype()

        duration = (nframes / sr) if sr > 0 else 0.0

        info.update({
            "channels": int(nch),
            "sample_rate": int(sr),
            "sample_width_bytes": int(sw),
            "num_frames": int(nframes),
            "duration_seconds": float(duration),
            "comptype": comptype,
        })

        if info["riff"].get("riff_ok") is False:
            errors.append(f"invalid RIFF/WAVE header: {info['riff']}")

        if expect_sr is not None and sr != expect_sr:
            errors.append(f"sample_rate expected {expect_sr} but got {sr}")

        if expect_channels is not None and nch != expect_channels:
            errors.append(f"channels expected {expect_channels} but got {nch}")

        if expect_sampwidth is not None and sw != expect_sampwidth:
            errors.append(f"sample_width_bytes expected {expect_sampwidth} but got {sw}")

        if comptype != "NONE":
            errors.append(f"unexpected compression type: {comptype}")

        if min_duration is not None and duration < min_duration:
            errors.append(f"duration too short: {duration:.3f}s < {min_duration:.3f}s")

        if max_duration is not None and duration > max_duration:
            errors.append(f"duration too long: {duration:.3f}s > {max_duration:.3f}s")

        if nframes == 0:
            errors.append("no audio frames")
            return ValidationResult(False, errors, warnings, info)

        # Compute basic non-silence telemetry.
        # Assumes 16-bit PCM for RMS/peak computations.
        if sw != 2:
            warnings.append("non-16-bit PCM: skipping RMS/silence analysis")
            return ValidationResult(len(errors) == 0, errors, warnings, info)

        # Chunked read for memory safety.
        chunk_frames = 48000  # ~1s
        total_samples = 0
        sumsq = 0.0
        peak = 0
        silent = 0

        wf.rewind()
        while True:
            frames = wf.readframes(chunk_frames)
            if not frames:
                break
            # 16-bit little-endian signed
            count = len(frames) // 2
            samples = struct.unpack("<" + "h" * count, frames)
            for v in samples:
                av = abs(v)
                if av > peak:
                    peak = av
                if av <= silence_threshold:
                    silent += 1
                sumsq += float(v) * float(v)
            total_samples += count

        rms = math.sqrt(sumsq / total_samples) if total_samples > 0 else 0.0
        silence_fraction = (silent / total_samples) if total_samples > 0 else 1.0

        info.update({
            "analysis": {
                "rms": rms,
                "peak": int(peak),
                "silence_threshold": int(silence_threshold),
                "silence_fraction": float(silence_fraction),
            }
        })

        if min_rms is not None and rms < min_rms:
            errors.append(f"rms too low (likely silent): {rms:.1f} < {min_rms:.1f}")

        if max_silence_fraction is not None and silence_fraction > max_silence_fraction:
            errors.append(f"silence_fraction too high: {silence_fraction:.3f} > {max_silence_fraction:.3f}")

    return ValidationResult(len(errors) == 0, errors, warnings, info)


def main() -> int:
    ap = argparse.ArgumentParser(description="Validate WAV file format + basic non-silence metrics")
    ap.add_argument("--wav", required=True, help="Path to .wav")
    ap.add_argument("--json", default="", help="Write JSON report to this path")

    ap.add_argument("--expect-sr", type=int, default=48000)
    ap.add_argument("--expect-channels", type=int, default=2)
    ap.add_argument("--expect-sampwidth", type=int, default=2, help="Bytes per sample (2 => 16-bit)")

    ap.add_argument("--min-duration", type=float, default=1.0)
    ap.add_argument("--max-duration", type=float, default=3600.0)

    ap.add_argument("--silence-threshold", type=int, default=200, help="abs(sample) <= threshold treated as silent")
    ap.add_argument("--max-silence-fraction", type=float, default=0.98)
    ap.add_argument("--min-rms", type=float, default=50.0)

    args = ap.parse_args()

    res = validate_wav(
        path=args.wav,
        expect_sr=args.expect_sr,
        expect_channels=args.expect_channels,
        expect_sampwidth=args.expect_sampwidth,
        min_duration=args.min_duration,
        max_duration=args.max_duration,
        silence_threshold=args.silence_threshold,
        max_silence_fraction=args.max_silence_fraction,
        min_rms=args.min_rms,
    )

    payload = {
        "ok": res.ok,
        "errors": res.errors,
        "warnings": res.warnings,
        "info": res.info,
    }

    if args.json:
        os.makedirs(os.path.dirname(os.path.abspath(args.json)), exist_ok=True)
        with open(args.json, "w", encoding="utf-8") as f:
            json.dump(payload, f, indent=2, sort_keys=True)

    # Human readable summary
    if res.ok:
        print("OK")
    else:
        print("FAIL")
        for e in res.errors:
            print(f"- {e}")

    return 0 if res.ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
