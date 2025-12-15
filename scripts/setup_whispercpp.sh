#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TOOLS_DIR="$ROOT_DIR/tools"
WHISPERCPP_DIR="$TOOLS_DIR/whisper.cpp"

mkdir -p "$TOOLS_DIR"

if [[ ! -d "$WHISPERCPP_DIR/.git" ]]; then
  echo "Cloning whisper.cpp into $WHISPERCPP_DIR"
  git clone https://github.com/ggerganov/whisper.cpp "$WHISPERCPP_DIR"
else
  echo "whisper.cpp already present at $WHISPERCPP_DIR"
fi

echo "Building whisper.cpp (Release)"
make -C "$WHISPERCPP_DIR" clean
make -C "$WHISPERCPP_DIR" -j

echo "Done. Binary should be at: $WHISPERCPP_DIR/main"