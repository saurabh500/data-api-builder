#!/usr/bin/env bash
set -euo pipefail

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"
require_tool cargo

export SPIKE_PORT="${RUST_PORT:-5001}"
export RUST_LOG="${RUST_LOG:-warn}"
cargo build --manifest-path "$SPIKE/Cargo.toml" --release
exec "$SPIKE/target/release/dab-rust-spike"
