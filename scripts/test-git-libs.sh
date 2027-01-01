#!/bin/sh
set -eu

# End-to-end regression test proving all 22 busyblood libraries (bcore, bjson, bcrypto, bstats, bsched, bseed, bio, blex, bwalk, basync, bmotion, bhtml, burl, bnet, badblock, bproxy, bhttp_mw, bpinyin, bthumbhash, bmodel, bbpe, btest)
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
/// Standalone external .Git consumer regression package for all 22 busyblood libraries.
Package {
    name: "consumer"
    src: "."
    entry: "consumer.main"
    caps: [.Env, .Fs, .Stdio, .Random, .Scheduler]
    test_caps: [.Env, .Fs, .Stdio, .Random, .Scheduler]
    deps: [
        Dep { name: "bcore", source: .Git { url: "file://${REPO}", rev: "${REV}", path: "libs/bcore" }, caps: [] }
        Dep { name: "bjson", source: .Git { url: "file://${REPO}", rev: "${REV}", path: "libs/bjson" }, caps: [] }
        Dep { name: "bcrypto", source: .Git { url: "file://${REPO}", rev: "${REV}", path: "libs/bcrypto" }, caps: [] }
        Dep { name: "bstats", source: .Git { url: "file://${REPO}", rev: "${REV}", path: "libs/bstats" }, caps: [] }
        Dep { name: "bsched", source: .Git { url: "file://${REPO}", rev: "${REV}", path: "libs/bsched" }, caps: [] }
        Dep { name: "bseed", source: .Git { url: "file://${REPO}", rev: "${REV}", path: "libs/bseed" }, caps: [.Random] }
        Dep { name: "bio", source: .Git { url: "file://${REPO}", rev: "${REV}", path: "libs/bio" }, caps: [.Fs, .Stdio] }
        Dep { name: "blex", source: .Git { url: "file://${REPO}", rev: "${REV}", path: "libs/blex" }, caps: [] }
        Dep { name: "bwalk", source: .Git { url: "file://${REPO}", rev: "${REV}", path: "libs/bwalk" }, caps: [.Fs] }
        Dep { name: "basync", source: .Git { url: "file://${REPO}", rev: "${REV}", path: "libs/basync" }, caps: [.Fs, .Scheduler] }
        Dep { name: "bmotion", source: .Git { url: "file://${REPO}", rev: "${REV}", path: "libs/bmotion" }, caps: [] }
        Dep { name: "bhtml", source: .Git { url: "file://${REPO}", rev: "${REV}", path: "libs/bhtml" }, caps: [] }
        Dep { name: "burl", source: .Git { url: "file://${REPO}", rev: "${REV}", path: "libs/burl" }, caps: [] }
        Dep { name: "bnet", source: .Git { url: "file://${REPO}", rev: "${REV}", path: "libs/bnet" }, caps: [] }
        Dep { name: "badblock", source: .Git { url: "file://${REPO}", rev: "${REV}", path: "libs/badblock" }, caps: [] }
        Dep { name: "bproxy", source: .Git { url: "file://${REPO}", rev: "${REV}", path: "libs/bproxy" }, caps: [] }
        Dep { name: "bhttp_mw", source: .Git { url: "file://${REPO}", rev: "${REV}", path: "libs/bhttp_mw" }, caps: [] }
        Dep { name: "bpinyin", source: .Git { url: "file://${REPO}", rev: "${REV}", path: "libs/bpinyin" }, caps: [] }
        Dep { name: "bthumbhash", source: .Git { url: "file://${REPO}", rev: "${REV}", path: "libs/bthumbhash" }, caps: [] }
        Dep { name: "bmodel", source: .Git { url: "file://${REPO}", rev: "${REV}", path: "libs/bmodel" }, caps: [] }
        Dep { name: "bbpe", source: .Git { url: "file://${REPO}", rev: "${REV}", path: "libs/bbpe" }, caps: [] }
    ]
    test_deps: [
        Dep { name: "btest", source: .Git { url: "file://${REPO}", rev: "${REV}", path: "libs/btest" }, caps: [] }
    ]
}
EOF

cat > "$CONSUMER/main.blood" <<'EOF'
/// External consumer exercising all 21 runtime busyblood libraries via .Git dependencies.
namespace consumer

/// Verifies version formatting, JSON strict/canonical encoding, bcrypto, bstats, bsched, bseed, blex, bwalk, basync, bmotion, bhtml, burl, bnet, badblock, and stdout writing.
pub fn main() -> u8 {
    provide { std.sys.SystemEnv, std.sys.SystemFs, std.sys.SystemStdio, std.sys.Random.Live } {
        let arch = bcore.cpu_arch_name(std.os.host_arch_raw())
        let ver = bcore.format_version_json("consumer", bcore.TOOLKIT_VERSION, arch)
        let err_line = bjson.encode_error("sample")
        let strict_res = try {
            let parsed = bjson.parse_strict("{\"b\":1e16,\"a\":-0.0}", bjson.ParseLimits.default())?
            bjson.emit_canonical(parsed)?
        }
        let strict_ok = strict_res == .Ok("{\"a\":-0.0,\"b\":1e+16}")
        let crypto_ok = bcrypto.sha256_text("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad" &&
            bcrypto.ct_eq(bcrypto.sha256_bytes("abc"), bcrypto.sha256_bytes("abc"))
        let stats_ok = bstats.clopper_pearson_upper(0u64, 10_000u64, 1e-4) > 0.0009
        let cmd_argv: Vec<str> = ["cargo", "build", "--release"]
        let bkt = bsched.classify_command(cmd_argv.view_of())
        let nbnc = blex.count_rust_prod_nbnc("fn a() {}\n#[cfg(test)]\nmod t { fn b() {} }\n")
        let lang_ok = bwalk.language_for_path("src/lib.rs", true) == .Some("rust")
        let n = basync.Notify.new()
        n.notify_one()
        let async_ok = n.try_consume()
        basync.Notify.close(move n)
        let spring_ok = bmotion.liquid_spring_step(bmotion.LiquidSpringInput {
            pos: 100.0, vel: 0.0, target: 100.0, start: 0.0,
            k: bmotion.PRESET_POURED.k, c: bmotion.PRESET_POURED.c,
            dt: 0.016, max_overshoot_permille: bmotion.LIQUID_DEFAULT_OVERSHOOT_PERMILLE,
        }).settled
        let html_ok = bhtml.decode_html_entities("A&amp;B") == "A&B"
        let url_ok = burl.classify_omnibox("youtube.com") == burl.OmniboxKind.Url { canonical: "https://youtube.com/" }
        let net_ok = bnet.is_public_hostname("example.com") &&
            bnet.is_public_ipv4(1, 1, 1, 1) &&
            !bnet.is_public_ipv4(127, 0, 0, 1)
        let ab_ok = badblock.match_domain("ads.tracker.example", "tracker.example") &&
            badblock.compile("||tracker.example^\n") is .Ok(_)
        let proxy_ok = bproxy.parse_proxy_url("socks5h://127.0.0.1:1080") is .Ok(_) &&
            bproxy.should_bypass_proxy("10.0.0.0/8", "10.1.2.3", .None)
        let mw_ok = bhttp_mw.accepts_gzip("gzip, deflate") && !bhttp_mw.accepts_gzip("gzip;q=0")
        let py_ok = bpinyin.to_pinyin_initials("星际穿越") == "xjcy"
        let th_ok = bthumbhash.Orientation.Rotate90.swaps_dimensions()
        let model_ok = bmodel.ggml_row_bytes(bmodel.GGML_Q4_0, 32u64) == .Some(18u64)
        let bpe_ok = bbpe.crc32c(b"123456789") == 0xE306_9283u32
        let key_ok = try {
            let _ = bseed.random_sip_key()?
            true
        } catch {
            std.os.Errno { .. } => false,
        }
        if !key_ok || err_line.is_empty() || !strict_ok || !crypto_ok || !stats_ok || !(bkt is .Heavy) || nbnc != 1 || !lang_ok || !async_ok || !spring_ok || !html_ok || !url_ok || !net_ok || !ab_ok || !proxy_ok || !mw_ok || !py_ok || !th_ok || !model_ok || !bpe_ok {
            return 1u8
        }
        bio.write_stdout("consumer", ver)
    }
}
EOF

cat > "$CONSUMER/consumer_tests.blood" <<'EOF'
/// Integration tests exercising all 22 .Git-imported libraries (bcore, bjson, bcrypto, bstats, bsched, bseed, bio, blex, bwalk, basync, bmotion, bhtml, burl, bnet, badblock, bproxy, bhttp_mw, bpinyin, bthumbhash, bmodel, bbpe, btest).
namespace consumer

test "external .Git imports work across all 22 busyblood libraries" {
    assert bcore.cpu_arch_name(.Some(.X86_64)) == "x86_64"
    assert bcore.cpu_arch_name(.Some(.Aarch64)) == "aarch64"
    assert bcore.cpu_arch_name(.None) == "unknown"

    // bcrypto SHA-256, HMAC-SHA256, ct_eq, and Xoshiro256StarStar
    assert bcrypto.sha256_text("") == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
    assert bcrypto.hmac_sha256_hex("Jefe", "what do ya want for nothing?") ==
        "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843"
    assert bcrypto.ct_eq("same", "same") && !bcrypto.ct_eq("same", "diff")
    let xo = bcrypto.Xoshiro256StarStar.from_seed(77u64)
    assert xo.next_u64() == 0x7075f9263cea6413u64

    // bstats beta, bootstrap, sign-flip, and Holm-Bonferroni
    assert bstats.clopper_pearson_upper(0u64, 10_000u64, 1e-4).to_bits() == 0x3f4e2aa2f45d9c32u64
    let deltas: [f64; 8] = [0.25, -0.05, 0.4, 0.1, 0.3, 0.15, -0.1, 0.5]
    let boot = bstats.task_cluster_paired_bootstrap(deltas, 1000u64, 0.05, 77u64)?
    assert boot.lcb.to_bits() == 0x3fb3333333333333u64
    let sf = bstats.exact_sign_flip_p_value(deltas, 7u64, 1000u64)?
    assert sf > 0.0 && sf <= 1.0
    let hb = bstats.holm_bonferroni_stepdown([0.04, 0.01, 0.02, 0.03], 0.05)?
    assert !hb[0] && hb[1] && !hb[2] && !hb[3]

    // bjson strict RFC 8259 parser + dup-key helpers + canonical emitter + SHA-256 interop
    let parsed = bjson.parse_strict("{\"z\":1e15,\"a\":1000000000000000.25,\"u\":\"\u{00e9}\u{1f600}\"}", bjson.ParseLimits.default())?
    let canon = bjson.emit_canonical(parsed)?
    assert canon == "{\"a\":1000000000000000.2,\"u\":\"\\u00e9\\ud83d\\ude00\",\"z\":1000000000000000.0}"
    assert bcrypto.is_valid_sha256_hex(bcrypto.sha256_text(canon))
    assert (try bjson.parse_strict("{\"k\":1,\"k\":2}", bjson.ParseLimits.default())) ==
        .Err(bjson.StrictJsonError.DuplicateKey { key: "k" })
    assert bjson.has_duplicate_keys("{\"a\":1,\"a\":2}")

    let psi = bsched.parse_psi_memory("some avg10=0.00 avg60=0.00 avg300=0.00 total=0\nfull avg10=0.00 avg60=0.00 avg300=0.00 total=0\n")?
    let mem = bsched.parse_meminfo("MemTotal: 32000000 kB\nMemAvailable: 16000000 kB\nSwapTotal: 16000000 kB\nSwapFree: 12000000 kB\n")?
    assert bsched.recommend_jobs(14u32, .Heavy, psi, mem) == 7u32
    let st = bsched.BudgetState.new(bsched.default_max_ram_mb(mem))
    assert st.admit(.Heavy, bsched.default_ram_mb(.Heavy), psi, mem).is_admit()
    assert bsched.meminfo_pressure_tier("MemTotal: 100000 kB\nMemAvailable: 5000 kB\n") == 2u64

    assert blex.is_ident_b('z')
    assert blex.ascii_lower("AbC") == "abc"
    assert blex.count_rust_prod_nbnc("fn a() {}\n#[cfg(test)]\nmod tests { fn t() {} }\n") == 1
    assert !blex.blank_strings_and_comments("x = \"secret\" # c\n", "python").contains("secret")

    assert bwalk.language_for_path("main.blood", true) == .Some("blood")
    assert bwalk.is_test_path("tests/unit.rs")
    assert bwalk.glob_match("src/app.rs", "src/*.rs")

    let st_m = bmotion.spring_state_with_preset(0.0, 50.0, bmotion.PRESET_LEADING)
    assert !bmotion.reduced_motion_snap(mut st_m)
    assert st_m.x == 50.0 && st_m.v == 0.0
    let sp = bmotion.StretchPair.new(0.0, 36.0, bmotion.PRESET_LEADING, bmotion.PRESET_TRAILING, 12.0, 68.0)
    assert sp.is_settled()
    let gl = bmotion.GleamState.new(0.4, 0.8)
    assert !gl.active && gl.intensity() == 0.0
    let rt = bmotion.RevealTimer.new(0.1, 0.1)
    assert !rt.is_active() && !rt.is_visible()
    let gb = bmotion.gooey_bridge(bmotion.GooeyBridgeInput {
        ax: 0.0, ay: 0.0, aw: 20.0, ah: 20.0,
        bx: 30.0, by: 0.0, bw: 20.0, bh: 20.0,
        reach: 20.0,
    })
    assert gb.active && gb.strength_permille == 250

    assert bhtml.decode_html_entities("x&amp;y&#65;") == "x&yA"
    assert bhtml.scan_next_tag("<link rel=\"icon\" href=\"/a.png\">", 0, 64) is .Some(_)

    assert burl.parse_url("https://bücher.de/") is .Ok(_)
    assert burl.classify_omnibox("localhost:7123") == burl.OmniboxKind.Url { canonical: "http://localhost:7123/" }

    assert bnet.is_public_hostname("example.com")
    assert bnet.validate_redirect_hop("https://example.com/a", "/b", 0, 3) == .Ok(bnet.RedirectHop.NeedsDnsValidation { url: "https://example.com/b", host: "example.com", port: 443u16 })
    let pub_ips: Vec<str> = ["93.184.216.34"]
    assert bnet.validate_redirect_hop_resolved("https://example.com/a", "/b", 0, 3, pub_ips.view_of()) is .Ok(_)
    let priv_ips: Vec<str> = ["127.0.0.1"]
    assert bnet.validate_redirect_hop_resolved("https://example.com/a", "/b", 0, 3, priv_ips.view_of()) == .Err(bnet.RedirectError.NonPublicTarget)
    assert !bnet.is_public_hostname("router.local")
    assert bnet.is_public_ipv4(93, 184, 216, 34)
    assert !bnet.is_public_ipv4(169, 254, 169, 254)
    assert bnet.validate_raster_magic("<svg/>") == .None
    assert bnet.extract_head_icon_href("<head><link rel=\"icon\" href=\"/f.png\"></head>") == .Some("/f.png")

    assert badblock.match_domain("sub.doubleclick.net", "doubleclick.net")
    assert badblock.compile("||ads.example.org^\n") is .Ok(_)

    assert bproxy.encode_socks5h_connect("example.com", 443u16) is .Ok(_)
    assert bproxy.parse_proxy_url("socks5://127.0.0.1:1080") == .Err(.InvalidScheme)
    assert bhttp_mw.accepts_gzip("gzip")
    assert bhttp_mw.is_compressible_content_type("application/json")
    assert bpinyin.matches_pinyin_query("星际穿越", "xjcy")
    assert bpinyin.search_fold("Amélie") == "amelie"
    assert bthumbhash.Orientation.from_u16(6u16) == .Some(.Rotate90)
    assert bthumbhash.rgba_to_thumb_hash(0u32, 1u32, []) == .Err(.InvalidDimensions)
    assert bmodel.ggml_block_layout(bmodel.GGML_Q8_0) == .Some(bmodel.GgmlBlockLayout { elements: 32u64, bytes: 34u64 })
    assert bmodel.f16_to_f32(bmodel.f32_to_f16(1.5f32)) == 1.5f32
    assert bbpe.unicode_qwen2_class(65u32) == bbpe.UCLS_LETTER
    assert bbpe.crc32c(b"123456789") == 0xE306_9283u32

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

    let (otx, orx) = basync.oneshot<u64>()
    assert otx.send(123u64) == .Ok(())
    assert orx.try_recv() == .Ok(123u64)
    basync.OneshotRx.close(move orx)

    let (wtx, wrx) = basync.watch<u64>(1u64)
    assert wtx.send(2u64) == 1u64
    assert wrx.borrow_and_update() == 2u64
    basync.WatchRx.close(move wrx)
    basync.WatchTx.close(move wtx)

    let (btx, brx) = basync.broadcast<u64>(2u64)
    let _ = btx.send(10u64)
    let _ = btx.send(20u64)
    let _ = btx.send(30u64)
    assert brx.try_recv() == .Err(basync.BroadcastError.Lagged { skipped: 1u64 })
    assert brx.try_recv() == .Ok(20u64)
    basync.BroadcastRx.close(move brx)
    basync.BroadcastTx.close(move btx)

    let rw = basync.RwLock.new<u64>(5u64)
    rw.with_write { mut v => v = 9u64 }
    assert rw.with_read { v => v } == 9u64
    basync.RwLock.close(move rw)

    let cell = basync.OnceCell.new<u64>()
    assert cell.get_or_init() { 42u64 } == 42u64
    basync.OnceCell.close(move cell)

    provide { std.sys.Poll.Test } {
        let r = basync.Reactor.open(8u64)?
        defer { let _ = try basync.Reactor.close(move r) }
        let th = r.schedule_at(50u64)
        let evs: Vec<basync.ReactorEvent> = Vec.new()
        assert r.poll_once(50u64, .Some(0u64), mut evs)? == 1u64
        assert evs[0] == basync.ReactorEvent.TimerFired { handle: th }
    }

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
    for dep in bcore bjson bcrypto bstats bsched bseed bio blex bwalk basync bmotion bhtml burl bnet badblock bproxy bhttp_mw bpinyin bthumbhash bmodel bbpe btest; do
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

# Also verify standalone transitive resolution when importing only bstats via .Git
BSTATS_ONLY="$TMP_WORK/bstats-only"
mkdir -p "$BSTATS_ONLY"

cat > "$BSTATS_ONLY/package.blood" <<EOF
/// Transitive .Git consumer importing only bstats (must lock bcrypto automatically).
Package {
    name: "bstats_only"
    src: "."
    entry: "bstats_only.main"
    caps: []
    deps: [
        Dep { name: "bstats", source: .Git { url: "file://${REPO}", rev: "${REV}", path: "libs/bstats" }, caps: [] }
    ]
}
EOF

cat > "$BSTATS_ONLY/main.blood" <<'EOF'
/// Verifies bstats works standalone via .Git without an explicit bcrypto dep.
namespace bstats_only

/// Runs clopper_pearson_upper using only a direct bstats .Git dependency.
pub fn main() -> u8 {
    let cp = bstats.clopper_pearson_upper(0u64, 10_000u64, 1e-4)
    if cp > 0.0009 && cp < 0.001 { 0u8 } else { 1u8 }
}
EOF

(
    cd "$BSTATS_ONLY"
    BLOOD_PKG_ALLOW_LOCAL=1 BLOOD_DB="$TMP_DB/bstats-only" blood pkg lock
    for dep in bstats bcrypto; do
        if ! grep -Fq "name: \"$dep\"" package.lock; then
            echo "FAIL [test-git-libs]: bstats-only package.lock missing transitive dep '$dep'" >&2
            exit 1
        fi
    done
    BLOOD_PKG_ALLOW_LOCAL=1 BLOOD_DB="$TMP_DB/bstats-only" blood check
)

# Also verify standalone transitive resolution when importing only bnet via .Git
BNET_ONLY="$TMP_WORK/bnet-only"
mkdir -p "$BNET_ONLY"

cat > "$BNET_ONLY/package.blood" <<EOF
/// Transitive .Git consumer importing only bnet (must lock bhtml and burl automatically).
Package {
    name: "bnet_only"
    src: "."
    entry: "bnet_only.main"
    caps: []
    deps: [
        Dep { name: "bnet", source: .Git { url: "file://${REPO}", rev: "${REV}", path: "libs/bnet" }, caps: [] }
    ]
}
EOF

cat > "$BNET_ONLY/main.blood" <<'EOF'
/// Verifies bnet works standalone via .Git without explicit bhtml/burl deps.
namespace bnet_only

/// Extracts a safe head icon href using only a direct bnet .Git dependency.
pub fn main() -> u8 {
    if bnet.extract_head_icon_href("<head><link rel=\"icon\" href=\"/f.png?a=1&amp;b=2\"></head>") == .Some("/f.png?a=1&b=2") {
        0u8
    } else {
        1u8
    }
}
EOF

(
    cd "$BNET_ONLY"
    BLOOD_PKG_ALLOW_LOCAL=1 BLOOD_DB="$TMP_DB/bnet-only" blood pkg lock
    for dep in bnet bhtml burl; do
        if ! grep -Fq "name: \"$dep\"" package.lock; then
            echo "FAIL [test-git-libs]: bnet-only package.lock missing transitive dep '$dep'" >&2
            exit 1
        fi
    done
    BLOOD_PKG_ALLOW_LOCAL=1 BLOOD_DB="$TMP_DB/bnet-only" blood check
)

# Also verify standalone transitive resolution when importing only bproxy via .Git
BPROXY_ONLY="$TMP_WORK/bproxy-only"
mkdir -p "$BPROXY_ONLY"

cat > "$BPROXY_ONLY/package.blood" <<EOF
/// Transitive .Git consumer importing only bproxy (must lock burl automatically).
Package {
    name: "bproxy_only"
    src: "."
    entry: "bproxy_only.main"
    caps: []
    deps: [
        Dep { name: "bproxy", source: .Git { url: "file://${REPO}", rev: "${REV}", path: "libs/bproxy" }, caps: [] }
    ]
}
EOF

cat > "$BPROXY_ONLY/main.blood" <<'EOF'
/// Verifies bproxy works standalone via .Git without an explicit burl dep.
namespace bproxy_only

/// Parses a SOCKS5h proxy URL using only a direct bproxy .Git dependency.
pub fn main() -> u8 {
    if bproxy.parse_proxy_url("socks5h://127.0.0.1:1080") is .Ok(_) &&
        !bproxy.should_bypass_proxy("0.2.1", "192.0.2.1", .None) {
        0u8
    } else {
        1u8
    }
}
EOF

(
    cd "$BPROXY_ONLY"
    BLOOD_PKG_ALLOW_LOCAL=1 BLOOD_DB="$TMP_DB/bproxy-only" blood pkg lock
    for dep in bproxy burl; do
        if ! grep -Fq "name: \"$dep\"" package.lock; then
            echo "FAIL [test-git-libs]: bproxy-only package.lock missing transitive dep '$dep'" >&2
            exit 1
        fi
    done
    BLOOD_PKG_ALLOW_LOCAL=1 BLOOD_DB="$TMP_DB/bproxy-only" blood check
)

# Also verify standalone transitive resolution when importing only bmodel via .Git
BMODEL_ONLY="$TMP_WORK/bmodel-only"
mkdir -p "$BMODEL_ONLY"

cat > "$BMODEL_ONLY/package.blood" <<EOF
/// Transitive .Git consumer importing only bmodel (must lock bjson automatically).
Package {
    name: "bmodel_only"
    src: "."
    entry: "bmodel_only.main"
    caps: []
    deps: [
        Dep { name: "bmodel", source: .Git { url: "file://${REPO}", rev: "${REV}", path: "libs/bmodel" }, caps: [] }
    ]
}
EOF

cat > "$BMODEL_ONLY/main.blood" <<'EOF'
/// Verifies bmodel works standalone via .Git without an explicit bjson dep.
namespace bmodel_only

/// Parses a minimal Safetensors header using only a direct bmodel .Git dependency.
pub fn main() -> u8 {
    let hdr = "{\"a\":{\"dtype\":\"F32\",\"shape\":[1],\"data_offsets\":[0,4]}}"
    let hb: [u8] = hdr
    let buf: std.bytes.Bytes = std.bytes.Bytes.new()
    buf.push_u64_le(hb.len())
    buf.push_bytes(hb)
    buf.push_u32_le(0u32)
    if (try bmodel.parse_safetensors_bytes(buf.view_of())) is .Ok(_) {
        0u8
    } else {
        1u8
    }
}
EOF

(
    cd "$BMODEL_ONLY"
    BLOOD_PKG_ALLOW_LOCAL=1 BLOOD_DB="$TMP_DB/bmodel-only" blood pkg lock
    for dep in bmodel bjson; do
        if ! grep -Fq "name: \"$dep\"" package.lock; then
            echo "FAIL [test-git-libs]: bmodel-only package.lock missing transitive dep '$dep'" >&2
            exit 1
        fi
    done
    BLOOD_PKG_ALLOW_LOCAL=1 BLOOD_DB="$TMP_DB/bmodel-only" blood check
)

echo "test-git-libs: PASS (22/22 .Git deps + standalone bio, bstats, bnet, bproxy, & bmodel transitive lock, check, lint=0, and test)"
