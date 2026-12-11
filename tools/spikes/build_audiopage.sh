#!/usr/bin/env sh
# Builds the S0 audio spike game for the browser (compat + threaded) with the pinned love.js.
#   sh tools/spikes/build_audiopage.sh [outdir=build/spikes]
# Needs: luajit, python3, node, the love.js checkout from tools/web/build.sh (build/vendor/love.js; LOVEJS=<dir> overrides)
# and tools/audio/lib/wav.lua (WAVLIB=<dir> overrides).
set -e
cd "$(dirname "$0")/../.."
OUT=${1:-build/spikes}
LOVEJS=${LOVEJS:-build/vendor/love.js}
if [ ! -d "$LOVEJS" ]; then # worktrees share the main checkout's vendor directory
  MAIN=$(dirname "$(git rev-parse --git-common-dir)")
  [ -d "$MAIN/build/vendor/love.js" ] && LOVEJS="$MAIN/build/vendor/love.js"
fi
if [ -z "$WAVLIB" ] && [ ! -f tools/audio/lib/wav.lua ]; then # not merged into this worktree yet: use the main checkout
  MAIN=$(dirname "$(git rev-parse --git-common-dir)")
  WAVLIB="$MAIN/tools/audio/lib"; export WAVLIB
fi
[ -d "$LOVEJS" ] || { echo "no love.js checkout at $LOVEJS (run 'make web' first or set LOVEJS)" >&2; exit 1; }
luajit tools/spikes/gen_audiopage_wavs.lua
# Ogg Vorbis variant of the music through the system libvorbis (ctypes); optional
python3 tools/spikes/ogg_encode.py tools/spikes/audiopage/music.wav tools/spikes/audiopage/music.ogg 0.3 || rm -f tools/spikes/audiopage/music.ogg
mkdir -p "$OUT"
python3 - "$OUT/audiopage.love" <<'PY'
import sys, zipfile, os
d = "tools/spikes/audiopage"
with zipfile.ZipFile(sys.argv[1], "w", zipfile.ZIP_DEFLATED) as z:
    for f in sorted(os.listdir(d)):
        z.write(os.path.join(d, f), f)
PY
rm -rf "$OUT/web" "$OUT/web-threads"
node "$LOVEJS/index.js" "$OUT/audiopage.love" "$OUT/web" -t AudioSpike -m 67108864 -c
node "$LOVEJS/index.js" "$OUT/audiopage.love" "$OUT/web-threads" -t AudioSpike -m 67108864
ls -la "$OUT"
