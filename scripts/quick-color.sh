#!/usr/bin/env bash
set -euo pipefail
grim /tmp/qs-pick.png
qs ipc call shell colorPicker
