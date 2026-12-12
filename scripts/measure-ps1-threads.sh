#!/bin/sh
# Records a short os_signpost + Time Profiler trace against the running
# romm-tv process on the Apple TV, for before/after measurements of #281
# (PS1 GPU/SPU thread rendering).
#
# Never launches the app (red frame on the TV, see DeviceHub notes); romm-tv
# must already be running and a PS1 game already in motion before this runs.
# Cabinet's method: let the attract-mode demo (e.g. Crash Bandicoot 2) run
# rather than hand-played input, so two recordings are directly comparable.
#
# Usage: scripts/measure-ps1-threads.sh <label> [seconds]
#   scripts/measure-ps1-threads.sh before 60
#   scripts/measure-ps1-threads.sh after 60
#
# Output: measurements/<label>-<timestamp>.trace (gitignored; parse with
# scripts/parse-signposts.py)
set -e

LABEL="${1:?usage: $0 <label> [seconds]}"
SECONDS_LIMIT="${2:-60}"
DEVICE=00008110-00096D513C20401E
OUT_DIR="$(cd "$(dirname "$0")/.." && pwd)/measurements"
mkdir -p "$OUT_DIR"
OUT="$OUT_DIR/${LABEL}-$(date +%Y%m%d-%H%M%S).trace"

xcrun xctrace record \
    --device "$DEVICE" \
    --attach romm-tv \
    --template 'Time Profiler' \
    --instrument 'os_signpost' \
    --time-limit "${SECONDS_LIMIT}s" \
    --output "$OUT"

echo "Wrote $OUT"
echo "Parse with: scripts/parse-signposts.py '$OUT'"
