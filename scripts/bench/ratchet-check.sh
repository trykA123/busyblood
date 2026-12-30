#!/bin/sh
set -eu

# Permanent binary-size ratchet and fast adversarial smoke gate (<5s) for all 24 busyblood binaries.
# Portable POSIX sh; self-contained temp fixtures via mktemp -d.
# Usage: sh scripts/bench/ratchet-check.sh [BIN_DIR]

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
REPO_ROOT=$(CDPATH='' cd -- "$SCRIPT_DIR/../.." && pwd)
BIN_DIR_ARG="${1:-$REPO_ROOT/bin}"
if [ ! -d "$BIN_DIR_ARG" ]; then
    echo "FAIL [bin_dir]: binary directory does not exist: $BIN_DIR_ARG" >&2
    exit 1
fi
BIN_DIR=$(CDPATH='' cd -- "$BIN_DIR_ARG" && pwd)

ALL_TOOLS="blog bmap byq bgit bpdf bgguf bxml bparq bmermaid bimg bdiff bsql bbin benv bdoc barc bjsonl bpty bdeps bwatch bslot bpoly bmcp busyblood"

TMP_ROOT=$(mktemp -d)
export BSLOT_CACHE_DIR="$TMP_ROOT/bslot-cache"
trap 'rm -rf "$TMP_ROOT"' EXIT INT TERM

PASS=0
FAIL=0

now_ms() {
    ms=$(date +%s%3N 2>/dev/null || true)
    case "$ms" in
        ''|*[!0-9]*) echo "$(($(date +%s) * 1000))" ;;
        *) echo "$ms" ;;
    esac
}

run_bounded() {
    if command -v timeout >/dev/null 2>&1; then timeout 3s "$@"; else "$@"; fi
}

is_crash_rc() {
    rc="$1"
    case "$rc" in 124|132|133|134|135|136|139) return 0 ;; esac
    [ "$rc" -ge 128 ] && [ "$rc" -ne 141 ]
}

ok() { PASS=$((PASS + 1)); }
fail() { echo "FAIL: $1: $2" >&2; FAIL=$((FAIL + 1)); }

make_single_tar() {
    bun -e '
const hdr = Buffer.alloc(512, 0);
hdr.write(process.argv[1], 0, "utf8");
hdr.write("0000644\0", 100, "ascii");
hdr.write("0000000\0", 108, "ascii");
hdr.write("0000000\0", 116, "ascii");
hdr.write("00000000000\0", 124, "ascii");
hdr.write("00000000000\0", 136, "ascii");
hdr.fill(0x20, 148, 156); hdr[156] = 0x30;
hdr.write("ustar\0", 257, "ascii"); hdr.write("00", 263, "ascii");
let sum = 0; for (let i = 0; i < 512; i++) sum += hdr[i];
hdr.write(sum.toString(8).padStart(6, "0") + "\0 ", 148, "ascii");
require("node:fs").writeFileSync(process.argv[2], Buffer.concat([hdr, Buffer.alloc(1024, 0)]));
' "$1" "$2"
}

T_START=$(now_ms)

# ---------------------------------------------------------------------------
# 1. Presence, executability, and binary size ratchet ceilings (all 24 binaries)
# ---------------------------------------------------------------------------
check_bin_size() {
    tool="$1"; max_bytes="$2"; bin_path="$BIN_DIR/$tool"
    if [ ! -f "$bin_path" ] || [ ! -x "$bin_path" ]; then
        fail "bin_$tool" "missing or not executable: $bin_path"; return
    fi
    sz=$(wc -c < "$bin_path" | tr -d ' ')
    if [ "$sz" -eq 0 ]; then
        fail "size_$tool" "binary is 0 bytes"
    elif [ "$sz" -gt "$max_bytes" ]; then
        fail "size_$tool" "binary size ${sz}B exceeds ratchet ceiling ${max_bytes}B"
    else
        if [ $(( (max_bytes - sz) * 100 / max_bytes )) -lt 5 ]; then
            echo "WARN: size_$tool: ${sz}B has <5% headroom vs ceiling ${max_bytes}B" >&2
        fi
        ok
    fi
}

check_bin_size blog      900000
check_bin_size bmap      1090000
check_bin_size byq       670000
check_bin_size bgit      1400000
check_bin_size bpdf      690000
check_bin_size bgguf     475000
check_bin_size bxml      460000
check_bin_size bparq     955000
check_bin_size bmermaid  1670000
check_bin_size bimg      2300000
check_bin_size bdiff     435000
check_bin_size bsql      4750000
check_bin_size bbin      768000
check_bin_size benv      885000
check_bin_size bdoc      716800
check_bin_size barc      850000
check_bin_size bjsonl    685000
check_bin_size bpty      1700000
check_bin_size bdeps     1200000
check_bin_size bwatch    780000
check_bin_size bslot     1100000
check_bin_size bpoly     1350000
check_bin_size bmcp      8200000
check_bin_size busyblood 350000

if [ "$FAIL" -ne 0 ]; then
    echo "Ratchet gate aborted early due to missing/oversized binaries: $FAIL failure(s)" >&2
    exit 1
fi

# ---------------------------------------------------------------------------
# 2. Fast adversarial, security, & DoS ratchet checks (self-contained)
# ---------------------------------------------------------------------------

# 2a. byq merge-bomb DAG fails fast (<200 ms) with non-zero exit
MB_FILE="$TMP_ROOT/mergebomb.yml"
printf 'm0: &m0\n  x: 1\n  y: 2\n' > "$MB_FILE"
i=1
while [ "$i" -le 25 ]; do
    prev=$((i - 1))
    printf 'm%d: &m%d\n  <<: [*m%d, *m%d]\n' "$i" "$i" "$prev" "$prev" >> "$MB_FILE"
    i=$((i + 1))
done
printf 'root:\n  <<: *m25\n' >> "$MB_FILE"

t0=$(now_ms)
set +e; run_bounded "$BIN_DIR/byq" json "$MB_FILE" >/dev/null 2>&1; mb_rc=$?; set -e
mb_ms=$(( $(now_ms) - t0 ))
if [ "$mb_rc" -eq 0 ] || is_crash_rc "$mb_rc"; then
    fail "byq_mergebomb" "expected clean non-zero rejection, got rc=$mb_rc (${mb_ms}ms)"
elif [ "$mb_ms" -ge 200 ]; then
    fail "byq_mergebomb_time" "merge-bomb took ${mb_ms}ms (limit <200ms)"
else ok; fi

# 2b. bxml 513-depth XML rejected cleanly; valid XML round-trips
D513_FILE="$TMP_ROOT/d513.xml"
awk 'BEGIN { for (i = 0; i < 513; i++) printf "<a>"; printf "x"; for (i = 0; i < 513; i++) printf "</a>"; }' > "$D513_FILE"
set +e
run_bounded "$BIN_DIR/bxml" json "$D513_FILE" >/dev/null 2>&1; d513_json_rc=$?
run_bounded "$BIN_DIR/bxml" stats "$D513_FILE" >/dev/null 2>&1; d513_stats_rc=$?
set -e
if [ "$d513_json_rc" -eq 0 ] || is_crash_rc "$d513_json_rc"; then fail "bxml_depth513_json" "rc=$d513_json_rc"; else ok; fi
if [ "$d513_stats_rc" -eq 0 ] || is_crash_rc "$d513_stats_rc"; then fail "bxml_depth513_stats" "rc=$d513_stats_rc"; else ok; fi

VALID_XML="$TMP_ROOT/valid.xml"
printf '<?xml version="1.0"?><manifest id="1"><item>a &amp; b</item></manifest>\n' > "$VALID_XML"
WANT_XML_JSON='{"tag":"manifest","attrs":{"id":"1"},"children":[{"tag":"item","text":"a & b"}]}'
set +e; got_xml_json=$(run_bounded "$BIN_DIR/bxml" json "$VALID_XML" 2>/dev/null); vxml_rc=$?; set -e
if [ "$vxml_rc" -ne 0 ] || [ "$got_xml_json" != "$WANT_XML_JSON" ]; then fail "bxml_roundtrip" "rc=$vxml_rc got='$got_xml_json'"; else ok; fi

# 2c. blog 0-byte, CRLF, --, broken pipe exit cleanly
EMPTY_FILE="$TMP_ROOT/empty"; : > "$EMPTY_FILE"
CRLF_LOG="$TMP_ROOT/crlf.log"
printf '2026-12-28T10:00:00Z ERROR id=1\r\n2026-12-28T10:00:01Z ERROR id=2\r\n' > "$CRLF_LOG"
DASH_LOG="$TMP_ROOT/-dash.log"; printf '2026-12-28T10:00:00Z WARN disk=90%%\n' > "$DASH_LOG"
BIG_LOG="$TMP_ROOT/big.log"
awk 'BEGIN { for (i = 0; i < 1500; i++) printf "2026-12-28T10:00:00Z ERROR item=%d msg=boom\n", i }' > "$BIG_LOG"

set +e
run_bounded "$BIN_DIR/blog" "$EMPTY_FILE" >/dev/null 2>&1; blog_empty_rc=$?
crlf_out=$(run_bounded "$BIN_DIR/blog" "$CRLF_LOG" --json 2>/dev/null); blog_crlf_rc=$?
(cd "$TMP_ROOT" && run_bounded "$BIN_DIR/blog" -- -dash.log >/dev/null 2>&1); blog_dash_rc=$?
(run_bounded "$BIN_DIR/blog" strip "$BIG_LOG" 2>/dev/null; echo $? > "$TMP_ROOT/blog_pipe.rc") | head -c 1 >/dev/null
blog_pipe_rc=$(cat "$TMP_ROOT/blog_pipe.rc" 2>/dev/null || echo 1)
set -e
[ "$blog_empty_rc" -eq 0 ] && ok || fail "blog_empty" "rc=$blog_empty_rc"
case "$crlf_out" in *'"unique":1'*'"errors":2'*) [ "$blog_crlf_rc" -eq 0 ] && ok || fail "blog_crlf" "rc=$blog_crlf_rc" ;; *) fail "blog_crlf" "out=$crlf_out" ;; esac
[ "$blog_dash_rc" -eq 0 ] && ok || fail "blog_dash" "rc=$blog_dash_rc"
if is_crash_rc "$blog_pipe_rc" || { [ "$blog_pipe_rc" -ne 0 ] && [ "$blog_pipe_rc" -ne 141 ]; }; then fail "blog_broken_pipe" "rc=$blog_pipe_rc"; else ok; fi

# 2d. bsql read-only enforcement rejects DROP TABLE / INSERT cleanly on a temp SQLite DB
SQLITE_B64='H4sIAAAAAAACAwsO9MksSVVIyy/KTSxRMGZgYmBkZHBQUGBgADIhGAYYgZgFjU8IMDHozdzIC1LMuIkBiEYBxcCHkU1cXJyxsiQxKScVGHe5xWCCyTnI1THEVSHE0cnHVQEspKCRmaLg6Rfi6u4apBAQ5OnrGBSp4O0aqaOQl5ibqhDiGhGiCYmbnwxANApGEmBlZGYQzM8GALUiVccABAAA'
TEST_DB="$TMP_ROOT/test.db"; TEST_DB_ORIG="$TMP_ROOT/test.db.orig"
printf '%s' "$SQLITE_B64" | base64 -d | gzip -dc > "$TEST_DB"
cp "$TEST_DB" "$TEST_DB_ORIG"

set +e
sel_out=$(run_bounded "$BIN_DIR/bsql" query "$TEST_DB" "SELECT id, name FROM items" 2>/dev/null); bsql_sel_rc=$?
run_bounded "$BIN_DIR/bsql" query "$TEST_DB" "DROP TABLE items" >/dev/null 2>&1; bsql_drop_rc=$?
run_bounded "$BIN_DIR/bsql" query "$TEST_DB" "INSERT INTO items VALUES (2, 'bad')" >/dev/null 2>&1; bsql_ins_rc=$?
snap_out=$(run_bounded "$BIN_DIR/bsql" snap "$TEST_DB" --json 2>/dev/null); snap_rc=$?
run_bounded "$BIN_DIR/bsql" diff "$TEST_DB" "$TEST_DB_ORIG" --json >/dev/null 2>&1; diff_same_rc=$?
run_bounded "$BIN_DIR/bsql" diff "$TEST_DB" "$TMP_ROOT/no_such.db" --json >/dev/null 2>&1; diff_err_rc=$?
set -e
case "$sel_out" in *"1	ok"*) [ "$bsql_sel_rc" -eq 0 ] && ok || fail "bsql_select" "rc=$bsql_sel_rc" ;; *) fail "bsql_select" "out=$sel_out" ;; esac
if [ "$bsql_drop_rc" -eq 0 ] || is_crash_rc "$bsql_drop_rc"; then fail "bsql_ro_drop" "rc=$bsql_drop_rc"; else ok; fi
if [ "$bsql_ins_rc" -eq 0 ] || is_crash_rc "$bsql_ins_rc"; then fail "bsql_ro_insert" "rc=$bsql_ins_rc"; else ok; fi
cmp -s "$TEST_DB" "$TEST_DB_ORIG" && ok || fail "bsql_ro_immutable" "database bytes modified"
case "$snap_out" in *'"table_count":1'*'"sample_rows":['*) [ "$snap_rc" -eq 0 ] && ok || fail "bsql_snap" "rc=$snap_rc" ;; *) fail "bsql_snap" "bad json" ;; esac
[ "$diff_same_rc" -eq 0 ] && ok || fail "bsql_diff_same" "rc=$diff_same_rc"
[ "$diff_err_rc" -eq 2 ] && ok || fail "bsql_diff_err" "rc=$diff_err_rc"

# 2e. bdiff exit codes: 0 (identical), 1 (different), 2 (missing file)
printf 'alpha\nbeta\n' > "$TMP_ROOT/diff_a.txt"; printf 'alpha\ngamma\n' > "$TMP_ROOT/diff_b.txt"
set +e
run_bounded "$BIN_DIR/bdiff" check "$TMP_ROOT/diff_a.txt" "$TMP_ROOT/diff_a.txt" >/dev/null 2>&1; bdiff_same_rc=$?
run_bounded "$BIN_DIR/bdiff" check "$TMP_ROOT/diff_a.txt" "$TMP_ROOT/diff_b.txt" >/dev/null 2>&1; bdiff_diff_rc=$?
run_bounded "$BIN_DIR/bdiff" check "$TMP_ROOT/diff_a.txt" "$TMP_ROOT/no_such_file" >/dev/null 2>&1; bdiff_miss_rc=$?
set -e
[ "$bdiff_same_rc" -eq 0 ] && ok || fail "bdiff_check_ident" "rc=$bdiff_same_rc"
[ "$bdiff_diff_rc" -eq 1 ] && ok || fail "bdiff_check_diff" "rc=$bdiff_diff_rc"
[ "$bdiff_miss_rc" -eq 2 ] && ok || fail "bdiff_check_missing" "rc=$bdiff_miss_rc"

# 2f. benv canary zero-leak check
CANARY_ENV="$TMP_ROOT/canary.env"; CANARY_TOK="CANARY_RATCHET_SECRET_99182"
printf 'API_KEY=%s\nDB_URL=postgres://svc:%s@localhost:5432/app\nPORT=8080\n' "$CANARY_TOK" "$CANARY_TOK" > "$CANARY_ENV"
set +e; benv_out=$(run_bounded "$BIN_DIR/benv" check "$CANARY_ENV" --json 2>&1); benv_rc=$?; set -e
if [ "$benv_rc" -ne 1 ]; then fail "benv_canary_rc" "rc=$benv_rc"
elif printf '%s' "$benv_out" | grep -qF "$CANARY_TOK"; then fail "benv_canary_leak" "leaked canary"
else case "$benv_out" in *'"total_keys":3'*'"API_KEY"'*'"DB_URL"'*) ok ;; *) fail "benv_canary_schema" "$benv_out" ;; esac; fi

# 2g. barc Zip-Slip check
SLIP_TAR="$TMP_ROOT/zipslip.tar"; make_single_tar "../evil.txt" "$SLIP_TAR"
set +e; barc_out=$(run_bounded "$BIN_DIR/barc" audit "$SLIP_TAR" --json 2>&1); barc_rc=$?; set -e
if [ "$barc_rc" -ne 1 ]; then fail "barc_zipslip_rc" "rc=$barc_rc"
else case "$barc_out" in *'"kind":"zip_slip"'*) ok ;; *) fail "barc_zipslip_finding" "$barc_out" ;; esac; fi

# 2h. bimg SVG fail-closed check
UNSUP_SVG="$TMP_ROOT/unsup.svg"; UNSUP_OUT="$TMP_ROOT/unsup-out.png"
printf '<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16"><rect width="16" height="16" fill="#000"/><text x="2" y="10">hi</text></svg>\n' > "$UNSUP_SVG"
set +e; run_bounded "$BIN_DIR/bimg" convert "$UNSUP_SVG" -o "$UNSUP_OUT" --json >/dev/null 2>&1; bimg_svg_rc=$?; set -e
if [ "$bimg_svg_rc" -ne 1 ]; then fail "bimg_svg_failclosed_rc" "rc=$bimg_svg_rc"
elif [ -e "$UNSUP_OUT" ]; then fail "bimg_svg_failclosed_file" "wrote output file"
else ok; fi

# 2i. byq services secret-omission check
COMPOSE_YML="$TMP_ROOT/compose.yml"; COMPOSE_CANARY="CANARY_COMPOSE_RATCHET_42"
printf 'services:\n  web:\n    image: nginx:1.27\n    ports:\n      - "8080:80"\n    environment:\n      SECRET_KEY: %s\n' "$COMPOSE_CANARY" > "$COMPOSE_YML"
set +e; byq_svc_out=$(run_bounded "$BIN_DIR/byq" services "$COMPOSE_YML" --json 2>&1); byq_svc_rc=$?; set -e
if [ "$byq_svc_rc" -ne 0 ]; then fail "byq_services_rc" "rc=$byq_svc_rc"
elif printf '%s' "$byq_svc_out" | grep -qF "$COMPOSE_CANARY"; then fail "byq_services_secret_leak" "leaked env value"
else case "$byq_svc_out" in *'"name":"web"'*'"image":"nginx:1.27"'*) ok ;; *) fail "byq_services_summary" "$byq_svc_out" ;; esac; fi

# 2j. Phase 1b adversarial smoke checks: bjsonl malformed, bpty timeout kill, bdeps cycle, bwatch missing+timeout
BAD_JSONL="$TMP_ROOT/bad.jsonl"
printf '{"k":"a"}\n{not_json\n{"k":"b"}\n' > "$BAD_JSONL"
set +e
jl_res_out=$(run_bounded "$BIN_DIR/bjsonl" schema "$BAD_JSONL" --json 2>/dev/null); jl_res_rc=$?
run_bounded "$BIN_DIR/bjsonl" schema "$BAD_JSONL" --strict --json >/dev/null 2>&1; jl_str_rc=$?
bpty_to_out=$(run_bounded "$BIN_DIR/bpty" run --timeout 150 --json -- /bin/sh -c 'exec sleep 10' 2>/dev/null); bpty_to_rc=$?
set -e
case "$jl_res_out" in *'"valid_lines":2'*'"malformed_lines":1'*) [ "$jl_res_rc" -eq 0 ] && ok || fail "bjsonl_resilient" "rc=$jl_res_rc" ;; *) fail "bjsonl_resilient" "$jl_res_out" ;; esac
[ "$jl_str_rc" -eq 1 ] && ok || fail "bjsonl_strict" "expected rc=1, got $jl_str_rc"
case "$bpty_to_out" in *'"timed_out":true'*) [ "$bpty_to_rc" -eq 124 ] && ok || fail "bpty_timeout" "rc=$bpty_to_rc" ;; *) fail "bpty_timeout" "$bpty_to_out" ;; esac

CYC_LOCK="$TMP_ROOT/package.lock"
printf 'Lock { deps: [ LockedDep { name: "a" version: "0.1.0" deps: ["b"] } LockedDep { name: "b" version: "0.1.0" deps: ["a"] } ] }\n' > "$CYC_LOCK"
WATCH_DIR="$TMP_ROOT/wdir"; mkdir -p "$WATCH_DIR"
set +e
bdeps_cyc_out=$(run_bounded "$BIN_DIR/bdeps" cycles "$CYC_LOCK" --json 2>/dev/null); bdeps_cyc_rc=$?
run_bounded "$BIN_DIR/bwatch" --timeout 100 --json "$TMP_ROOT/no_watch_target" >/dev/null 2>&1; bw_miss_rc=$?
bw_to_out=$(run_bounded "$BIN_DIR/bwatch" --timeout 100 --json "$WATCH_DIR" 2>/dev/null); bw_to_rc=$?
set -e
case "$bdeps_cyc_out" in *'"cyclic":true'*'"cycle_count":1'*) [ "$bdeps_cyc_rc" -eq 0 ] && ok || fail "bdeps_cycle" "rc=$bdeps_cyc_rc" ;; *) fail "bdeps_cycle" "$bdeps_cyc_out" ;; esac
[ "$bw_miss_rc" -eq 2 ] && ok || fail "bwatch_missing" "expected rc=2, got $bw_miss_rc"
case "$bw_to_out" in *'"timed_out":true'*) [ "$bw_to_rc" -eq 124 ] && ok || fail "bwatch_timeout" "rc=$bw_to_rc" ;; *) fail "bwatch_timeout" "$bw_to_out" ;; esac

# 2k. v0.3.0 adversarial smoke checks: bpoly untagged --strict & caps, bmcp --list-tools & invalid --max-bytes
POLY_DIR="$TMP_ROOT/poly_smoke"; mkdir -p "$POLY_DIR"
printf '/// smoke\nnamespace smoke\n// TODO(blood 0.0.28): untagged shim\npub fn f() -> u64 { 1 }\n' > "$POLY_DIR/smoke.blood"
set +e
bpoly_scan_out=$(run_bounded "$BIN_DIR/bpoly" scan "$POLY_DIR" --toolchain 0.0.28 --strict --json 2>/dev/null); bpoly_scan_rc=$?
bmcp_list_out=$(run_bounded "$BIN_DIR/bmcp" --list-tools --json 2>/dev/null); bmcp_list_rc=$?
run_bounded "$BIN_DIR/bmcp" --max-bytes 0 --json >/dev/null 2>&1; bmcp_bad_rc=$?
set -e
case "$bpoly_scan_out" in *'"schema_version":"bpoly.scan.v1"'*'"untagged":['*) [ "$bpoly_scan_rc" -eq 1 ] && ok || fail "bpoly_scan_strict" "rc=$bpoly_scan_rc" ;; *) fail "bpoly_scan_strict" "$bpoly_scan_out" ;; esac
case "$bmcp_list_out" in *'"bgit_snap"'*'"bpoly_caps"'*) [ "$bmcp_list_rc" -eq 0 ] && ok || fail "bmcp_list_tools" "rc=$bmcp_list_rc" ;; *) fail "bmcp_list_tools" "$bmcp_list_out" ;; esac
[ "$bmcp_bad_rc" -eq 2 ] && ok || fail "bmcp_max_bytes_zero" "expected rc=2, got $bmcp_bad_rc"

# ---------------------------------------------------------------------------
# 3. All 24 binaries: --version --json, --help, -- --help, --json=false|true|xyz, empty & garbage
# ---------------------------------------------------------------------------
GARBAGE_FILE="$TMP_ROOT/garbage.bin"; dd if=/dev/urandom of="$GARBAGE_FILE" bs=4096 count=1 2>/dev/null
SAMPLE_YML="$TMP_ROOT/simple.yml"; printf 'a: 1\n' > "$SAMPLE_YML"
SAMPLE_MD="$TMP_ROOT/simple.md"; printf '# Title\n\nBody.\n' > "$SAMPLE_MD"
SAMPLE_MMD="$TMP_ROOT/simple.mmd"; printf 'flowchart LR\n  A --> B\n' > "$SAMPLE_MMD"
SAFE_TAR="$TMP_ROOT/safe.tar"; make_single_tar "ok.txt" "$SAFE_TAR"

check_no_crash() {
    label="$1"; shift
    set +e; run_bounded "$@" >/dev/null 2>&1; rc=$?; set -e
    if is_crash_rc "$rc"; then fail "$label" "crashed or timed out with rc=$rc"; else ok; fi
}

check_json_contract() {
    tool="$1"; shift
    set +e
    run_bounded "$@" --json=false >/dev/null 2>&1; jf_rc=$?
    run_bounded "$@" --json=true >/dev/null 2>&1; jt_rc=$?
    run_bounded "$@" --json=xyz >/dev/null 2>&1; jx_rc=$?
    set -e
    if is_crash_rc "$jf_rc" || [ "$jf_rc" -eq 2 ]; then fail "${tool}_json_false" "rc=$jf_rc"; else ok; fi
    if is_crash_rc "$jt_rc" || [ "$jt_rc" -eq 2 ]; then fail "${tool}_json_true" "rc=$jt_rc"; else ok; fi
    [ "$jx_rc" -eq 2 ] && ok || fail "${tool}_json_xyz" "expected rc=2, got $jx_rc"
}

VERSIONS_FILE="$TMP_ROOT/versions.tsv"; : > "$VERSIONS_FILE"
for tool in $ALL_TOOLS; do
    set +e
    run_bounded "$BIN_DIR/$tool" --help >/dev/null 2>&1; h_rc=$?
    v_out=$(run_bounded "$BIN_DIR/$tool" --version --json 2>/dev/null); v_rc=$?
    set -e
    [ "$h_rc" -eq 0 ] && ok || fail "help_$tool" "rc=$h_rc"
    if [ "$v_rc" -ne 0 ]; then fail "version_$tool" "rc=$v_rc"
    else printf '%s\t%s\n' "$tool" "$v_out" >> "$VERSIONS_FILE"; ok; fi

    set +e; (cd "$TMP_ROOT" && run_bounded "$BIN_DIR/$tool" -- --help >/dev/null 2>&1); dd_rc=$?; set -e
    if [ "$dd_rc" -eq 0 ] || is_crash_rc "$dd_rc"; then fail "dd_help_$tool" "rc=$dd_rc"; else ok; fi

    case "$tool" in
        blog)      check_json_contract "$tool" "$BIN_DIR/blog" "$EMPTY_FILE" ;;
        bmap)      check_json_contract "$tool" "$BIN_DIR/bmap" "$SAMPLE_MD" ;;
        byq)       check_json_contract "$tool" "$BIN_DIR/byq" check "$SAMPLE_YML" ;;
        bgit)      check_json_contract "$tool" "$BIN_DIR/bgit" -C "$REPO_ROOT" status ;;
        bpdf)      check_json_contract "$tool" "$BIN_DIR/bpdf" info "$EMPTY_FILE" ;;
        bgguf)     check_json_contract "$tool" "$BIN_DIR/bgguf" info "$EMPTY_FILE" ;;
        bxml)      check_json_contract "$tool" "$BIN_DIR/bxml" stats "$VALID_XML" ;;
        bparq)     check_json_contract "$tool" "$BIN_DIR/bparq" info "$EMPTY_FILE" ;;
        bmermaid)  check_json_contract "$tool" "$BIN_DIR/bmermaid" check "$SAMPLE_MMD" ;;
        bimg)      check_json_contract "$tool" "$BIN_DIR/bimg" info "$UNSUP_SVG" ;;
        bdiff)     check_json_contract "$tool" "$BIN_DIR/bdiff" stat "$TMP_ROOT/diff_a.txt" "$TMP_ROOT/diff_b.txt" ;;
        bsql)      check_json_contract "$tool" "$BIN_DIR/bsql" info "$TEST_DB" ;;
        bbin)      check_json_contract "$tool" "$BIN_DIR/bbin" inspect "$BIN_DIR/bdiff" ;;
        benv)      check_json_contract "$tool" "$BIN_DIR/benv" check "$CANARY_ENV" ;;
        bdoc)      check_json_contract "$tool" "$BIN_DIR/bdoc" toc "$SAMPLE_MD" ;;
        barc)      check_json_contract "$tool" "$BIN_DIR/barc" inspect "$SAFE_TAR" ;;
        bjsonl)    check_json_contract "$tool" "$BIN_DIR/bjsonl" schema "$BAD_JSONL" ;;
        bpty)      check_json_contract "$tool" "$BIN_DIR/bpty" run --timeout 1000 --cmd /bin/true ;;
        bdeps)     check_json_contract "$tool" "$BIN_DIR/bdeps" summary "$CYC_LOCK" ;;
        bwatch)
            set +e
            run_bounded "$BIN_DIR/bwatch" --timeout 60 --json=false "$WATCH_DIR" >/dev/null 2>&1; bw_jf=$?
            run_bounded "$BIN_DIR/bwatch" --timeout 60 --json=true "$WATCH_DIR" >/dev/null 2>&1; bw_jt=$?
            run_bounded "$BIN_DIR/bwatch" --timeout 60 --json=xyz "$WATCH_DIR" >/dev/null 2>&1; bw_jx=$?
            set -e
            [ "$bw_jf" -eq 124 ] && ok || fail "bwatch_json_false" "expected rc=124, got $bw_jf"
            [ "$bw_jt" -eq 124 ] && ok || fail "bwatch_json_true" "expected rc=124, got $bw_jt"
            [ "$bw_jx" -eq 2 ] && ok || fail "bwatch_json_xyz" "expected rc=2, got $bw_jx"
            ;;
        bslot)     check_json_contract "$tool" "$BIN_DIR/bslot" status ;;
        bpoly)     check_json_contract "$tool" "$BIN_DIR/bpoly" scan "$WATCH_DIR" ;;
        bmcp)      check_json_contract "$tool" "$BIN_DIR/bmcp" --list-tools ;;
        busyblood) check_json_contract "$tool" "$BIN_DIR/busyblood" --list ;;
    esac

    for pair in "empty:$EMPTY_FILE" "garbage:$GARBAGE_FILE"; do
        kind="${pair%%:*}"; fpath="${pair#*:}"
        case "$tool" in
            blog)      check_no_crash "${tool}_${kind}" "$BIN_DIR/blog" "$fpath" ;;
            bmap)      check_no_crash "${tool}_${kind}" "$BIN_DIR/bmap" "$fpath" ;;
            byq)       check_no_crash "${tool}_${kind}" "$BIN_DIR/byq" json "$fpath" ;;
            bgit)      check_no_crash "${tool}_${kind}" "$BIN_DIR/bgit" snap "$fpath" ;;
            bpdf)      check_no_crash "${tool}_${kind}" "$BIN_DIR/bpdf" info "$fpath" ;;
            bgguf)     check_no_crash "${tool}_${kind}" "$BIN_DIR/bgguf" info "$fpath" ;;
            bxml)      check_no_crash "${tool}_${kind}" "$BIN_DIR/bxml" stats "$fpath" ;;
            bparq)     check_no_crash "${tool}_${kind}" "$BIN_DIR/bparq" info "$fpath" ;;
            bmermaid)  check_no_crash "${tool}_${kind}" "$BIN_DIR/bmermaid" check "$fpath" ;;
            bimg)      check_no_crash "${tool}_${kind}" "$BIN_DIR/bimg" info "$fpath" ;;
            bdiff)     check_no_crash "${tool}_${kind}" "$BIN_DIR/bdiff" check "$fpath" "$EMPTY_FILE" ;;
            bsql)      check_no_crash "${tool}_${kind}" "$BIN_DIR/bsql" info "$fpath" ;;
            bbin)      check_no_crash "${tool}_${kind}" "$BIN_DIR/bbin" inspect "$fpath" ;;
            benv)      check_no_crash "${tool}_${kind}" "$BIN_DIR/benv" check "$fpath" ;;
            bdoc)      check_no_crash "${tool}_${kind}" "$BIN_DIR/bdoc" toc "$fpath" ;;
            barc)      check_no_crash "${tool}_${kind}" "$BIN_DIR/barc" inspect "$fpath" ;;
            bjsonl)    check_no_crash "${tool}_${kind}" "$BIN_DIR/bjsonl" schema "$fpath" ;;
            bpty)      check_no_crash "${tool}_${kind}" "$BIN_DIR/bpty" run --timeout 500 -- "$fpath" ;;
            bdeps)     check_no_crash "${tool}_${kind}" "$BIN_DIR/bdeps" summary "$fpath" ;;
            bwatch)
                set +e; run_bounded "$BIN_DIR/bwatch" --timeout 60 "$fpath" >/dev/null 2>&1; bw_rc=$?; set -e
                if [ "$bw_rc" -eq 124 ] || [ "$bw_rc" -eq 0 ] || [ "$bw_rc" -eq 1 ] || [ "$bw_rc" -eq 2 ]; then ok
                else fail "${tool}_${kind}" "unexpected rc=$bw_rc"; fi
                ;;
            bslot)     check_no_crash "${tool}_${kind}" "$BIN_DIR/bslot" run --no-cgroup -- "$fpath" ;;
            bpoly)     check_no_crash "${tool}_${kind}" "$BIN_DIR/bpoly" scan "$fpath" ;;
            bmcp)      check_no_crash "${tool}_${kind}" "$BIN_DIR/bmcp" --root "$fpath" ;;
            busyblood) check_no_crash "${tool}_${kind}" "$BIN_DIR/busyblood" for "$fpath" ;;
        esac
    done
done
if bun -e 'const fs=require("fs"); const ms=[...fs.readFileSync(process.argv[2],"utf8").matchAll(/^[ \t]*pub[ \t]+const[ \t]+TOOLKIT_VERSION:[ \t]*str[ \t]*=[ \t]*"([^"]+)"[ \t]*$/gm)]; if (ms.length!==1||!ms[0][1]) throw new Error("expected exactly 1 TOOLKIT_VERSION in " + process.argv[2] + " (found " + ms.length + ")"); const expectedVersion=ms[0][1]; for (const ln of fs.readFileSync(process.argv[1],"utf8").trim().split("\n").filter(Boolean)) { const [t,s]=ln.split("\t"); const j=JSON.parse(s); if (j.name!==t||j.version!==expectedVersion||j.blood!=="0.0.28"||j.impl!=="blood"||!j.arch) throw new Error(t+":"+s+" (expected version "+expectedVersion+")"); }' "$VERSIONS_FILE" "$REPO_ROOT/libs/bcore/version.blood"; then ok; else fail "version_json_schema" "invalid --version --json schema or version mismatch"; fi

ELAPSED_MS=$(( $(now_ms) - T_START ))
if [ "$FAIL" -eq 0 ]; then
    echo "Ratchet gate summary: PASS=$PASS FAIL=0 elapsed=${ELAPSED_MS}ms (24 bins, byq_mergebomb=${mb_ms}ms)"
    exit 0
else
    echo "Ratchet gate summary: FAIL ($FAIL failure(s), elapsed=${ELAPSED_MS}ms)" >&2
    exit 1
fi
