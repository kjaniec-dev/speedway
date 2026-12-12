#!/usr/bin/env sh
# S0 spike 4: cost of the stadium rebuild for a look change (day <-> night), real game code, desktop software GL (Xvfb).
#   sh tools/spikes/stadium_bench.sh [rounds=4]
# Also prints the game's own dev line ("stadium (res, look): built in N ms") from plain launches, for both looks and resolutions.
set -e
cd "$(dirname "$0")/../.."
ROUNDS=${1:-4}
TMP=$(mktemp -d)
for d in src assets tracks stadiums config; do [ -d "$d" ] && cp -r "$d" "$TMP/"; done
cp conf.lua "$TMP/"
cp tools/spikes/stadium_bench/main.lua "$TMP/main.lua"
echo "--- in-process bench (cold first build, warm look toggles)"
xvfb-run -a love "$TMP" "$ROUNDS" 2>&1 | grep "bench\|rror" || true
rm -rf "$TMP"
echo "--- the game's own dev log line, one launch per look and resolution (cold start each time)"
for res in 640x512 512x384; do
  for look in day night; do
    for i in 1 2 3; do
      xvfb-run -a love . --dev --look=$look --res=$res --humans=0 --shot=2 2>&1 | grep "^stadium" || true
    done
  done
done
