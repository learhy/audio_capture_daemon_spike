#!/usr/bin/env python3
"""Merge two timestamped ASR transcripts into a single caption file (SRT or VTT).

Intended use:
- system/remote track => speaker "remote"
- mic/local track => speaker "local"

Inputs are expected to be Whisper-style JSON or whisper.cpp JSON output.
We try to be permissive about schema.

Examples:
  python transcription/merge_captions.py \
    --system system.json --mic mic.json --out merged.vtt --format vtt

  python transcription/merge_captions.py \
    --system system.json --mic mic.json --out merged.srt --format srt
"""

from __future__ import annotations

import argparse
import json
import math
from dataclasses import dataclass
from typing import Any, Iterable, Literal
import difflib
import re


CaptionFormat = Literal["srt", "vtt"]


@dataclass(frozen=True)
class Segment:
    start: float
    end: float
    speaker: str
    text: str


def _coerce_float(v: Any) -> float:
    if v is None:
        raise ValueError("missing time")
    if isinstance(v, (int, float)):
        return float(v)
    if isinstance(v, str):
        return float(v)
    raise TypeError(f"unsupported time type: {type(v)}")


def _time_to_seconds(obj: dict, key: str) -> float:
    # Prefer WhisperX/Whisper: start/end in seconds
    if key in obj:
        return _coerce_float(obj[key])

    # whisper.cpp: t0/t1 in 10ms units (centiseconds)
    if key == "start" and "t0" in obj:
        return _coerce_float(obj["t0"]) / 100.0
    if key == "end" and "t1" in obj:
        return _coerce_float(obj["t1"]) / 100.0

    # Some formats: start_ms / end_ms
    if key == "start" and "start_ms" in obj:
        return _coerce_float(obj["start_ms"]) / 1000.0
    if key == "end" and "end_ms" in obj:
        return _coerce_float(obj["end_ms"]) / 1000.0

    raise KeyError(f"no usable time fields for {key} in segment")


def _normalize_text(t: str) -> str:
    # Keep it simple; VTT/SRT generally fine with single-line text.
    t = t.replace("\n", " ")
    return " ".join(t.split()).strip()


def load_segments(path: str, speaker: str) -> list[Segment]:
    with open(path, "r", encoding="utf-8") as f:
        data = json.load(f)

    out: list[Segment] = []

    # Schema A: Whisper / WhisperX style: top-level "segments": [{start,end,text}, ...]
    segs = data.get("segments") if isinstance(data, dict) else None
    if isinstance(segs, list):
        for s in segs:
            if not isinstance(s, dict):
                continue

            text = s.get("text")
            if not isinstance(text, str):
                continue

            start = _time_to_seconds(s, "start")
            end = _time_to_seconds(s, "end")
            if end <= start:
                continue

            out.append(
                Segment(
                    start=start,
                    end=end,
                    speaker=speaker,
                    text=_normalize_text(text),
                )
            )

        return out

    # Schema B: whisper.cpp JSON: top-level "transcription":
    # [{"offsets": {"from": ms, "to": ms}, "text": "..."}, ...]
    if isinstance(data, dict) and isinstance(data.get("transcription"), list):
        for s in data["transcription"]:
            if not isinstance(s, dict):
                continue

            text = s.get("text")
            if not isinstance(text, str):
                continue

            offsets = s.get("offsets")
            if not isinstance(offsets, dict):
                continue

            if "from" not in offsets or "to" not in offsets:
                continue

            start = _coerce_float(offsets["from"]) / 1000.0
            end = _coerce_float(offsets["to"]) / 1000.0
            if end <= start:
                continue

            out.append(
                Segment(
                    start=start,
                    end=end,
                    speaker=speaker,
                    text=_normalize_text(text),
                )
            )

        return out

    raise ValueError(
        f"{path}: unsupported JSON schema; expected 'segments' list or whisper.cpp 'transcription' list"
    )


def fmt_srt_time(seconds: float) -> str:
    # SRT: HH:MM:SS,mmm
    ms = max(0, int(round(seconds * 1000.0)))
    hh = ms // 3_600_000
    mm = (ms % 3_600_000) // 60_000
    ss = (ms % 60_000) // 1000
    mmm = ms % 1000
    return f"{hh:02d}:{mm:02d}:{ss:02d},{mmm:03d}"


def fmt_vtt_time(seconds: float) -> str:
    # VTT: HH:MM:SS.mmm (hours optional, but we always include)
    ms = max(0, int(round(seconds * 1000.0)))
    hh = ms // 3_600_000
    mm = (ms % 3_600_000) // 60_000
    ss = (ms % 60_000) // 1000
    mmm = ms % 1000
    return f"{hh:02d}:{mm:02d}:{ss:02d}.{mmm:03d}"


def _is_blank(text: str) -> bool:
    t = _normalize_text(text).strip().lower()
    return t in {"[blank_audio]", "[ blank_audio ]"}


def _norm_for_compare(text: str) -> str:
    t = _normalize_text(text).lower().strip()
    # Remove quotes and most punctuation so minor formatting differences don't block matches.
    t = t.replace("\"", "").replace("'", "")
    t = re.sub(r"[^a-z0-9\s]", " ", t)
    t = re.sub(r"\s+", " ", t).strip()
    return t


def _similar(a: str, b: str) -> float:
    if not a or not b:
        return 0.0
    return difflib.SequenceMatcher(a=a, b=b).ratio()


def _overlap_seconds(a: Segment, b: Segment) -> float:
    return max(0.0, min(a.end, b.end) - max(a.start, b.start))


def _collapse_repeats(segs: list[Segment], max_gap_s: float = 0.35, min_sim: float = 0.98) -> list[Segment]:
    """Collapse immediate repeats within the same speaker (e.g. repeated 1s chunks)."""
    if not segs:
        return segs

    out: list[Segment] = []
    prev = segs[0]
    prev_norm = _norm_for_compare(prev.text)

    for cur in segs[1:]:
        if cur.speaker == prev.speaker:
            gap = cur.start - prev.end
            cur_norm = _norm_for_compare(cur.text)
            if gap <= max_gap_s and _similar(prev_norm, cur_norm) >= min_sim:
                # Extend previous segment.
                prev = Segment(start=prev.start, end=max(prev.end, cur.end), speaker=prev.speaker, text=prev.text)
                continue

        out.append(prev)
        prev = cur
        prev_norm = _norm_for_compare(prev.text)

    out.append(prev)
    return out


def merge_segments(system: list[Segment], mic: list[Segment]) -> list[Segment]:
    # Drop blank markers early.
    system = [s for s in system if not _is_blank(s.text)]
    mic = [s for s in mic if not _is_blank(s.text)]

    # Collapse obvious repeats on each track.
    system = _collapse_repeats(sorted(system, key=lambda s: (s.start, s.end)))
    mic = _collapse_repeats(sorted(mic, key=lambda s: (s.start, s.end)))

    # Cross-track de-duplication policy (A): prefer remote/system over local/mic.
    # If a local segment overlaps a remote segment and text is very similar, drop local.
    remote = system
    local = mic

    remote_norm = [(_norm_for_compare(s.text), s) for s in remote]

    def is_leak(local_seg: Segment) -> bool:
        ln = _norm_for_compare(local_seg.text)
        if not ln:
            return False
        for rn, rseg in remote_norm:
            # Quick reject by time overlap.
            ov = _overlap_seconds(local_seg, rseg)
            if ov <= 0.0:
                continue

            # Require meaningful overlap.
            min_dur = min(local_seg.end - local_seg.start, rseg.end - rseg.start)
            if ov < min(0.6, 0.5 * min_dur):
                continue

            # Require high text similarity.
            if _similar(ln, rn) >= 0.90:
                return True

        return False

    local = [s for s in local if not is_leak(s)]

    merged = remote + local
    merged.sort(key=lambda s: (s.start, s.end))

    # Collapse repeats again after merging (helps when same sentence appears multiple times on remote).
    merged = _collapse_repeats(merged, max_gap_s=0.35, min_sim=0.98)
    return merged


def write_captions(segments: Iterable[Segment], out_path: str, fmt: CaptionFormat) -> None:
    lines: list[str] = []

    if fmt == "vtt":
        lines.append("WEBVTT")
        lines.append("")

    for idx, s in enumerate(segments, start=1):
        if fmt == "srt":
            lines.append(str(idx))
            lines.append(f"{fmt_srt_time(s.start)} --> {fmt_srt_time(s.end)}")
            lines.append(f"{s.speaker}: {s.text}")
            lines.append("")
        else:
            # VTT prefers blank line separation; cue identifiers optional.
            lines.append(f"{fmt_vtt_time(s.start)} --> {fmt_vtt_time(s.end)}")
            lines.append(f"{s.speaker}: {s.text}")
            lines.append("")

    with open(out_path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines).rstrip() + "\n")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--system", required=True, help="Path to system/remote JSON transcript")
    ap.add_argument("--mic", required=True, help="Path to mic/local JSON transcript")
    ap.add_argument("--out", required=True, help="Output caption path (.srt or .vtt)")
    ap.add_argument("--format", choices=["srt", "vtt"], default=None)
    args = ap.parse_args()

    out_fmt: CaptionFormat
    if args.format:
        out_fmt = args.format
    else:
        if args.out.lower().endswith(".srt"):
            out_fmt = "srt"
        elif args.out.lower().endswith(".vtt"):
            out_fmt = "vtt"
        else:
            raise SystemExit("--format required when --out does not end with .srt/.vtt")

    system_segs = load_segments(args.system, speaker="remote")
    mic_segs = load_segments(args.mic, speaker="local")

    merged = merge_segments(system_segs, mic_segs)
    write_captions(merged, args.out, out_fmt)


if __name__ == "__main__":
    main()
