#!/usr/bin/env sh
# Proves the production package cannot reach developer tools: runs build/speedway-release.love with every dev / direct-launch
# option on the command line and checks that the arcade loop starts as a production build, no screenshot is taken, no test
# suite or smoke script runs, and the process keeps running (it is stopped by the timeout, exit 124).
#   sh tools/release.sh && sh tools/release_check.sh
set -e
cd "$(dirname "$0")/.."
[ -f build/speedway-release.love ] || sh tools/release.sh
SAVE=$(mktemp -d)
out=$(XDG_DATA_HOME="$SAVE" timeout 15 xvfb-run -a love build/speedway-release.love \
  --dev --test --practice --smoke=loop --heats=2 --humans=0 --profile=simulation --seed=3 --shot=5 --ffwd=500 --stop=final \
  --fallat=100 --perf=10 --seq=3 --window=300x200 --clean --arcade_scale=0.01 --track=nowhere --slide=natural 2>&1 || true)
echo "$out" | grep -E "^\[arcade\]" | head -3
fail=0
echo "$out" | grep -q "\[arcade\] start: .*production build" || { echo "FAIL: did not start as a production arcade build"; fail=1; }
echo "$out" | grep -q "screenshot:" && { echo "FAIL: --shot was honoured"; fail=1; }
echo "$out" | grep -qE "passed, [0-9]+ failed" && { echo "FAIL: --test ran the test suite"; fail=1; }
echo "$out" | grep -qE "SMOKE|\[smoke\]" && { echo "FAIL: --smoke was honoured"; fail=1; }
echo "$out" | grep -qE "sequence:|\[perf\]" && { echo "FAIL: --seq / --perf was honoured"; fail=1; }
echo "$out" | grep -qE "^Error|stack traceback" && { echo "FAIL: the game crashed"; echo "$out" | tail -8; fail=1; }
[ "$fail" = 0 ] && echo "release check OK: dev options are inert in the production package"
exit "$fail"
