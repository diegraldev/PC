#!/usr/bin/env bash
set -euo pipefail

# Freeze the frame, then Quickshell shows it fullscreen for the drag
# selection (same pattern as quick-color.sh / ColorPicker).
grim /tmp/qs-region.png
qs ipc call shell regionOcr
