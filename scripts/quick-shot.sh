#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-region}"
DIR="$HOME/Pictures/Screenshots"
SOUND="/usr/share/sounds/freedesktop/stereo/camera-shutter.oga"
mkdir -p "$DIR"
FILE="$DIR/screenshot_$(date +%Y%m%d_%H%M%S).png"

# Freeze the current frame: capture once, show it fullscreen behind slurp,
# then crop the frozen image (so motion/content changes during the drag
# never leak into the result).
freeze_crop() {
  local out="$1"
  local frozen img_pid geom x y wh w h
  frozen=$(mktemp --suffix=.png)
  img_pid=""
  cleanup() { [ -n "$img_pid" ] && kill "$img_pid" 2>/dev/null; rm -f "$frozen"; }
  trap cleanup RETURN

  grim "$frozen"
  swayimg -F "$frozen" >/dev/null 2>&1 &
  img_pid=$!
  sleep 0.2

  geom=$(slurp -d -c "#b48effcc" -b "#00000055" 2>/dev/null) || return 1
  kill "$img_pid" 2>/dev/null; img_pid=""

  [ -n "$geom" ] || return 1
  x=${geom%%,*}; wh=${geom#*,}; y=${wh%% *}; wh=${wh#* }; w=${wh%%x*}; h=${wh#*x}
  ffmpeg -v error -y -i "$frozen" -vf "crop=$w:$h:$x:$y" "$out"
}

case "$MODE" in
  region)
    # Drag and release mouse -> instant capture, no Space key needed!
    freeze_crop "$FILE" || exit 0
    ;;
  screen)
    grim "$FILE"
    ;;
  *)
    grim "$FILE"
    ;;
esac

wl-copy < "$FILE"
[ -f "$SOUND" ] && pw-play "$SOUND" >/dev/null 2>&1 &
notify-send -a "Screenshot" "Screenshot Captured" "Copied to clipboard & saved" >/dev/null 2>&1 || true
