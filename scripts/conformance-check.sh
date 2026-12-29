#!/bin/sh
set -eu

# Cross-CLI black-box conformance suite for all 24 busyblood binaries.
# Covers all 10 categories from SPEC.md plus Astra R1 regression checks.
# Never uses `exec` so the EXIT trap always cleans up TMP_ROOT.
# Usage: sh scripts/conformance-check.sh [BIN_DIR]

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
REPO_ROOT=$(CDPATH='' cd -- "$SCRIPT_DIR/.." && pwd)
BIN_DIR_ARG="${1:-$REPO_ROOT/bin}"
if [ ! -d "$BIN_DIR_ARG" ]; then
    echo "FAIL [bin_dir]: binary directory does not exist: $BIN_DIR_ARG" >&2
    exit 1
fi
BIN_DIR=$(CDPATH='' cd -- "$BIN_DIR_ARG" && pwd)

TMP_ROOT=$(mktemp -d)
cleanup() {
    chmod -R u+rwx "$TMP_ROOT" 2>/dev/null || true
    rm -rf "$TMP_ROOT"
}
trap cleanup EXIT INT TERM

BSLOT_CACHE_DIR="$TMP_ROOT/bslot-cache" bun "$SCRIPT_DIR/conformance-suite.ts" "$BIN_DIR" "$TMP_ROOT"
