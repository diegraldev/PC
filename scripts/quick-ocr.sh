#!/usr/bin/env bash
set -euo pipefail

SOUND="/usr/share/sounds/freedesktop/stereo/message.oga"

# Freeze the current frame: capture once, show it fullscreen behind slurp,
# then crop the frozen image for OCR (same freeze as quick-shot.sh).
FROZEN=$(mktemp --suffix=.png)
CROP=$(mktemp --suffix=.png)
IMG_PID=""
cleanup() {
  [ -n "$IMG_PID" ] && kill "$IMG_PID" 2>/dev/null
  rm -f "$FROZEN" "$CROP"
}
trap cleanup EXIT

grim "$FROZEN"
swayimg -F "$FROZEN" >/dev/null 2>&1 &
IMG_PID=$!
sleep 0.2

GEOM=$(slurp -d -c "#b48effcc" -b "#00000055" 2>/dev/null) || exit 0
kill "$IMG_PID" 2>/dev/null; IMG_PID=""
[ -n "$GEOM" ] || exit 0

X=${GEOM%%,*}; WH=${GEOM#*,}; Y=${WH%% *}; WH=${WH#* }; W=${WH%%x*}; H=${WH#*x}
ffmpeg -v error -y -i "$FROZEN" -vf "crop=$W:$H:$X:$Y" "$CROP"

TEXT=$(tesseract "$CROP" stdout -l eng+spa --psm 6 2>/dev/null | sed 's/[[:space:]]*$//')
if [ -n "$TEXT" ]; then
  printf '%s' "$TEXT" | wl-copy
  [ -f "$SOUND" ] && pw-play "$SOUND" >/dev/null 2>&1 &
  PREVIEW=$(echo "$TEXT" | tr '\n' ' ' | cut -c1-80)
  notify-send -a "OCR" "Text Extracted" "$PREVIEW" >/dev/null 2>&1 || true
else
  notify-send -a "OCR" "No Text Detected" "Try selecting a clearer region" >/dev/null 2>&1 || true
fi
