#!/usr/bin/env sh
# Runs the S0 browser audio matrix sequentially (headless Chromium, SwiftShader; FEASIBILITY EVIDENCE ONLY).
#   NODE_PATH=<dir with playwright-core> sh tools/spikes/run_browser_matrix.sh [outroot=build/spikes/matrix]
# Needs build/spikes/{web,web-threads} from tools/spikes/build_audiopage.sh. About 25 minutes in total.
set -e
cd "$(dirname "$0")/../.."
ROOT=${1:-build/spikes/matrix}
POL=--policy=document-user-activation-required
run() { # name build extra-args...
  name=$1; build=$2; shift 2
  echo "== $name"
  node tools/web/audio-spike.js --build="build/spikes/$build" --out="$ROOT/$name" $POL "$@" > "$ROOT/$name.txt" 2>&1 || true
}
mkdir -p "$ROOT"
# 1. full timeline, enforced autoplay policy, real keyboard gesture
run compat-key web --seconds=190
run threads-key web-threads --seconds=190
# 2. same, without the 64-source stress phase (does it change seek-before-play?)
run compat-key-noramp64 web --seconds=170 --args="--skip=ramp64"
# 3. gesture variants (first 40 s only matter: AudioContext state, resume() calls, sound after the gesture)
run compat-nogesture web --gesture=none --seconds=40
run compat-untrusted web --gesture=untrusted --seconds=40
run compat-mouse web --gesture=mouse --seconds=40
run compat-autoplayflag web --autoplay --gesture=none --seconds=40
run threads-nogesture web-threads --gesture=none --seconds=40
run threads-autoplayflag web-threads --autoplay --gesture=none --seconds=40
# 4. calls that throw inside the web build's OpenAL (each in its own short run: the game dies on the first exception)
for d in playlist playtable pauselist stoplist pauseall stopall; do
  run danger-$d web --seconds=45 --args="--danger=$d"
done
run danger-stopall-threads web-threads --seconds=45 --args="--danger=stopall"
echo "matrix done"
