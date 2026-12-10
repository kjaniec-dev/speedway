#!/usr/bin/env sh
# Fast local quality gate: lint, tests on LuaJIT and Lua 5.1, headless simulation.
# Usage: tools/check.sh   (from the repository root)
set -e
cd "$(dirname "$0")/.."

if command -v luacheck >/dev/null 2>&1; then
  echo "== luacheck"
  luacheck -q .
else
  echo "== luacheck not installed, skipping lint"
fi

ran=0
for lua in luajit lua5.1; do
  if command -v "$lua" >/dev/null 2>&1; then
    echo "== tests ($lua)"
    "$lua" tests/run.lua
    ran=1
  fi
done
if [ "$ran" = 0 ]; then
  if command -v love >/dev/null 2>&1; then
    echo "== tests (inside LÖVE)"
    love . --test
  else
    echo "No luajit, lua5.1 or love found: install one to run tests" >&2
    exit 1
  fi
fi

if command -v luajit >/dev/null 2>&1; then
  echo "== headless simulation (2 laps per line and profile)"
  luajit tools/simrun.lua 2
  echo "== competitive heats (12 AI heats per profile, must all finish)"
  luajit tools/heatsim.lua 12 all mixed | grep -E "profile|heat time|outcomes"
  echo "== full AI competitions (3 x 2 heats per profile)"
  luajit tools/compsim.lua 3 2 all | grep -E "==|heats "
fi
sh tools/smoke_selftest.sh # smoke.sh's own failure rules (fake love, no LÖVE needed)
sh tools/smoke.sh # the real LÖVE app under Xvfb (skipped when love or xvfb-run is missing, unless CI / SMOKE_REQUIRED=1)
echo "== OK"
