#!/usr/bin/env sh
# Dev helper: render every arcade screen at both logical resolutions into docs/g3/shots/*.png (real LÖVE under Xvfb).
#   sh tools/shots_arcade.sh [--out=DIR] [--only=title,join_three] [--res=640x512]
set -e
cd "$(dirname "$0")/.."
xvfb-run -a -s "-screen 0 800x600x24" love tools/shots_arcade "$@" 2>&1 | grep -v "ALSA\|ALSOFT\|pw.conf\|Could not open device" || true
