#!/usr/bin/env sh
# Self-test of tools/smoke.sh's own failure rules, using fake `love` / `xvfb-run` / `timeout` programs (no LÖVE, Xvfb or GNU timeout needed):
#   1. a love that exits 0 without printing "[smoke] OK" must make the smoke test fail
#   2. missing love / xvfb-run must fail when CI or SMOKE_REQUIRED=1 is set
#   3. missing love / xvfb-run is still skipped (exit 0) on an ordinary machine
# plus a positive control (a love that prints the marker passes), so the checks above cannot pass vacuously.
#   sh tools/smoke_selftest.sh
cd "$(dirname "$0")/.." || exit 1
root=$(pwd)
tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT

# a PATH containing only the basic tools smoke.sh itself needs, so the real love / xvfb-run cannot leak in
base="$tmp/base"; mkdir "$base"
for t in sh dirname grep sed tail env; do
  p=$(command -v "$t") && ln -s "$p" "$base/$t"
done
# fake xvfb-run: drop its flags and run the command
mkdir "$tmp/fake"
# fake timeout: drop the duration and run the command. smoke.sh calls `timeout 600 ...`; GNU timeout is not installed on
# a standard macOS, and the fakes make the self-test hermetic anyway (no real timeout, love or Xvfb is ever needed).
printf '#!/bin/sh\nshift\nexec "$@"\n' > "$tmp/fake/timeout"
chmod +x "$tmp/fake/timeout"
printf '#!/bin/sh\nwhile [ "${1#-}" != "$1" ]; do shift; done\nexec "$@"\n' > "$tmp/fake/xvfb-run"
chmod +x "$tmp/fake/xvfb-run"
fake_love() { printf '#!/bin/sh\n%s\n' "$1" > "$tmp/fake/love"; chmod +x "$tmp/fake/love"; }

fails=0
# expect NAME WANT_EXIT PATH_DIRS [VAR=value ...]   (CI and SMOKE_REQUIRED are cleared unless given)
expect() {
  name=$1 want=$2 dirs=$3; shift 3
  out=$(env -u CI -u SMOKE_REQUIRED "$@" PATH="$dirs" "$base/sh" "$root/tools/smoke.sh" part 1 2>&1); got=$?
  if [ "$got" = "$want" ]; then
    echo "ok   $name (exit $got)"
  else
    echo "FAIL $name: expected exit $want, got $got"; echo "$out" | sed 's/^/     | /'; fails=$((fails + 1))
  fi
}

with_fakes="$tmp/fake:$base"
fake_love 'echo "[smoke] OK: fake"; exit 0'
expect "marker present and love exits 0 passes (control)" 0 "$with_fakes"
fake_love 'echo "booted, did nothing"; exit 0'
expect "love exits 0 without the [smoke] OK marker fails" 1 "$with_fakes"
fake_love 'echo "[smoke] OK: but the process crashed"; exit 3'
expect "love exits non-zero fails even with a marker" 1 "$with_fakes"
expect "missing love and xvfb-run skips on an ordinary machine" 0 "$base"
expect "missing love and xvfb-run fails when CI is set" 1 "$base" CI=true
expect "missing love and xvfb-run fails when SMOKE_REQUIRED=1" 1 "$base" SMOKE_REQUIRED=1
mkdir "$tmp/xvfb_only"; ln -s "$tmp/fake/xvfb-run" "$tmp/xvfb_only/xvfb-run"
expect "missing love only (xvfb-run present) fails in CI" 1 "$tmp/xvfb_only:$base" CI=true

[ "$fails" = 0 ] && echo "== smoke self-test OK" || { echo "== smoke self-test: $fails FAILED"; exit 1; }
