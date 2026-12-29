#!/bin/sh
set -eu

# Capability confinement verifier for busyblood.
# 1. Structurally parses every libs/*/package.blood and tools/*/package.blood:
#    - verifies top-level Package { ... caps: [...] } is explicitly declared (never fooled by Dep.caps)
#    - verifies every production Dep declares explicit caps: [...]
#    - rejects .Net or .Process in any production Package or Dep capability list
# 2. Verifies zero std.sys.Host references across ALL production .blood files under libs/ and tools/.
# 3. Verifies workspace.blood keeps grants: [] clean and zero production btest usage.
# 4. Runs isolated positive and negative `blood check` proofs in a scratch directory confirming exact
#    Blood service_wiring capability-denial diagnostics for unauthorized .Fs and .Net.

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

ok() {
    PASS=$((PASS + 1))
}

fail() {
    echo "FAIL: $1: $2" >&2
    FAIL=$((FAIL + 1))
}

# 1. Structural manifest verification (top-level Package.caps + every production Dep.caps)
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

// Comments are removed; string literals keep only identifier/path-safe characters so manifest
// names survive while braces, brackets, and `field:` text inside strings cannot fool the parser.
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

// Returns every top-level occurrence of `fieldName: [ ... ]` (inner text) or `fieldName: "..."`.
function findTopLevel(block: string, fieldName: string, kind: "list" | "string"): string[] {
  const found: string[] = [];
  let brace = 0;
  let bracket = 0;
  let i = 0;
  const re = kind === "list" ? new RegExp(`^${fieldName}\\s*:\\s*\\[`) : new RegExp(`^${fieldName}\\s*:\\s*"([^"]*)"`);
  while (i < block.length) {
    const c = block[i];
    if (c === "{") { brace++; i++; continue; }
    if (c === "}") { brace--; i++; continue; }
    if (c === "[") { bracket++; i++; continue; }
    if (c === "]") { bracket--; i++; continue; }
    if (brace === 0 && bracket === 0 && (i === 0 || !/[A-Za-z0-9_]/.test(block[i - 1]))) {
      const m = block.slice(i).match(re);
      if (m) {
        if (kind === "string") {
          found.push(m[1]);
          i += m[0].length;
          continue;
        }
        const bal = extractBalanced(block, i + m[0].length - 1, "[", "]");
        found.push(bal ? bal.inner : "");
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

const errors: string[] = [];
let checks = 0;
if (manifests.length === 0) errors.push("manifests: no package.blood manifests found");

// Pass 1: parse every workspace Package (name + single caps ceiling).
const pkgs: Array<{ rel: string; name: string; inner: string; caps: Set<string> }> = [];
for (const rel of manifests) {
  const cleaned = stripCommentsAndStrings(readFileSync(join(root, rel), "utf8"));
  const blocks = blocksOf(cleaned, "Package");
  if (blocks.length !== 1 || blocks[0].startsWith("\u0000")) {
    errors.push(`manifest_syntax: ${rel} must contain exactly one balanced top-level Package { ... } block`);
    continue;
  }
  const inner = blocks[0];
  const names = findTopLevel(inner, "name", "string");
  const caps = findTopLevel(inner, "caps", "list");
  const testCaps = findTopLevel(inner, "test_caps", "list");
  if (caps.length === 0) {
    errors.push(`manifest_caps: ${rel} omits explicit package-level caps: [...]`);
    continue;
  }
  if (caps.length > 1) errors.push(`manifest_caps_duplicate: ${rel} declares package-level caps: [...] ${caps.length} times`);
  if (testCaps.length > 1) errors.push(`manifest_test_caps_duplicate: ${rel} declares test_caps: [...] ${testCaps.length} times`);
  for (const c of caps) {
    if (/\.(Net|Process)\b/.test(c)) errors.push(`manifest_banned_cap: ${rel} declares banned capability in top-level caps: [${c.trim()}]`);
  }
  checks += 2;
  pkgs.push({ rel, name: names[0] ?? "", inner, caps: capSet(caps[0]) });
}

// External dependency ceilings come from package.lock LockedDep entries.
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

// Pass 2: every production Dep declares exactly one caps list within its target's ceiling.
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
    if (/\.(Net|Process)\b/.test(dc[0])) { errors.push(`dep_banned_cap: ${p.rel} Dep ${dn} declares banned capability in caps: [${dc[0].trim()}]`); continue; }
    const ceiling = wsCaps.get(dn) ?? lockCaps.get(dn);
    if (!ceiling) { errors.push(`dep_ceiling_unknown: ${p.rel} Dep ${dn} has no workspace or package.lock capability ceiling`); continue; }
    const extra = [...capSet(dc[0])].filter((c) => !ceiling.has(c));
    if (extra.length > 0) { errors.push(`dep_caps_ceiling: ${p.rel} Dep ${dn} grants [.${extra.join(", .")}] beyond its declared ceiling`); continue; }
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

# 3. Verify workspace.blood keeps grants: [] clean
if [ -f workspace.blood ] && grep -Eq '^[[:space:]]*grants:[[:space:]]*\[\]' workspace.blood; then
    ok
else
    fail "workspace_grants" "workspace.blood missing or does not keep grants: []"
fi

# 3b. Verify btest is never referenced in production .blood sources
btest_prod_hits=$(find libs tools -type f -name '*.blood' ! -name '*_tests.blood' ! -path 'libs/btest/*' -exec grep -Hn '\bbtest\.' {} + 2>/dev/null || true)
if [ -n "$btest_prod_hits" ]; then
    fail "btest_prod_only" "found btest reference in production source:\n$btest_prod_hits"
else
    ok
fi

# 4. Negative & positive compilation proofs in isolated temp directories
TMP_ROOT=$(mktemp -d)
TMP_DB=$(mktemp -d)
trap 'rm -rf "$TMP_ROOT" "$TMP_DB"' EXIT INT TERM

# 4a. Positive control: narrow layers within caps: [.Env, .Fs, .Stdio] must PASS
POS_DIR="$TMP_ROOT/pos_narrow"
mkdir -p "$POS_DIR/.git" "$POS_DIR/pkg"
cat > "$POS_DIR/workspace.blood" <<'EOF'
Workspace {
    toolchain: "0.0.26"
    members: ["pkg"]
    grants: []
}
EOF
cat > "$POS_DIR/pkg/package.blood" <<'EOF'
Package {
    name: "pos_narrow"
    src: "."
    entry: "pos_narrow.main"
    caps: [.Env, .Fs, .Stdio]
}
EOF
cat > "$POS_DIR/pkg/main.blood" <<'EOF'
namespace pos_narrow
pub fn main() -> u8 {
    provide { std.sys.SystemEnv, std.sys.SystemFs, std.sys.SystemStdio } {
        let _ = std.os.args()
        0u8
    }
}
EOF
set +e
pos_out=$(cd "$POS_DIR" && BLOOD_DB="$TMP_DB/db-pos" blood check 2>&1)
pos_rc=$?
set -e
if [ "$pos_rc" -eq 0 ]; then
    ok
else
    fail "pos_narrow" "authorized narrow layers unexpectedly failed blood check (rc=$pos_rc):\n$pos_out"
fi

# 4b. Negative proof 1: unauthorized std.sys.Fs in caps: [] must FAIL with exact capability denial
NEG_FS_DIR="$TMP_ROOT/neg_pure_fs"
mkdir -p "$NEG_FS_DIR/.git" "$NEG_FS_DIR/pkg"
cat > "$NEG_FS_DIR/workspace.blood" <<'EOF'
Workspace {
    toolchain: "0.0.26"
    members: ["pkg"]
    grants: []
}
EOF
cat > "$NEG_FS_DIR/pkg/package.blood" <<'EOF'
Package {
    name: "neg_pure_fs"
    src: "."
    entry: "neg_pure_fs.main"
    caps: []
}
EOF
cat > "$NEG_FS_DIR/pkg/main.blood" <<'EOF'
namespace neg_pure_fs
pub fn main() -> u8 {
    provide { std.sys.SystemFs } {
        let _ = std.sys.Fs.exists(".") catch { _ => false }
        0u8
    }
}
EOF
set +e
neg_fs_out=$(cd "$NEG_FS_DIR" && BLOOD_DB="$TMP_DB/db-neg-fs" blood check 2>&1)
neg_fs_rc=$?
set -e
if [ "$neg_fs_rc" -ne 0 ] && printf '%s' "$neg_fs_out" | grep -q 'rejected service_wiring' && printf '%s' "$neg_fs_out" | grep -q 'does not declare capability `\.Fs`'; then
    ok
else
    fail "neg_pure_fs" "unauthorized std.sys.Fs in caps:[] did not fail with expected service_wiring .Fs capability error (rc=$neg_fs_rc):\n$neg_fs_out"
fi

# 4c. Negative proof 2: unauthorized std.sys.Net in caps: [.Env, .Fs, .Stdio] must FAIL with exact capability denial
NEG_NET_DIR="$TMP_ROOT/neg_cli_net"
mkdir -p "$NEG_NET_DIR/.git" "$NEG_NET_DIR/pkg"
cat > "$NEG_NET_DIR/workspace.blood" <<'EOF'
Workspace {
    toolchain: "0.0.26"
    members: ["pkg"]
    grants: []
}
EOF
cat > "$NEG_NET_DIR/pkg/package.blood" <<'EOF'
Package {
    name: "neg_cli_net"
    src: "."
    entry: "neg_cli_net.main"
    caps: [.Env, .Fs, .Stdio]
}
EOF
cat > "$NEG_NET_DIR/pkg/main.blood" <<'EOF'
namespace neg_cli_net
pub fn main() -> u8 {
    provide { std.sys.SystemEnv, std.sys.SystemFs, std.sys.SystemStdio, std.sys.Net.Live } {
        0u8
    }
}
EOF
set +e
neg_net_out=$(cd "$NEG_NET_DIR" && BLOOD_DB="$TMP_DB/db-neg-net" blood check 2>&1)
neg_net_rc=$?
set -e
if [ "$neg_net_rc" -ne 0 ] && printf '%s' "$neg_net_out" | grep -q 'rejected service_wiring' && printf '%s' "$neg_net_out" | grep -q 'does not declare capability `\.Net`'; then
    ok
else
    fail "neg_cli_net" "unauthorized std.sys.Net in [.Env, .Fs, .Stdio] did not fail with expected service_wiring .Net capability error (rc=$neg_net_rc):\n$neg_net_out"
fi

if [ "$FAIL" -eq 0 ]; then
    echo "verify-caps summary: manifests=$manifest_count PASS=$PASS FAIL=0"
    exit 0
else
    echo "verify-caps summary: FAIL ($FAIL failure(s) across $manifest_count manifests)" >&2
    exit 1
fi
