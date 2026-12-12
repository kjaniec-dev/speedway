#!/usr/bin/env sh
# Runs the real LÖVE application under Xvfb with a scripted human (tools/smoke.lua) through the whole
# interactive session lifecycle: heats, false starts and restarts, result / standings / final screens,
# explicit rematch, repeated competitions in one process, and (P1-02) buttons still held from a screen.
#
#   sh tools/smoke.sh          quick set (the P1-01 regression paths)
#   sh tools/smoke.sh full     every scenario x profile x behaviour
#   sh tools/smoke.sh part N   one item (1-9) of the quick set (CI runs them in parallel)
#
# A run only counts as passed when the app printed its "[smoke] OK" marker; a clean exit status alone is not enough.
# love / xvfb-run are optional on a developer machine (the script skips), but required when CI is set (GitHub Actions
# sets CI=true) or SMOKE_REQUIRED=1: then a missing dependency is a failure, never a silent skip.
# tools/smoke_selftest.sh checks both rules.
set -e
cd "$(dirname "$0")/.."
if ! command -v love >/dev/null 2>&1 || ! command -v xvfb-run >/dev/null 2>&1; then
  if [ -n "${CI:-}" ] || [ "${SMOKE_REQUIRED:-}" = 1 ]; then
    echo "== smoke: FAIL: love and xvfb-run are required here (CI or SMOKE_REQUIRED=1) but are not installed" >&2
    exit 1
  fi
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
  # the process exiting 0 is not proof: the scripted player must have reported OK
  ok=$(echo "$out" | grep -E "^\[smoke\] OK" || true)
  if [ -z "$ok" ]; then
    echo "FAIL (no [smoke] OK marker in the output)"
    echo "$out" | tail -25
    exit 1
  fi
  echo "$ok" | sed 's/^\[smoke\] OK: //'
}

# the arcade loop (G3): real app, arcade machine, scripted stations, timers scaled by --arcade_scale; its own save directory
arcade() { # scenario [extra love args]
  name="$1"; shift
  printf '== smoke arcade %s: ' "$name"
  save="${ARCADE_SAVE:-$(mktemp -d)}"
  out=$(XDG_DATA_HOME="$save" timeout 900 xvfb-run -a love . --arcade --arcade_scale=0.1 --smoke="$name" "$@" 2>&1) || {
    echo FAIL
    echo "$out" | grep -E "SMOKE|\[smoke\]|\[arcade\]|src/" | tail -25
    exit 1
  }
  ok=$(echo "$out" | grep -E "^\[smoke\] OK" || true)
  if [ -z "$ok" ]; then
    echo "FAIL (no [smoke] OK marker in the output)"
    echo "$out" | tail -25
    exit 1
  fi
  echo "$ok" | sed 's/^\[smoke\] OK: //'
}

# the quick set, numbered so that CI can run the items in parallel (sh tools/smoke.sh part N)
quick() {
  case "$1" in
    1) run single 1 simulation carry ;;   # P1-02: A still held when the rematch begins must not reach the bike
    2) run single 1 simulation gas ;;     # ... and a deliberate A-without-clutch start is still a false start
    3) run single 1 arcade creep ;;       # false start (B released early) and restart, then rematch
    4) run heats 4 simulation carryb ;;   # P1-02: B held through four heats' screens
    5) run heats 4 simulation creep ;;    # four heats with false starts, standings screens, final, rematch
    6) run heats 4 arcade clean ;;
    7) arcade loop --rounds=2 ;;          # G3: attract, demo, join, menus, race, podium, rematch, idle abandon, attract
    8) arcade two; arcade lost ;;         # G3: two seats with an idle hand-over; controller lost and replugged
    9) ARCADE_SAVE=$(mktemp -d); export ARCADE_SAVE; arcade records; arcade records_read; unset ARCADE_SAVE; arcade lastlap ;; # records survive a restart; the last finisher's final lap
    *) echo "no quick smoke item $1 (1-9)"; exit 2 ;;
  esac
}

if [ "$1" = "part" ]; then
  quick "$2"
elif [ "$1" = "full" ]; then
  arcade repeat --rounds=4
  for profile in arcade simulation; do
    for behaviour in clean creep gas carry carryb idle; do
      run single 1 "$profile" "$behaviour"
      run heats 4 "$profile" "$behaviour"
    done
  done
else
  for n in 1 2 3 4 5 6 7 8 9; do quick "$n"; done
fi
echo "== smoke OK"
