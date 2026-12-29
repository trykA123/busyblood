#!/bin/sh
set -eu

# Portable POSIX helper to measure wall time (ms) and peak RSS (KiB) of a child process.
# Usage: measure-rss.sh [--out FILE] [--quiet] -- CMD [ARGS...]

OUT_FILE=""
QUIET=0

while [ "$#" -gt 0 ]; do
    case "$1" in
        --out)
            OUT_FILE="$2"
            shift 2
            ;;
        --quiet)
            QUIET=1
            shift
            ;;
        --)
            shift
            break
            ;;
        *)
            break
            ;;
    esac
done

if [ "$#" -eq 0 ]; then
    echo "measure-rss.sh: missing command" >&2
    exit 2
fi

now_ns() {
    ns=$(date +%s%N 2>/dev/null || true)
    case "$ns" in
        ''|*[!0-9]*) echo "$(($(date +%s) * 1000000000))" ;;
        *) echo "$ns" ;;
    esac
}

RSS_TMP=$(mktemp)
trap 'rm -f "$RSS_TMP"' EXIT INT TERM

T0=$(now_ns)
RC=0
if [ -x /usr/bin/time ]; then
    if [ "$(uname -s)" = "Darwin" ]; then
        set +e
        if [ "$QUIET" -eq 1 ]; then
            /usr/bin/time -l "$@" >/dev/null 2>"$RSS_TMP"
        else
            /usr/bin/time -l "$@" 2>"$RSS_TMP"
        fi
        RC=$?
        set -e
        RSS_BYTES=$(awk '/maximum resident set size/ {print $1; exit}' "$RSS_TMP" 2>/dev/null || echo 0)
        case "$RSS_BYTES" in
            ''|*[!0-9]*) RSS_KIB=0 ;;
            *) RSS_KIB=$((RSS_BYTES / 1024)) ;;
        esac
    else
        set +e
        if [ "$QUIET" -eq 1 ]; then
            /usr/bin/time -o "$RSS_TMP" -f '%M' "$@" >/dev/null 2>&1
        else
            /usr/bin/time -o "$RSS_TMP" -f '%M' "$@"
        fi
        RC=$?
        set -e
        RSS_KIB=$(tail -n 1 "$RSS_TMP" 2>/dev/null | tr -dc '0-9' || true)
        [ -n "$RSS_KIB" ] || RSS_KIB=0
    fi
else
    set +e
    if [ "$QUIET" -eq 1 ]; then
        "$@" >/dev/null 2>&1
    else
        "$@"
    fi
    RC=$?
    set -e
    RSS_KIB=0
fi
T1=$(now_ns)

WALL_MS=$(awk -v d="$((T1 - T0))" 'BEGIN { printf "%.3f", d / 1000000.0 }')
JSON="{\"exit_code\":${RC},\"wall_ms\":${WALL_MS},\"max_rss_kib\":${RSS_KIB}}"

if [ -n "$OUT_FILE" ]; then
    printf '%s\n' "$JSON" > "$OUT_FILE"
else
    printf '%s\n' "$JSON"
fi
exit "$RC"
