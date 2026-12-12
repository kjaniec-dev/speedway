#!/bin/sh
# Real-game audio capture: runs LÖVE (under Xvfb when available) with OpenAL Soft's WAVE driver so the output file
# contains exactly what the game plays, then analyses it. See main.lua for the scenarios.
#
#   sh tools/audio/capture/run.sh [heat|solo|probe] [out.wav] [seconds]
#
# Environment: KEEP=1 keeps the temporary game folder; ANALYSE_ARGS adds options to analyse.lua.
# Exit status: 0 only when the game reported "[audiocap] OK" and every analysis check passed.
set -e
cd "$(dirname "$0")/../../.."
ROOT=$(pwd)
SCEN=${1:-heat}
OUT=${2:-$ROOT/build/audiocap_$SCEN.wav}
SECS=$3
WORK=$(mktemp -d)
trap '[ -n "$KEEP" ] || rm -rf "$WORK"' EXIT
mkdir -p "$(dirname "$OUT")" "$WORK/game/assets" "$WORK/game/tools/audio"

# a self-contained game folder: the real source, config, tracks and engine/audio assets, plus the capture main
cp -r src config tracks "$WORK/game/"
cp -r assets/audio "$WORK/game/assets/audio"
cp tools/audio/scenario.lua "$WORK/game/tools/audio/scenario.lua"
cp tools/audio/capture/main.lua tools/audio/capture/conf.lua "$WORK/game/"

# OpenAL Soft: record to a file instead of playing
cat > "$WORK/alsoft.conf" <<EOF
[general]
drivers=wave
[wave]
file=$WORK/capture.wav
EOF

LOG="$WORK/love.log"
if command -v xvfb-run >/dev/null 2>&1 && [ -z "$DISPLAY" ]; then RUNNER="xvfb-run -a"; else RUNNER=""; fi
set +e
ALSOFT_CONF="$WORK/alsoft.conf" $RUNNER love "$WORK/game" "$SCEN" $SECS > "$LOG" 2>&1
LOVE_STATUS=$?
set -e
cat "$LOG"
cp "$WORK/capture.wav" "$OUT" 2>/dev/null || { echo "no capture.wav was written (LÖVE exit status $LOVE_STATUS)"; exit 1; }
echo "capture: $OUT"

ARGS="$ANALYSE_ARGS"
[ "$SCEN" = probe ] && ARGS="$ARGS --probe"
[ "$SCEN" = heat ] && ARGS="$ARGS --max-silence 2.0 --max-peak -3"
STATUS=0
luajit tools/audio/capture/analyse.lua "$OUT" $ARGS || STATUS=1
grep -q "^\[audiocap\] OK" "$LOG" || { echo "the game did not report OK"; STATUS=1; }
exit $STATUS
