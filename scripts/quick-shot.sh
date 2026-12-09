#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-region}"
if [ "$MODE" = "region" ]; then
  # Freeze the frame, then Quickshell shows it fullscreen for the drag
  # selection (same pattern as quick-color.sh / ColorPicker).
  grim /tmp/qs-region.png
  qs ipc call shell regionShot
  exit 0
fi

DIR="$HOME/Pictures/Screenshots"
SOUND="/usr/share/sounds/freedesktop/stereo/camera-shutter.oga"
mkdir -p "$DIR"
FILE="$DIR/screenshot_$(date +%Y%m%d_%H%M%S).png"
grim "$FILE"

wl-copy < "$FILE"
[ -f "$SOUND" ] && pw-play "$SOUND" >/dev/null 2>&1 &
notify-send -a "Screenshot" "Screenshot Captured" "Copied to clipboard & saved" >/dev/null 2>&1 || true
