#!/usr/bin/env bash
set -euo pipefail

SOUND="/usr/share/sounds/freedesktop/stereo/message.oga"
GEOM=$(slurp -d -c "#b48effcc" -b "#00000055" 2>/dev/null) || exit 0
[ -n "$GEOM" ] || exit 0

TEXT=$(grim -g "$GEOM" - | tesseract stdin stdout -l eng+spa --psm 6 2>/dev/null | sed 's/[[:space:]]*$//')
if [ -n "$TEXT" ]; then
  printf '%s' "$TEXT" | wl-copy
  [ -f "$SOUND" ] && pw-play "$SOUND" >/dev/null 2>&1 &
  PREVIEW=$(echo "$TEXT" | tr '\n' ' ' | cut -c1-80)
  notify-send -a "OCR" "Text Extracted" "$PREVIEW" >/dev/null 2>&1 || true
else
  notify-send -a "OCR" "No Text Detected" "Try selecting a clearer region" >/dev/null 2>&1 || true
fi
