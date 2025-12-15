# Local transcription (system + mic)
This repo records two WAV files per session:
- `meeting_<ts>_system.wav` (remote / Teams output)
- `meeting_<ts>_mic.wav` (local / microphone)
For transcription with speaker labels (`remote` vs `local`), the recommended approach is:
1) transcribe each WAV separately with a local ASR engine
2) merge the timestamped transcripts by time into SRT/VTT

## 1) Install whisper.cpp locally (free, runs on-device)
This downloads and builds whisper.cpp under `tools/whisper.cpp`.

```bash
./scripts/setup_whispercpp.sh
```

## 2) Download a model
whisper.cpp uses ggml/gguf model files. Put them somewhere local, for example:
- `tools/whisper.cpp/models/`

(Models are large; this repo does not include them.)

## 3) Transcribe a system+mic pair and produce VTT/SRT
Example:

```bash
./scripts/transcribe_pair.sh \
  --system /Users/dan.rohan/Documents/AudioCapture/meeting_2025-12-13_12-18-11_system.wav \
  --mic /Users/dan.rohan/Documents/AudioCapture/meeting_2025-12-13_12-18-11_mic.wav \
  --model /path/to/ggml-model.bin \
  --out /Users/dan.rohan/Documents/AudioCapture/meeting_2025-12-13_12-18-11_merged.vtt
```

Outputs:
- `system.json` + `mic.json` (intermediate, next to `--out`)
- merged `.vtt` or `.srt` with speaker labels:
  - `remote: ...` from system track
  - `local: ...` from mic track

## Notes
- This is a minimal merge: it sorts segments from both tracks by start time.
- If you want better alignment between tracks (offset correction), we can add an optional `--offset-ms` flag later.