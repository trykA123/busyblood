#!/bin/sh
set -eu

ROOT="$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)"
cd "$ROOT"

BLOOD_TOOLS_OPT3="blog bmap byq bgit bpdf bgguf bparq bmermaid bimg bdiff bbin benv barc bjsonl bpty bdeps bwatch bslot bpoly bmcp busyblood"
BLOOD_TOOLS_OPTS="bdoc bsql"
ALL_TOOLS="$BLOOD_TOOLS_OPT3 $BLOOD_TOOLS_OPTS bxml"
INSTALL=0
if [ "${1:-}" = "--install" ]; then
    INSTALL=1
fi

LTO_FLAG="off"
if command -v ld.lld >/dev/null 2>&1; then
    LTO_FLAG="thin"
fi

mkdir -p "$ROOT/bin"
for t in $BLOOD_TOOLS_OPT3; do
    blood build --opt 3 --lto "$LTO_FLAG" "${t}.main" -o "$ROOT/bin/${t}"
done
for t in $BLOOD_TOOLS_OPTS; do
    blood build --opt s --lto "$LTO_FLAG" "${t}.main" -o "$ROOT/bin/${t}"
done
# Pure-Blood bxml is 2.4x faster on streaming XML stats with --lto off (6.6 ms vs 16.1 ms).
blood build --opt 3 --lto off bxml.main -o "$ROOT/bin/bxml"

if [ "$INSTALL" -eq 1 ]; then
    mkdir -p "$HOME/.local/bin"
    for t in $ALL_TOOLS; do
        ln -sfn "$ROOT/bin/${t}" "$HOME/.local/bin/${t}"
    done
    echo "Installed symlinks for: $ALL_TOOLS -> $HOME/.local/bin/"
fi
