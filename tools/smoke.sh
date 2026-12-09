#!/usr/bin/env sh
# Runs the real LÖVE application under Xvfb with a scripted human (tools/smoke.lua) through the whole
# interactive session lifecycle: heats, false starts and restarts, result / standings / final screens,
# explicit rematch, repeated competitions in one process.
#
#   sh tools/smoke.sh          quick set (the P1-01 regression paths)
#   sh tools/smoke.sh full     every scenario x profile x behaviour
set -e
cd "$(dirname "$0")/.."
if ! command -v love >/dev/null 2>&1 || ! command -v xvfb-run >/dev/null 2>&1; then
  echo "== smoke: love or xvfb-run not installed, skipping"
  exit 0
fi

run() { # scenario heats profile behaviour
  printf '== smoke %s --heats=%s --profile=%s --behaviour=%s: ' "$1" "$2" "$3" "$4"
  out=$(timeout 600 xvfb-run -a love . --heats="$2" --smoke="$1" --profile="$3" --behaviour="$4" --rounds=2 2>&1) || {
    echo FAIL
    echo "$out" | grep -E "SMOKE|\[smoke\]|racer|src/" | tail -25
    exit 1
  }
  echo "$out" | grep -E "^\[smoke\] OK" | sed 's/^\[smoke\] OK: //'
}

if [ "$1" = "full" ]; then
  for profile in arcade simulation; do
    for behaviour in clean creep gas carry idle; do
      run single 1 "$profile" "$behaviour"
      run heats 4 "$profile" "$behaviour"
    done
  done
else
  run single 1 simulation carry   # the reported crash: finish a heat, rematch with A still held
  run single 1 arcade creep       # false start (B released early) and restart, then rematch
  run heats 4 simulation creep    # four heats with false starts, standings screens, final, rematch
  run heats 4 arcade clean
fi
echo "== smoke OK"
