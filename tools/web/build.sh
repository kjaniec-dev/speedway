#!/usr/bin/env sh
# Browser build via love.js (LÖVE 11.5 compiled to WebAssembly), pinned to a commit.
# Produces build/web (compatibility build, no SharedArrayBuffer needed) and
# build/web-threads (needs COOP/COEP headers). Serve with: node tools/web/serve.js
set -e
cd "$(dirname "$0")/../.."
LOVEJS_REPO=https://github.com/Davidobot/love.js.git
LOVEJS_SHA=c4f04e185033a7c9fbefa9be3bec88c41a90421b   # master 2024-05-13, ships LÖVE 11.5 wasm
VENDOR=build/vendor/love.js

if [ ! -d "$VENDOR/.git" ]; then
  mkdir -p build/vendor
  git clone -q "$LOVEJS_REPO" "$VENDOR"
fi
git -C "$VENDOR" -c advice.detachedHead=false checkout -q "$LOVEJS_SHA"
[ -d "$VENDOR/node_modules" ] || (cd "$VENDOR" && npm install --omit=dev --no-audit --no-fund --silent)

[ -f build/speedway.love ] || { echo "run 'make love' first" >&2; exit 1; }
rm -rf build/web build/web-threads
node "$VENDOR/index.js" build/speedway.love build/web -t Speedway -m 67108864 -c
node "$VENDOR/index.js" build/speedway.love build/web-threads -t Speedway -m 67108864
# persistence fixes (G3): a missing IndexedDB must not stop the game, and the save directory is flushed periodically
for d in build/web build/web-threads; do
  python3 tools/web/patch_persist.py "$d" "$d.patched" >/dev/null && rm -rf "$d" && mv "$d.patched" "$d"
done
echo "built build/web (compat) and build/web-threads (persistence patch applied)"
