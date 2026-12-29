#!/bin/sh
set -eu

# End-to-end regression test proving all 8 busyblood libraries (bcore, bjson, bsched, bseed, bio, blex, bwalk, btest)
# lock, type-check, lint (0 findings), and pass tests when imported as external `.Git` dependencies.
#
# Usage:
#   sh scripts/test-git-libs.sh [REPO_PATH] [GIT_REV]
# Defaults:
#   REPO_PATH = $PWD
#   GIT_REV   = HEAD of REPO_PATH

REPO_ARG="${1:-$PWD}"
if [ ! -d "$REPO_ARG" ]; then
    echo "FAIL [test-git-libs]: repo directory does not exist: $REPO_ARG" >&2
    exit 1
fi
REPO=$(CDPATH='' cd -- "$REPO_ARG" && pwd)

case "$REPO" in
    *'"'*|*'\\'*|*'
'*)
        echo "FAIL [test-git-libs]: repo path contains unsupported characters: $REPO" >&2
        exit 1
        ;;
esac

if ! git -C "$REPO" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    echo "FAIL [test-git-libs]: not a git repository: $REPO" >&2
    exit 1
fi

REV_ARG="${2:-HEAD}"
REV=$(git -C "$REPO" rev-parse --verify "${REV_ARG}^{commit}" 2>/dev/null) || {
    echo "FAIL [test-git-libs]: cannot resolve git commit '$REV_ARG' in $REPO" >&2
    exit 1
}

if [ "$REV_ARG" = "HEAD" ] && [ -n "$(git -C "$REPO" status --porcelain -- libs 2>/dev/null || true)" ]; then
    echo "WARN [test-git-libs]: uncommitted changes under libs/ in $REPO; testing committed HEAD ($REV)" >&2
fi

if [ -z "${HOME:-}" ]; then
    echo "FAIL [test-git-libs]: HOME must be set to place isolated BLOOD_DB outside /tmp" >&2
    exit 1
fi

CACHE_BASE="${XDG_CACHE_HOME:-$HOME/.cache}"
case "$CACHE_BASE" in
    /tmp|/tmp/*) CACHE_BASE="$HOME/.cache" ;;
esac
mkdir -p "$CACHE_BASE"

TMP_WORK=$(mktemp -d "${TMPDIR:-/tmp}/busyblood-git-libs.XXXXXX")
TMP_DB=$(mktemp -d "$CACHE_BASE/busyblood-git-libs-db.XXXXXX")

cleanup() {
    rm -rf "$TMP_WORK" "$TMP_DB"
}
trap cleanup EXIT INT TERM

CONSUMER="$TMP_WORK/consumer"
mkdir -p "$CONSUMER"

cat > "$CONSUMER/package.blood" <<EOF
/// Standalone external .Git consumer regression package for all 8 busyblood libraries.
Package {
    name: "consumer"
    src: "."
    entry: "consumer.main"
    caps: [.Env, .Fs, .Stdio, .Random]
    test_caps: [.Env, .Fs, .Stdio, .Random]
    deps: [
        Dep { name: "bcore", source: .Git { url: "file://${REPO}", rev: "${REV}", path: "libs/bcore" }, caps: [] }
        Dep { name: "bjson", source: .Git { url: "file://${REPO}", rev: "${REV}", path: "libs/bjson" }, caps: [] }
        Dep { name: "bsched", source: .Git { url: "file://${REPO}", rev: "${REV}", path: "libs/bsched" }, caps: [] }
        Dep { name: "bseed", source: .Git { url: "file://${REPO}", rev: "${REV}", path: "libs/bseed" }, caps: [.Random] }
        Dep { name: "bio", source: .Git { url: "file://${REPO}", rev: "${REV}", path: "libs/bio" }, caps: [.Fs, .Stdio] }
        Dep { name: "blex", source: .Git { url: "file://${REPO}", rev: "${REV}", path: "libs/blex" }, caps: [] }
        Dep { name: "bwalk", source: .Git { url: "file://${REPO}", rev: "${REV}", path: "libs/bwalk" }, caps: [.Fs] }
    ]
    test_deps: [
        Dep { name: "btest", source: .Git { url: "file://${REPO}", rev: "${REV}", path: "libs/btest" }, caps: [] }
    ]
}
EOF

cat > "$CONSUMER/main.blood" <<'EOF'
/// External consumer exercising bcore, bjson, bsched, bseed, bio, blex, and bwalk via .Git dependencies.
namespace consumer

/// Verifies version formatting, JSON error encoding, bsched, bseed, blex, bwalk, and stdout writing.
pub fn main() -> u8 {
    provide { std.sys.SystemEnv, std.sys.SystemFs, std.sys.SystemStdio, std.sys.Random.Live } {
        let arch = bcore.cpu_arch_name(std.os.host_arch_raw())
        let ver = bcore.format_version_json("consumer", bcore.TOOLKIT_VERSION, arch)
        let err_line = bjson.encode_error("sample")
        let cmd_argv: Vec<str> = ["cargo", "build", "--release"]
        let bkt = bsched.classify_command(cmd_argv.view_of())
        let nbnc = blex.count_rust_prod_nbnc("fn a() {}\n#[cfg(test)]\nmod t { fn b() {} }\n")
        let lang_ok = bwalk.language_for_path("src/lib.rs", true) == .Some("rust")
        let key_ok = try {
            let _ = bseed.random_sip_key()?
            true
        } catch {
            std.os.Errno { .. } => false,
        }
        if !key_ok || err_line.is_empty() || !(bkt is .Heavy) || nbnc != 1 || !lang_ok {
            return 1u8
        }
        bio.write_stdout("consumer", ver)
    }
}
EOF

cat > "$CONSUMER/consumer_tests.blood" <<'EOF'
/// Integration tests exercising all 8 .Git-imported libraries (bcore, bjson, bsched, bseed, bio, blex, bwalk, btest).
namespace consumer

test "external .Git imports work across bcore, bjson, bsched, bseed, bio, blex, bwalk, and btest" {
    assert bcore.cpu_arch_name(.Some(.X86_64)) == "x86_64"
    assert bcore.cpu_arch_name(.Some(.Aarch64)) == "aarch64"
    assert bcore.cpu_arch_name(.None) == "unknown"

    let psi = bsched.parse_psi_memory("some avg10=0.00 avg60=0.00 avg300=0.00 total=0\nfull avg10=0.00 avg60=0.00 avg300=0.00 total=0\n")?
    let mem = bsched.parse_meminfo("MemTotal: 32000000 kB\nMemAvailable: 16000000 kB\nSwapTotal: 16000000 kB\nSwapFree: 12000000 kB\n")?
    assert bsched.recommend_jobs(14u32, .Heavy, psi, mem) == 7u32
    let st = bsched.BudgetState.new(bsched.default_max_ram_mb(mem))
    assert st.admit(.Heavy, bsched.default_ram_mb(.Heavy), psi, mem).is_admit()

    assert blex.is_ident_b('z')
    assert blex.ascii_lower("AbC") == "abc"
    assert blex.count_rust_prod_nbnc("fn a() {}\n#[cfg(test)]\nmod tests { fn t() {} }\n") == 1
    assert !blex.blank_strings_and_comments("x = \"secret\" # c\n", "python").contains("secret")

    assert bwalk.language_for_path("main.blood", true) == .Some("blood")
    assert bwalk.is_test_path("tests/unit.rs")
    assert bwalk.glob_match("src/app.rs", "src/*.rs")

    provide { std.sys.MemFs } {
        std.sys.Fs.make_dir_all("/r/src")?
        std.sys.write_text("/r/src/a.rs", "fn a() {}\n")?
        let rels = bwalk.walk_repo_rel("/r", bwalk.WalkOptions.default())?
        assert rels.len() == 1 && rels[0] == "src/a.rs"
        assert bwalk.resolve_confined("/r", "src/a.rs")? == "/r/src/a.rs"
    }

    let arch = bcore.cpu_arch_name(std.os.host_arch_raw())
    let vj = bcore.format_version_json("consumer", bcore.TOOLKIT_VERSION, arch)
    let vcur = std.json.Cursor.new(vj)
    assert vcur.field("name")?.as_str()? == "consumer"
    assert vcur.field("version")?.as_str()? == bcore.TOOLKIT_VERSION
    assert vcur.field("arch")?.as_str()? == arch

    let ej = bjson.encode_error("probe")
    let ecur = std.json.Cursor.new(ej)
    assert !ecur.field("ok")?.as_bool()?
    assert ecur.field("error")?.as_str()? == "probe"

    let dm: std.SecureMap<str, u64> = btest.secure_map_deterministic()
    dm.insert("k", 7u64)
    assert dm.get_cloned_str("k") == .Some(7u64)

    provide { std.sys.Random.Live, std.sys.Stdio.Capture } {
        let key = bseed.random_sip_key()?
        let sm: std.SecureMap<str, u64> = std.SecureMap.with_key(key)
        sm.insert("live", 1u64)
        assert sm.get_cloned_str("live") == .Some(1u64)

        let rc = bio.write_stdout("consumer", vj)
        assert rc == 0u8
        assert std.sys.Stdio.Capture.stdout_text()? == vj
    }
}
EOF

echo "test-git-libs: repo=$REPO rev=$REV"
(
    cd "$CONSUMER"
    BLOOD_PKG_ALLOW_LOCAL=1 BLOOD_DB="$TMP_DB/consumer" blood pkg lock
    for dep in bcore bjson bsched bseed bio blex bwalk btest; do
        if ! grep -Fq "name: \"$dep\"" package.lock; then
            echo "FAIL [test-git-libs]: package.lock missing locked dep '$dep'" >&2
            exit 1
        fi
    done

    BLOOD_PKG_ALLOW_LOCAL=1 BLOOD_DB="$TMP_DB/consumer" blood check

    lint_out=$(BLOOD_PKG_ALLOW_LOCAL=1 BLOOD_DB="$TMP_DB/consumer" blood lint --json)
    bun - "$lint_out" <<'BUNEOF'
const raw = process.argv[2].trim();
if (!raw) {
  console.error("FAIL [test-git-libs]: empty blood lint --json output");
  process.exit(1);
}
const obj = JSON.parse(raw);
if (
  obj.count !== 0 ||
  obj.errors !== 0 ||
  obj.warnings !== 0 ||
  obj.advice !== 0 ||
  !Array.isArray(obj.findings) ||
  obj.findings.length !== 0
) {
  console.error(`FAIL [test-git-libs]: expected 0 lint findings, got:\n${raw}`);
  process.exit(1);
}
BUNEOF

    BLOOD_PKG_ALLOW_LOCAL=1 BLOOD_DB="$TMP_DB/consumer" blood test
)

# Also verify standalone transitive resolution when importing only bio via .Git
BIO_ONLY="$TMP_WORK/bio-only"
mkdir -p "$BIO_ONLY"

cat > "$BIO_ONLY/package.blood" <<EOF
/// Transitive .Git consumer importing only bio (must lock bcore + bjson automatically).
Package {
    name: "bio_only"
    src: "."
    entry: "bio_only.main"
    caps: [.Fs, .Stdio]
    deps: [
        Dep { name: "bio", source: .Git { url: "file://${REPO}", rev: "${REV}", path: "libs/bio" }, caps: [.Fs, .Stdio] }
    ]
}
EOF

cat > "$BIO_ONLY/main.blood" <<'EOF'
/// Verifies bio works standalone via .Git without explicit bcore/bjson deps.
namespace bio_only

/// Writes a line through bio.write_stdout using only a direct bio .Git dependency.
pub fn main() -> u8 {
    provide { std.sys.SystemFs, std.sys.SystemStdio } {
        bio.write_stdout("bio_only", "ok\n")
    }
}
EOF

(
    cd "$BIO_ONLY"
    BLOOD_PKG_ALLOW_LOCAL=1 BLOOD_DB="$TMP_DB/bio-only" blood pkg lock
    for dep in bio bcore bjson; do
        if ! grep -Fq "name: \"$dep\"" package.lock; then
            echo "FAIL [test-git-libs]: bio-only package.lock missing transitive dep '$dep'" >&2
            exit 1
        fi
    done
    BLOOD_PKG_ALLOW_LOCAL=1 BLOOD_DB="$TMP_DB/bio-only" blood check
)

echo "test-git-libs: PASS (8/8 .Git deps + standalone bio transitive lock, check, lint=0, and test)"
