#!/bin/sh
set -eu

# Capability confinement and FFI hygiene verifier for busyblood (24 binaries + 22 libs).
# 1. Structurally parses every libs/*/package.blood and tools/*/package.blood:
#    - verifies top-level Package { ... caps: [...] } is explicitly declared (never fooled by Dep.caps)
#    - verifies every production Dep declares explicit caps: [...] within its target ceiling
#    - enforces 0 .Net everywhere; .Process ONLY tools/{bpty,bslot}; .Clock ONLY tools/{bpty,bslot,bwatch,bsql,bmcp}
#    - enforces exact ceilings on busyblood ([.Env, .Stdio]), bjsonl ([.Env, .Fs, .Stdio, .Random]), bdeps ([.Env, .Fs, .Stdio]), bpoly ([.Env, .Fs, .Stdio, .Scheduler]), bmcp ([.Env, .Fs, .Stdio, .Clock, .Random, .Scheduler]), bcrypto ([]), bstats ([]), blex ([]), bwalk ([.Fs]), basync ([.Fs, .Scheduler]), bmotion ([]), bhtml ([]), burl ([]), bnet ([]), badblock ([]), bproxy ([]), bhttp_mw ([]), bpinyin ([]), bthumbhash ([]), bmodel ([]), bbpe ([])
#    - enforces FFI hygiene: 0 ffi/allow_ffi in libs/*; at most empty Ffi {} on bpty/bwatch; allow_ffi only on {diff,walk,git,pty,watch}
# 2. Verifies zero std.sys.Host and zero btest references across ALL production .blood files.
# 3. Verifies workspace.blood keeps grants: [] clean.
# 4. Runs isolated positive and negative `blood check` proofs confirming compiler rejection of
#    unauthorized .Fs, .Net, and .Process service wiring.

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
REPO_ROOT=$(CDPATH='' cd -- "$SCRIPT_DIR/.." && pwd)
TARGET_ROOT="${1:-$REPO_ROOT}"
if [ ! -d "$TARGET_ROOT" ]; then
    echo "FAIL: target_root: directory does not exist: $TARGET_ROOT" >&2
    exit 1
fi
TARGET_ROOT=$(CDPATH='' cd -- "$TARGET_ROOT" && pwd)
cd "$TARGET_ROOT"

PASS=0
FAIL=0

ok() { PASS=$((PASS + 1)); }
fail() {
    echo "FAIL: $1: $2" >&2
    FAIL=$((FAIL + 1))
}

# 1. Structural manifest & FFI hygiene verification
set +e
manifest_report=$(bun - "$TARGET_ROOT" <<'EOF'
import { existsSync, readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.argv[2];
const manifests: string[] = [];
for (const dir of ["libs", "tools"]) {
  const base = join(root, dir);
  if (!existsSync(base)) continue;
  for (const ent of readdirSync(base, { withFileTypes: true }).sort((a, b) => a.name.localeCompare(b.name))) {
    if (!ent.isDirectory()) continue;
    const mf = join(base, ent.name, "package.blood");
    if (existsSync(mf)) manifests.push(`${dir}/${ent.name}/package.blood`);
  }
}

function stripCommentsAndStrings(src: string): string {
  let out = "";
  let i = 0;
  while (i < src.length) {
    const c = src[i];
    if (c === "/" && src[i + 1] === "/") {
      while (i < src.length && src[i] !== "\n") i++;
      continue;
    }
    if (c === '"') {
      out += '"';
      i++;
      while (i < src.length) {
        if (src[i] === "\\" && i + 1 < src.length) { out += "  "; i += 2; continue; }
        if (src[i] === '"') { out += '"'; i++; break; }
        out += /[A-Za-z0-9._\/-]/.test(src[i]) ? src[i] : " ";
        i++;
      }
      continue;
    }
    out += c;
    i++;
  }
  return out;
}

function extractBalanced(src: string, openIdx: number, openCh: string, closeCh: string): { inner: string; end: number } | null {
  if (src[openIdx] !== openCh) return null;
  let depth = 0;
  for (let i = openIdx; i < src.length; i++) {
    if (src[i] === openCh) depth++;
    else if (src[i] === closeCh) {
      depth--;
      if (depth === 0) return { inner: src.slice(openIdx + 1, i), end: i };
    }
  }
  return null;
}

function findTopLevel(block: string, fieldName: string, kind: "list" | "string" | "block" | "bool"): string[] {
  const found: string[] = [];
  let brace = 0;
  let bracket = 0;
  let i = 0;
  const re = kind === "list"
    ? new RegExp(`^${fieldName}\\s*:\\s*\\[`)
    : kind === "string"
      ? new RegExp(`^${fieldName}\\s*:\\s*"([^"]*)"`)
      : kind === "bool"
        ? new RegExp(`^${fieldName}\\s*:\\s*(true|false)\\b`)
        : new RegExp(`^${fieldName}\\s*:\\s*[A-Za-z_][A-Za-z0-9_]*\\s*\\{`);
  while (i < block.length) {
    const c = block[i];
    if (c === "{") { brace++; i++; continue; }
    if (c === "}") { brace--; i++; continue; }
    if (c === "[") { bracket++; i++; continue; }
    if (c === "]") { bracket--; i++; continue; }
    if (brace === 0 && bracket === 0 && (i === 0 || !/[A-Za-z0-9_]/.test(block[i - 1]))) {
      const m = block.slice(i).match(re);
      if (m) {
        if (kind === "string" || kind === "bool") {
          found.push(m[1]);
          i += m[0].length;
          continue;
        }
        const openCh = kind === "list" ? "[" : "{";
        const closeCh = kind === "list" ? "]" : "}";
        const bal = extractBalanced(block, i + m[0].length - 1, openCh, closeCh);
        found.push(bal ? bal.inner : "\u0000unbalanced");
        if (bal) { i = bal.end + 1; continue; }
      }
    }
    i++;
  }
  return found;
}

function capSet(inner: string): Set<string> {
  return new Set((inner.match(/\.[A-Za-z]+/g) ?? []).map((s) => s.slice(1)));
}

function blocksOf(inner: string, head: string): string[] {
  const out: string[] = [];
  const re = new RegExp(`\\b${head}\\s*\\{`, "g");
  let m: RegExpExecArray | null;
  while ((m = re.exec(inner)) !== null) {
    const bal = extractBalanced(inner, m.index + m[0].length - 1, "{", "}");
    if (!bal) { out.push("\u0000unbalanced"); break; }
    out.push(bal.inner);
    re.lastIndex = bal.end + 1;
  }
  return out;
}

const PROCESS_ALLOWED = new Set(["tools/bpty/package.blood", "tools/bslot/package.blood"]);
const CLOCK_ALLOWED = new Set(["tools/bpty/package.blood", "tools/bslot/package.blood", "tools/bwatch/package.blood", "tools/bsql/package.blood", "tools/bmcp/package.blood"]);
const EMPTY_FFI_ALLOWED = new Set(["tools/bpty/package.blood", "tools/bwatch/package.blood"]);
const ALLOW_FFI_DEPS = new Set(["diff", "walk", "git", "pty", "watch"]);
const EXACT_CEILINGS: Record<string, string[]> = {
  busyblood: ["Env", "Stdio"],
  bjsonl: ["Env", "Fs", "Stdio", "Random"],
  bdeps: ["Env", "Fs", "Stdio"],
  bpoly: ["Env", "Fs", "Stdio", "Scheduler"],
  bmcp: ["Env", "Fs", "Stdio", "Clock", "Random", "Scheduler"],
  bcrypto: [],
  bstats: [],
  blex: [],
  bwalk: ["Fs"],
  basync: ["Fs", "Scheduler"],
  bmotion: [],
  bhtml: [],
  burl: [],
  bnet: [],
  badblock: [],
  bproxy: [],
  bhttp_mw: [],
  bpinyin: [],
  bthumbhash: [],
  bmodel: [],
  bbpe: [],
};

const errors: string[] = [];
let checks = 0;
if (manifests.length === 0) errors.push("manifests: no package.blood manifests found");

const pkgs: Array<{ rel: string; name: string; inner: string; caps: Set<string>; isLib: boolean }> = [];
for (const rel of manifests) {
  const cleaned = stripCommentsAndStrings(readFileSync(join(root, rel), "utf8"));
  const blocks = blocksOf(cleaned, "Package");
  if (blocks.length !== 1 || blocks[0].startsWith("\u0000")) {
    errors.push(`manifest_syntax: ${rel} must contain exactly one balanced top-level Package { ... } block`);
    continue;
  }
  const inner = blocks[0];
  const isLib = rel.startsWith("libs/");
  const pkgName = findTopLevel(inner, "name", "string")[0] ?? "";
  const caps = findTopLevel(inner, "caps", "list");
  const testCaps = findTopLevel(inner, "test_caps", "list");
  if (caps.length === 0) {
    errors.push(`manifest_caps: ${rel} omits explicit package-level caps: [...]`);
    continue;
  }
  if (caps.length > 1) errors.push(`manifest_caps_duplicate: ${rel} declares package-level caps: [...] ${caps.length} times`);
  if (testCaps.length > 1) errors.push(`manifest_test_caps_duplicate: ${rel} declares test_caps: [...] ${testCaps.length} times`);
  const pkgCapSet = capSet(caps[0]);
  if (pkgCapSet.has("Net")) errors.push(`manifest_banned_cap: ${rel} declares banned capability .Net`);
  if (pkgCapSet.has("Process") && !PROCESS_ALLOWED.has(rel)) {
    errors.push(`manifest_banned_process: ${rel} declares .Process (allowed ONLY on tools/bpty and tools/bslot)`);
  }
  if (pkgCapSet.has("Clock") && !CLOCK_ALLOWED.has(rel)) {
    errors.push(`manifest_banned_clock: ${rel} declares .Clock (allowed ONLY on bpty, bslot, bwatch, bsql, bmcp)`);
  }
  if (pkgName in EXACT_CEILINGS) {
    const allowed = new Set(EXACT_CEILINGS[pkgName]);
    const extra = [...pkgCapSet].filter((c) => !allowed.has(c));
    if (extra.length > 0) {
      errors.push(`manifest_${pkgName}_ceiling: ${rel} declares disallowed capability [.${extra.join(", .")}]`);
    }
  }
  const ffiBlocks = findTopLevel(inner, "ffi", "block");
  if (ffiBlocks.length > 0) {
    if (isLib || !EMPTY_FFI_ALLOWED.has(rel)) {
      errors.push(`manifest_ffi_disallowed: ${rel} declares ffi: block (allowed only as empty Ffi {} on bpty/bwatch)`);
    } else {
      for (const fb of ffiBlocks) {
        if (fb.trim() !== "") {
          errors.push(`manifest_ffi_nonempty: ${rel} declares non-empty ffi: Ffi { ... } (C sources/symbols forbidden)`);
        }
      }
    }
  }
  checks += 3;
  pkgs.push({ rel, name: pkgName, inner, caps: pkgCapSet, isLib });
}

const lockCaps = new Map<string, Set<string>>();
const lockPath = join(root, "package.lock");
if (existsSync(lockPath)) {
  for (const ld of blocksOf(stripCommentsAndStrings(readFileSync(lockPath, "utf8")), "LockedDep")) {
    const n = findTopLevel(ld, "name", "string")[0];
    const c = findTopLevel(ld, "caps", "list")[0];
    if (n) lockCaps.set(n, capSet(c ?? ""));
  }
}
const wsCaps = new Map(pkgs.map((p) => [p.name, p.caps]));

for (const p of pkgs) {
  const depsLists = findTopLevel(p.inner, "deps", "list");
  if (depsLists.length > 1) errors.push(`manifest_deps_duplicate: ${p.rel} declares deps: [...] more than once`);
  let depNo = 0;
  for (const d of blocksOf(depsLists[0] ?? "", "Dep")) {
    depNo++;
    if (d.startsWith("\u0000")) { errors.push(`dep_syntax: ${p.rel} Dep #${depNo} unbalanced`); break; }
    const dn = findTopLevel(d, "name", "string")[0] ?? `#${depNo}`;
    const dc = findTopLevel(d, "caps", "list");
    if (dc.length === 0) { errors.push(`dep_caps: ${p.rel} Dep ${dn} omits explicit caps: [...]`); continue; }
    if (dc.length > 1) { errors.push(`dep_caps_duplicate: ${p.rel} Dep ${dn} declares caps: [...] ${dc.length} times`); continue; }
    const dCapSet = capSet(dc[0]);
    if (dCapSet.has("Net")) { errors.push(`dep_banned_net: ${p.rel} Dep ${dn} declares .Net`); continue; }
    if (dCapSet.has("Process")) { errors.push(`dep_banned_process: ${p.rel} Dep ${dn} declares .Process`); continue; }
    if (dCapSet.has("Clock") && !CLOCK_ALLOWED.has(p.rel)) {
      errors.push(`dep_banned_clock: ${p.rel} Dep ${dn} declares .Clock outside bpty/bslot/bwatch/bsql/bmcp`);
      continue;
    }
    const allowFfi = findTopLevel(d, "allow_ffi", "bool");
    if (allowFfi.includes("true")) {
      if (p.isLib) {
        errors.push(`dep_lib_allow_ffi: ${p.rel} Dep ${dn} sets allow_ffi: true inside libs/`);
        continue;
      }
      if (!ALLOW_FFI_DEPS.has(dn)) {
        errors.push(`dep_allow_ffi_unlisted: ${p.rel} Dep ${dn} sets allow_ffi: true outside allowlist`);
        continue;
      }
    }
    const ceiling = wsCaps.get(dn) ?? lockCaps.get(dn);
    if (!ceiling) { errors.push(`dep_ceiling_unknown: ${p.rel} Dep ${dn} has no workspace or package.lock ceiling`); continue; }
    const extra = [...dCapSet].filter((c) => !ceiling.has(c));
    if (extra.length > 0) { errors.push(`dep_caps_ceiling: ${p.rel} Dep ${dn} grants [.${extra.join(", .")}] beyond ceiling`); continue; }
    checks++;
  }
}

if (errors.length > 0) {
  for (const e of errors) console.error(`FAIL: ${e}`);
  process.exit(1);
}
console.log(`${manifests.length} ${checks}`);
EOF
)
manifest_rc=$?
set -e
if [ "$manifest_rc" -ne 0 ]; then
    FAIL=$((FAIL + 1))
    manifest_count=0
else
    manifest_count=$(printf '%s' "$manifest_report" | awk '{print $1}')
    manifest_checks=$(printf '%s' "$manifest_report" | awk '{print $2}')
    PASS=$((PASS + manifest_checks))
fi

# 2. Zero production `std.sys.Host` across ALL non-test .blood files under libs/ and tools/
host_hits=$(find libs tools -type f -name '*.blood' ! -name '*_tests.blood' ! -path 'libs/btest/*' -exec grep -Hn 'std\.sys\.Host' {} + 2>/dev/null || true)
if [ -n "$host_hits" ]; then
    fail "no_host_bundle" "found std.sys.Host in production code:\n$host_hits"
else
    ok
fi

# 3. Verify workspace.blood keeps grants: [] clean and zero production btest usage
if [ -f workspace.blood ] && grep -Eq '^[[:space:]]*grants:[[:space:]]*\[\]' workspace.blood; then ok
else fail "workspace_grants" "workspace.blood missing or does not keep grants: []"; fi

btest_prod_hits=$(find libs tools -type f -name '*.blood' ! -name '*_tests.blood' ! -path 'libs/btest/*' -exec grep -Hn '\bbtest\.' {} + 2>/dev/null || true)
if [ -n "$btest_prod_hits" ]; then fail "btest_prod_only" "found btest reference in production source:\n$btest_prod_hits"
else ok; fi

# 4. Isolated compiler capability proofs (positive narrow + negative .Fs, .Net, .Process)
TMP_ROOT=$(mktemp -d)
TMP_DB=$(mktemp -d)
trap 'rm -rf "$TMP_ROOT" "$TMP_DB"' EXIT INT TERM

run_cap_proof() {
    name="$1"
    caps_list="$2"
    provide_body="$3"
    expect_deny_cap="$4"
    pdir="$TMP_ROOT/$name"
    mkdir -p "$pdir/.git" "$pdir/pkg"
    printf 'Workspace {\n    toolchain: "0.0.30"\n    members: ["pkg"]\n    grants: []\n}\n' > "$pdir/workspace.blood"
    printf 'Package {\n    name: "%s"\n    src: "."\n    entry: "%s.main"\n    caps: %s\n}\n' "$name" "$name" "$caps_list" > "$pdir/pkg/package.blood"
    printf 'namespace %s\npub fn main() -> u8 {\n    %s\n}\n' "$name" "$provide_body" > "$pdir/pkg/main.blood"
    set +e
    out=$(cd "$pdir" && BLOOD_DB="$TMP_DB/db-$name" blood check 2>&1)
    rc=$?
    set -e
    if [ -z "$expect_deny_cap" ]; then
        if [ "$rc" -eq 0 ]; then ok
        else fail "$name" "authorized narrow layers failed blood check (rc=$rc):\n$out"; fi
    else
        if [ "$rc" -ne 0 ] && printf '%s' "$out" | grep -q 'rejected service_wiring' && printf '%s' "$out" | grep -q "does not declare capability \`\\.${expect_deny_cap}\`"; then
            ok
        else
            fail "$name" "unauthorized .${expect_deny_cap} did not fail with expected service_wiring error (rc=$rc):\n$out"
        fi
    fi
}

run_cap_proof pos_narrow "[.Env, .Fs, .Stdio]" 'provide { std.sys.SystemEnv, std.sys.SystemFs, std.sys.SystemStdio } { let _ = std.os.args(); 0u8 }' ""
run_cap_proof neg_pure_fs "[]" 'provide { std.sys.SystemFs } { let _ = std.sys.Fs.exists(".") catch { _ => false }; 0u8 }' "Fs"
run_cap_proof neg_cli_net "[.Env, .Fs, .Stdio]" 'provide { std.sys.SystemEnv, std.sys.SystemFs, std.sys.SystemStdio, std.sys.Net.Live } { 0u8 }' "Net"
run_cap_proof neg_cli_process "[.Env, .Fs, .Stdio]" 'provide { std.sys.SystemEnv, std.sys.SystemFs, std.sys.SystemStdio, std.sys.SystemProcess } { 0u8 }' "Process"

if [ "$FAIL" -eq 0 ]; then
    echo "verify-caps summary: manifests=$manifest_count PASS=$PASS FAIL=0"
    exit 0
else
    echo "verify-caps summary: FAIL ($FAIL failure(s) across $manifest_count manifests)" >&2
    exit 1
fi
