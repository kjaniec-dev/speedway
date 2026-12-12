#!/usr/bin/env sh
# S0 spike 3: capture what desktop LÖVE plays with OpenAL Soft's `wave` backend (no sound card needed) under Xvfb.
#   sh tools/spikes/capture_wave.sh [out.wav] [game folder = tools/spikes/audiopage] [extra love args...]
# The game folder is run for its whole timeline (about 2 minutes for the audio spike; it quits itself with --quit).
# Then: python3 tools/spikes/analyse_wav.py out.wav
set -e
cd "$(dirname "$0")/../.."
OUT=${1:-build/spikes/capture/out.wav}
GAME=${2:-tools/spikes/audiopage}
[ $# -gt 2 ] && shift 2 || shift $#
mkdir -p "$(dirname "$OUT")"
rm -f "$OUT"
CONF=$(mktemp)
cat > "$CONF" <<EOF
[general]
drivers=wave
frequency=44100
channels=stereo
sample-type=int16
[wave]
file=$(cd "$(dirname "$OUT")" && pwd)/$(basename "$OUT")
EOF
ALSOFT_CONF="$CONF" xvfb-run -a love "$GAME" --quit "$@"
rm -f "$CONF"
ls -la "$OUT"
