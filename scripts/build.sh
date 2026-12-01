#!/usr/bin/env bash
# Build one edge proxy ZIP per tier and a complete ZIP under output/.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
if (( $# )); then
  echo 'Usage: build.sh' >&2
  exit 2
fi
exec python3 lib/release.py "${REGISTRY_DIR:-registry}" output
