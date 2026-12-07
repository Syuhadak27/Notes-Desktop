#!/usr/bin/env bash
# Remove local build output.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
rm -rf "$ROOT/build" "$ROOT/artifacts" "$ROOT/macOS/.build"
echo "Bersih. Build lokal dihapus."
