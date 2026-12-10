#!/usr/bin/env bash
# Build clip-queue (event-driven Rust daemon for Wayland paste queue)
# and install it to ~/.local/bin/clip-queue.
set -euo pipefail
SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/clip-queue-rs"
cargo build --offline --release --manifest-path "$SRC_DIR/Cargo.toml"
install -m755 "$SRC_DIR/target/release/clip-queue" "$HOME/.local/bin/clip-queue"
echo "installed ~/.local/bin/clip-queue"
