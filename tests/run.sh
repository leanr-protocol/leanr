#!/usr/bin/env bash
# Run the LiteSVM tests against ../build/leanr.so (local, no network).
set -euo pipefail
cd "$(dirname "$0")"
cargo +stable run --release --quiet
