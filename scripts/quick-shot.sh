#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-region}"
DIR="$HOME/Pictures/Screenshots"
SOUND="/usr/share/sounds/freedesktop/stereo/camera-shutter.oga"
mkdir -p "$DIR"
FILE="$DIR/screenshot_$(date +%Y%m%d_%H%M%S).png"

case "$MODE" in
  region)
    # Drag and release mouse -> instant capture, no Space key needed!
    GEOM=$(slurp -d -c "#b48effcc" -b "#00000055" 2>/dev/null) || exit 0
    [ -n "$GEOM" ] || exit 0
    grim -g "$GEOM" "$FILE"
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
