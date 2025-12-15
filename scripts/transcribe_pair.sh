#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WHISPERCPP_BIN="$ROOT_DIR/tools/whisper.cpp/main"
MERGER="$ROOT_DIR/transcription/merge_captions.py"

if [[ ! -x "$WHISPERCPP_BIN" ]]; then
  echo "Missing whisper.cpp binary at: $WHISPERCPP_BIN" >&2
  echo "Run: $ROOT_DIR/scripts/setup_whispercpp.sh" >&2
  exit 1
fi

if [[ ! -f "$MERGER" ]]; then
  echo "Missing merge script at: $MERGER" >&2
  exit 1
fi

usage() {
  cat <<EOF
Usage:
  $0 --system /path/to/*_system.wav --mic /path/to/*_mic.wav --model /path/to/model.bin [--out merged.vtt|merged.srt]

Notes:
- Produces intermediate JSON files next to the output.
- Speaker labels:
  - system => remote
  - mic    => local
EOF
}

SYSTEM_WAV=""
MIC_WAV=""
MODEL=""
OUT=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --system) SYSTEM_WAV="$2"; shift 2;;
    --mic) MIC_WAV="$2"; shift 2;;
    --model) MODEL="$2"; shift 2;;
    --out) OUT="$2"; shift 2;;
    -h|--help) usage; exit 0;;
    *) echo "Unknown arg: $1"; usage; exit 1;;
  esac
done

if [[ -z "$SYSTEM_WAV" || -z "$MIC_WAV" || -z "$MODEL" ]]; then
  usage
  exit 1
fi

if [[ -z "$OUT" ]]; then
  # Default next to system file
  base_dir="$(cd "$(dirname "$SYSTEM_WAV")" && pwd)"
  OUT="$base_dir/merged.vtt"
fi

OUT_DIR="$(cd "$(dirname "$OUT")" && pwd)"
mkdir -p "$OUT_DIR"

system_json="$OUT_DIR/system.json"
mic_json="$OUT_DIR/mic.json"

echo "Transcribing system => $system_json"
"$WHISPERCPP_BIN" \
  -m "$MODEL" \
  -f "$SYSTEM_WAV" \
  --output-json \
  --output-file "$OUT_DIR/system" \
  --max-context 0 \
  --no-timestamps false

echo "Transcribing mic => $mic_json"
"$WHISPERCPP_BIN" \
  -m "$MODEL" \
  -f "$MIC_WAV" \
  --output-json \
  --output-file "$OUT_DIR/mic" \
  --max-context 0 \
  --no-timestamps false

# whisper.cpp writes system.json as <output-file>.json
system_json="$OUT_DIR/system.json"
mic_json="$OUT_DIR/mic.json"

fmt=""
if [[ "$OUT" == *.srt ]]; then
  fmt="srt"
elif [[ "$OUT" == *.vtt ]]; then
  fmt="vtt"
else
  echo "Output must end in .srt or .vtt" >&2
  exit 1
fi

echo "Merging into $OUT"
python3 "$MERGER" --system "$system_json" --mic "$mic_json" --out "$OUT" --format "$fmt"

echo "Done: $OUT"