#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

AUDIOCAPTURE_BIN="$ROOT_DIR/build/audiocapture"
AUDIOTONE_APP="$ROOT_DIR/build/AudioTone.app"
AUDIOTONE_BIN="$AUDIOTONE_APP/Contents/MacOS/AudioTone"
VALIDATOR="$ROOT_DIR/tools/validate_wav.py"

BUNDLE_ID_TONE="com.audiocapture.audiotone"

TS="$(date +%Y-%m-%d_%H-%M-%S)"
RESULTS_DIR="$ROOT_DIR/build/test-results/$TS"
mkdir -p "$RESULTS_DIR"

log() { echo "[$(date +%H:%M:%S)] $*"; }

require_file() {
  if [[ ! -f "$1" ]]; then
    echo "Missing required file: $1" >&2
    exit 2
  fi
}

require_file "$VALIDATOR"

log "Results dir: $RESULTS_DIR"

log "Building audiocapture (SwiftPM + optional signing)"
"$ROOT_DIR/scripts/build-and-sign.sh" >/dev/null

log "Building AudioTone.app synthetic source"
"$ROOT_DIR/scripts/build-audiotone-app.sh" >/dev/null

require_file "$AUDIOCAPTURE_BIN"
require_file "$AUDIOTONE_BIN"

log "Preflight permissions"
set +e
"$AUDIOCAPTURE_BIN" --check-permissions >"$RESULTS_DIR/permissions.txt" 2>&1
perm_ec=$?
set -e
if [[ $perm_ec -eq 10 ]]; then
  log "Screen Recording permission is missing; see $RESULTS_DIR/permissions.txt"
  log "Run: ./scripts/first-run-permissions.sh (then re-run this harness)"
  exit 10
fi

MIC_GRANTED=0
if grep -q "Microphone: granted" "$RESULTS_DIR/permissions.txt"; then
  MIC_GRANTED=1
fi

run_and_validate() {
  local mode="$1"           # foreground|launchagent
  local out_dir="$2"
  local duration="$3"

  mkdir -p "$out_dir"

  log "[$mode] starting AudioTone for ${duration}s"
  "$AUDIOTONE_BIN" --run-for-seconds "$duration" --frequency 440 --amplitude 0.35 &
  tone_pid=$!

  if [[ "$mode" == "foreground" ]]; then
    log "[$mode] running audiocapture for ${duration}s"
    "$AUDIOCAPTURE_BIN" \
      --target-bundle-id "$BUNDLE_ID_TONE" \
      --run-for-seconds "$duration" \
      --output-dir "$out_dir" \
      >"$out_dir/audiocapture.stdout" 2>"$out_dir/audiocapture.stderr" &
    cap_pid=$!

    # Light telemetry snapshot
    sleep 1
    ps -o pid,%cpu,rss,command -p "$cap_pid" >"$out_dir/ps_snapshot.txt" 2>/dev/null || true

    wait "$cap_pid" || true
  else
    # LaunchAgent run (unique label)
    label="com.audiocapture.daemon.test.$TS"
    plist="$out_dir/$label.plist"

    cat >"$plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$label</string>
  <key>ProgramArguments</key>
  <array>
    <string>$AUDIOCAPTURE_BIN</string>
    <string>--target-bundle-id</string>
    <string>$BUNDLE_ID_TONE</string>
    <string>--run-for-seconds</string>
    <string>$duration</string>
    <string>--output-dir</string>
    <string>$out_dir</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <false/>
  <key>ProcessType</key>
  <string>Interactive</string>
  <key>StandardOutPath</key>
  <string>$out_dir/launchagent.stdout</string>
  <key>StandardErrorPath</key>
  <string>$out_dir/launchagent.stderr</string>
</dict>
</plist>
PLIST

    plutil -lint "$plist" >/dev/null

    uid="$(id -u)"

    log "[$mode] launchctl bootstrap gui/$uid $plist"
    launchctl bootstrap "gui/$uid" "$plist" >/dev/null

    # Wait for the job to run and exit
    sleep "$((duration + 2))"

    # Best-effort cleanup (ignore errors)
    launchctl bootout "gui/$uid/$label" >/dev/null 2>&1 || true
  fi

  wait "$tone_pid" || true

  # Discover output wavs
  sys_wav="$(ls -1 "$out_dir"/*_system.wav 2>/dev/null | head -n 1 || true)"
  mic_wav="$(ls -1 "$out_dir"/*_mic.wav 2>/dev/null | head -n 1 || true)"

  if [[ -z "$sys_wav" ]]; then
    echo "FAIL: missing system wav" >"$out_dir/validate_system.txt"
    return 1
  fi

  # System track should be non-silent (tone)
  python3 "$VALIDATOR" --wav "$sys_wav" --json "$out_dir/system.validation.json" --min-duration 1 --max-duration 120 --min-rms 200 --max-silence-fraction 0.90 \
    >"$out_dir/validate_system.txt" 2>&1 || true

  sys_ok=0
  if grep -q "^OK$" "$out_dir/validate_system.txt"; then
    sys_ok=1
  fi

  mic_ok=1
  if [[ $MIC_GRANTED -eq 1 ]]; then
    if [[ -z "$mic_wav" ]]; then
      mic_ok=0
      echo "FAIL: missing mic wav (mic permission granted)" >"$out_dir/validate_mic.txt"
    else
      # Mic may be silent during automation; validate format/duration only.
      python3 "$VALIDATOR" --wav "$mic_wav" --json "$out_dir/mic.validation.json" --min-duration 1 --max-duration 120 --min-rms 0 --max-silence-fraction 1.0 \
        >"$out_dir/validate_mic.txt" 2>&1 || true
      if ! grep -q "^OK$" "$out_dir/validate_mic.txt"; then
        mic_ok=0
      fi
    fi
  fi

  if [[ $sys_ok -eq 1 && $mic_ok -eq 1 ]]; then
    return 0
  fi
  return 1
}

DURATION=6

FG_DIR="$RESULTS_DIR/foreground"
LA_DIR="$RESULTS_DIR/launchagent"

log "Running foreground capture test"
set +e
run_and_validate foreground "$FG_DIR" "$DURATION"
fg_ec=$?
set -e

log "Running LaunchAgent capture test"
set +e
run_and_validate launchagent "$LA_DIR" "$DURATION"
la_ec=$?
set -e

# Summary report
ok_overall=0
if [[ $fg_ec -eq 0 && $la_ec -eq 0 ]]; then
  ok_overall=1
fi

cat >"$RESULTS_DIR/report.json" <<JSON
{
  "ok": $ok_overall,
  "timestamp": "$TS",
  "permissions": {
    "screen_required": true,
    "mic_granted": $MIC_GRANTED
  },
  "foreground": {
    "ok": $( [[ $fg_ec -eq 0 ]] && echo 1 || echo 0 ),
    "dir": "$FG_DIR"
  },
  "launchagent": {
    "ok": $( [[ $la_ec -eq 0 ]] && echo 1 || echo 0 ),
    "dir": "$LA_DIR"
  }
}
JSON

json_get() {
  # usage: json_get <path> <python_expr>
  local p="$1"
  local expr="$2"
  if [[ ! -f "$p" ]]; then
    echo ""
    return 0
  fi
  python3 -c "import json; d=json.load(open('$p')); print($expr)" 2>/dev/null || true
}

fg_rms="$(json_get "$FG_DIR/system.validation.json" "d.get('info',{}).get('analysis',{}).get('rms','')")"
la_rms="$(json_get "$LA_DIR/system.validation.json" "d.get('info',{}).get('analysis',{}).get('rms','')")"
fg_sil="$(json_get "$FG_DIR/system.validation.json" "d.get('info',{}).get('analysis',{}).get('silence_fraction','')")"
la_sil="$(json_get "$LA_DIR/system.validation.json" "d.get('info',{}).get('analysis',{}).get('silence_fraction','')")"

cat >"$RESULTS_DIR/report.md" <<MD
# Audio Capture Spike Test Report

Timestamp: $TS

## Permissions
- Screen Recording required: yes
- Microphone granted: $( [[ $MIC_GRANTED -eq 1 ]] && echo yes || echo no )

## Foreground run
- Result: $( [[ $fg_ec -eq 0 ]] && echo PASS || echo FAIL )
- Artifacts: $FG_DIR
- System metrics: rms=$fg_rms silence_fraction=$fg_sil

## LaunchAgent run
- Result: $( [[ $la_ec -eq 0 ]] && echo PASS || echo FAIL )
- Artifacts: $LA_DIR
- System metrics: rms=$la_rms silence_fraction=$la_sil

## Foreground vs LaunchAgent comparison
- Δ rms: (launchagent - foreground)
- Δ silence_fraction: (launchagent - foreground)

## Notes
- System track is validated for non-silence using the synthetic tone source.
- Mic track (if enabled) is validated for WAV correctness only; it may be silent during automation.
MD

log "Done. Summary: $RESULTS_DIR/report.md"
if [[ $ok_overall -eq 1 ]]; then
  exit 0
else
  exit 1
fi
