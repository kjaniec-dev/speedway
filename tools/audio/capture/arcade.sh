#!/bin/sh
# Records the audio of the REAL arcade application (attract, demo, join, menus, a race with crashes, results, podium,
# rematch) with OpenAL Soft's WAVE driver under Xvfb and analyses it. Real time (about 100 s at the default scale).
#
#   sh tools/audio/capture/arcade.sh [out.wav] [timer scale, default 0.4]
set -e
cd "$(dirname "$0")/../../.."
ROOT=$(pwd)
OUT=${1:-$ROOT/build/audiocap_arcade.wav}
SCALE=${2:-0.4}
WORK=$(mktemp -d)
trap '[ -n "$KEEP" ] || rm -rf "$WORK"' EXIT
mkdir -p "$(dirname "$OUT")" "$WORK/save"
cat > "$WORK/alsoft.conf" <<EOT
[general]
drivers=wave
[wave]
file=$WORK/capture.wav
EOT
if command -v xvfb-run >/dev/null 2>&1 && [ -z "$DISPLAY" ]; then RUNNER="xvfb-run -a"; else RUNNER=""; fi
set +e
XDG_DATA_HOME="$WORK/save" ALSOFT_CONF="$WORK/alsoft.conf" $RUNNER love . --arcade --arcade_scale="$SCALE" --smoke=audiorec > "$WORK/love.log" 2>&1
STATUS=$?
set -e
grep -E "^\[smoke\]|SMOKE|\[arcade\]" "$WORK/love.log" > "${OUT%.wav}.log" || true
tail -30 "${OUT%.wav}.log"
cp "$WORK/capture.wav" "$OUT" 2>/dev/null || { echo "no capture.wav was written (exit $STATUS)"; exit 1; }
echo "capture: $OUT"
grep -q "^SMOKE OK" "$WORK/love.log" || { echo "the scripted loop did not report SMOKE OK"; exit 1; }
luajit tools/audio/capture/analyse.lua "$OUT" --max-peak -1 ${ANALYSE_ARGS}
