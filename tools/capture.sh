#!/usr/bin/env sh
# Dev capture helper: real in-engine frames under Xvfb (software GL). Run from the repository root.
#
#   sh tools/capture.sh shot OUT.png [love args...]
#       one frame; e.g.  sh tools/capture.sh shot docs/g2/x.png --res=640x512 --ffwd=1110 --humans=0 --profile=simulation --seed=2
#   sh tools/capture.sh seq OUT_DIR COUNT [TICKS_PER_FRAME] [love args...]
#       COUNT consecutive frames, the simulation advancing TICKS_PER_FRAME (default 4 = 30 fps) per frame
#   sh tools/capture.sh gif OUT.gif FRAMES_DIR [SCALE] [DELAY_CS]
#       assemble a GIF (ImageMagick) from a frames dir, optionally scaled by an integer factor (nearest)
#
# The shot is taken from the window, so the 512x384 logical resolution is shown at the window scale.
set -e
cd "$(dirname "$0")/.."
SAVE="$HOME/.local/share/love/speedway"
mode="$1"; shift
case "$mode" in
  shot)
    out="$1"; shift
    rm -f "$SAVE/shot.png"
    xvfb-run -a -s "-screen 0 ${CAP_SCREEN:-700x560x24}" love . --dev --clean --shot=3 "$@" >/dev/null 2>&1 || true
    mkdir -p "$(dirname "$out")"
    cp "$SAVE/shot.png" "$out"
    ;;
  seq)
    out="$1"; count="$2"; step="${3:-4}"; shift 3 || shift $#
    rm -rf "$SAVE/capseq"
    xvfb-run -a -s "-screen 0 ${CAP_SCREEN:-700x560x24}" love . --dev --clean --seq="$count" --seqstep="$step" --seqdir=capseq "$@" >/dev/null 2>&1 || true
    rm -rf "$out"; mkdir -p "$out"
    cp "$SAVE"/capseq/*.png "$out"/
    ;;
  gif)
    out="$1"; dir="$2"; scale="${3:-100}"; delay="${4:-4}"
    mkdir -p "$(dirname "$out")"
    convert -delay "$delay" -loop 0 "$dir"/f*.png -filter point -resize "${scale}%" -layers Optimize "$out"
    ;;
  *) echo "usage: capture.sh shot|seq|gif ..." >&2; exit 2 ;;
esac
