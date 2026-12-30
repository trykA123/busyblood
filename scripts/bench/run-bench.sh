#!/bin/sh
set -eu

if [ "$#" -lt 2 ]; then
  echo "Usage: $0 <BIN_DIR> <LABEL> [ORACLE_BIN_DIR]" >&2
  exit 2
fi

BIN_DIR="$1"
LABEL="$2"
ORACLE_BIN_DIR="${3:-}"
CORPUS_DIR="${CORPUS_DIR:-/tmp/busyblood-bench}"
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
REPO_ROOT=$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)
MEASURE_RSS="$SCRIPT_DIR/measure-rss.sh"
OUT_JSON="$CORPUS_DIR/results-$LABEL.json"
OUT_MD="$CORPUS_DIR/results-$LABEL.md"
PARITY_DIR="$CORPUS_DIR/parity-$LABEL"

mkdir -p "$CORPUS_DIR"


if [ ! -s "$CORPUS_DIR/sample.parquet" ] || [ ! -s "$CORPUS_DIR/sample.gguf" ] || \
   [ ! -s "$CORPUS_DIR/cargo-diag.ndjson" ] || [ ! -s "$CORPUS_DIR/sample.svg" ] || \
   [ ! -s "$CORPUS_DIR/compose-services.yml" ] || [ ! -s "$CORPUS_DIR/sample.env" ] || \
   [ ! -s "$CORPUS_DIR/sample-doc.md" ] || [ ! -s "$CORPUS_DIR/sample.tar.gz" ] || \
   [ ! -s "$CORPUS_DIR/diff-old.txt" ] || [ ! -s "$CORPUS_DIR/bench.db" ] || \
   [ ! -d "$CORPUS_DIR/bmap-repo/.git" ]; then
  ORACLE_BIN="${ORACLE_BIN_DIR:-$BIN_DIR}" \
    "$SCRIPT_DIR/gen-corpus.sh" "$CORPUS_DIR"
fi

GIT_HEAD=$(git -C "$REPO_ROOT" rev-parse HEAD 2>/dev/null || echo "")
BLOOD_VERSION=$(blood --version 2>/dev/null | head -n 1 || echo "")
if [ -z "$BLOOD_VERSION" ] || [ "$BLOOD_VERSION" = "unknown" ]; then
  echo "[run-bench] ERROR: unable to resolve live blood --version" >&2
  exit 1
fi
CORPUS_SHA256=$(sh "$SCRIPT_DIR/corpus-hash.sh" "$CORPUS_DIR")

# Benchmark matrix: id|tool|input_bytes_file|cmd|out_file|parity_mode
# Historical 25 iter0 benchmarks come first, followed by 11 full-suite benchmarks
# covering all 16 tools and Wave 2 extensions.
BENCH_LIST=$(mktemp "$CORPUS_DIR/bench-list.XXXXXX")
trap 'rm -f "$BENCH_LIST"' EXIT INT TERM

cat > "$BENCH_LIST" <<EOF
blog_triage_mixed|blog|$CORPUS_DIR/blog-mixed.log|"$BIN_DIR/blog" triage "$CORPUS_DIR/blog-mixed.log" --top 20 --json||json_superset
blog_strip_ansi|blog|$CORPUS_DIR/blog-ansi.log|"$BIN_DIR/blog" strip "$CORPUS_DIR/blog-ansi.log"||exact
blog_triage_hashdos|blog|$CORPUS_DIR/blog-hashdos.log|"$BIN_DIR/blog" triage "$CORPUS_DIR/blog-hashdos.log" --top 20 --json||json_superset
bmap_stats_repo|bmap||"$BIN_DIR/bmap" "$CORPUS_DIR/bmap-repo" --stats --json||json_superset
byq_check_large|byq|$CORPUS_DIR/byq-large.yml|"$BIN_DIR/byq" check "$CORPUS_DIR/byq-large.yml" --json||exact
byq_json_large|byq|$CORPUS_DIR/byq-large.yml|"$BIN_DIR/byq" json "$CORPUS_DIR/byq-large.yml"||exact
bxml_stats_large|bxml|$CORPUS_DIR/bxml-large.xml|"$BIN_DIR/bxml" stats "$CORPUS_DIR/bxml-large.xml" --json||exact
bxml_json_large|bxml|$CORPUS_DIR/bxml-large.xml|"$BIN_DIR/bxml" json "$CORPUS_DIR/bxml-large.xml"||exact
bimg_info_4|bimg||"$BIN_DIR/bimg" info "$CORPUS_DIR/img/sample-2048.png" "$CORPUS_DIR/img/sample-2048.jpg" "$CORPUS_DIR/img/sample-2048.bmp" "$CORPUS_DIR/img/sample-2048.qoi" --json||json_superset
bimg_resize_png|bimg|$CORPUS_DIR/img/sample-2048.png|"$BIN_DIR/bimg" resize "$CORPUS_DIR/img/sample-2048.png" -o "$CORPUS_DIR/tmp-resize.png" -w 512 --json|tmp-resize.png|exact
bimg_convert_qoi|bimg|$CORPUS_DIR/img/sample-2048.png|"$BIN_DIR/bimg" convert "$CORPUS_DIR/img/sample-2048.png" -o "$CORPUS_DIR/tmp-conv.qoi" --json|tmp-conv.qoi|exact
bpdf_info_200p|bpdf|$CORPUS_DIR/sample-200p.pdf|"$BIN_DIR/bpdf" info "$CORPUS_DIR/sample-200p.pdf" --json||exact
bpdf_text_200p|bpdf|$CORPUS_DIR/sample-200p.pdf|"$BIN_DIR/bpdf" text "$CORPUS_DIR/sample-200p.pdf"||exact
bpdf_grep_200p|bpdf|$CORPUS_DIR/sample-200p.pdf|"$BIN_DIR/bpdf" grep NEEDLE_TOKEN_42 "$CORPUS_DIR/sample-200p.pdf" --json||exact
bgguf_info|bgguf|$CORPUS_DIR/sample.gguf|"$BIN_DIR/bgguf" info "$CORPUS_DIR/sample.gguf" --json||exact
bgguf_kv|bgguf|$CORPUS_DIR/sample.gguf|"$BIN_DIR/bgguf" kv "$CORPUS_DIR/sample.gguf" --filter bench. --max 100 --json||json_superset
bgguf_tensors|bgguf|$CORPUS_DIR/sample.gguf|"$BIN_DIR/bgguf" tensors "$CORPUS_DIR/sample.gguf" --top 50 --json||json_superset
bparq_info|bparq|$CORPUS_DIR/sample.parquet|"$BIN_DIR/bparq" info "$CORPUS_DIR/sample.parquet" --json||exact
bparq_stats_amount|bparq|$CORPUS_DIR/sample.parquet|"$BIN_DIR/bparq" stats "$CORPUS_DIR/sample.parquet" --col amount --json||exact
bparq_sum_where|bparq|$CORPUS_DIR/sample.parquet|"$BIN_DIR/bparq" sum "$CORPUS_DIR/sample.parquet" --col amount --where region=1 --json||exact
bgit_snap|bgit||"$BIN_DIR/bgit" -C "$CORPUS_DIR/git-repo" snap --json||json_superset
bgit_status|bgit||"$BIN_DIR/bgit" -C "$CORPUS_DIR/git-repo" status --json||json_superset
bgit_log_50|bgit||"$BIN_DIR/bgit" -C "$CORPUS_DIR/git-repo" log -n 50 --json||exact
bmermaid_extract50|bmermaid|$CORPUS_DIR/bmermaid-50.md|"$BIN_DIR/bmermaid" extract-md "$CORPUS_DIR/bmermaid-50.md" --check-only --json||exact
bmermaid_render60|bmermaid|$CORPUS_DIR/bmermaid-60.mmd|"$BIN_DIR/bmermaid" render "$CORPUS_DIR/bmermaid-60.mmd" -o "$CORPUS_DIR/tmp-60.svg" --json|tmp-60.svg|exact
bdiff_stat|bdiff|$CORPUS_DIR/diff-old.txt|"$BIN_DIR/bdiff" stat "$CORPUS_DIR/diff-old.txt" "$CORPUS_DIR/diff-new.txt" --json||exact
bsql_info|bsql|$CORPUS_DIR/bench.db|"$BIN_DIR/bsql" info "$CORPUS_DIR/bench.db" --json||json_superset
bsql_query|bsql|$CORPUS_DIR/bench.db|"$BIN_DIR/bsql" query "$CORPUS_DIR/bench.db" "SELECT id, name, score, region FROM items ORDER BY id LIMIT 20" --json||json_superset
bsql_snap|bsql|$CORPUS_DIR/bench.db|"$BIN_DIR/bsql" snap "$CORPUS_DIR/bench.db" --sample 3 --max-cell 120 --json||self_check
blog_diagnostics|blog|$CORPUS_DIR/cargo-diag.ndjson|"$BIN_DIR/blog" diagnostics "$CORPUS_DIR/cargo-diag.ndjson" --top 20 --json||self_check
bmap_focus|bmap||"$BIN_DIR/bmap" "$CORPUS_DIR/bmap-repo" --focus process_ --json||self_check
bimg_svg_convert|bimg|$CORPUS_DIR/sample.svg|"$BIN_DIR/bimg" convert "$CORPUS_DIR/sample.svg" -o "$CORPUS_DIR/tmp-svg.png" -w 256 --json|tmp-svg.png|self_check
byq_services|byq|$CORPUS_DIR/compose-services.yml|"$BIN_DIR/byq" services "$CORPUS_DIR/compose-services.yml" --json||self_check
bbin_inspect|bbin|$BIN_DIR/bdiff|"$BIN_DIR/bbin" inspect "$BIN_DIR/bdiff" --json||self_check
benv_check|benv|$CORPUS_DIR/sample.env|"$BIN_DIR/benv" check "$CORPUS_DIR/sample.env" --json||self_check
bdoc_toc|bdoc|$CORPUS_DIR/sample-doc.md|"$BIN_DIR/bdoc" toc "$CORPUS_DIR/sample-doc.md" --json||self_check
barc_inspect|barc|$CORPUS_DIR/sample.tar.gz|"$BIN_DIR/barc" inspect "$CORPUS_DIR/sample.tar.gz" --json||self_check
EOF

bun - "$BIN_DIR" "$LABEL" "$ORACLE_BIN_DIR" "$CORPUS_DIR" "$MEASURE_RSS" "$BENCH_LIST" "$OUT_JSON" "$OUT_MD" "$PARITY_DIR" "$GIT_HEAD" "$BLOOD_VERSION" "$CORPUS_SHA256" "$SCRIPT_DIR" <<'EOF'
import { readFileSync, writeFileSync, statSync, mkdirSync, rmSync, existsSync, realpathSync } from "node:fs";
import { spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import { extname, join } from "node:path";
import { isDeepStrictEqual } from "node:util";

const [
  binDir, label, oracleDir, corpusDir, measureRss,
  benchListPath, outJson, outMd, parityDir, gitHead, bloodVersion, corpusSha256, scriptDir,
] = process.argv.slice(2);
const { verifySelfCheck } = await import(join(scriptDir, "bench-selfcheck.ts"));

const lines = readFileSync(benchListPath, "utf8").trim().split("\n").filter(Boolean);
const results: any[] = [];
const binSizes: Record<string, number> = {};
const binSha256: Record<string, string> = {};
const oracleSha256: Record<string, string> = {};
const ALL_TOOLS = [
  "barc", "bbin", "bdiff", "bdoc", "benv", "bgguf", "bgit", "bimg",
  "blog", "bmap", "bmermaid", "bparq", "bpdf", "bsql", "bxml", "byq",
];
const DIST_TOOLS = [...ALL_TOOLS, "bjsonl", "bpty", "bdeps", "bwatch", "busyblood"];

function sha256Hex(buf: Buffer): string {
  return createHash("sha256").update(buf).digest("hex");
}

function probeVersionJson(dir: string): { toolkit_version: string | null; blood_version: string | null } {
  if (!dir) return { toolkit_version: null, blood_version: null };
  for (const name of ["busyblood", "blog"]) {
    const binPath = join(dir, name);
    if (!existsSync(binPath)) continue;
    const r = spawnSync(binPath, ["--version", "--json"], { encoding: "utf8" });
    if (!r.error && r.status === 0 && r.stdout) {
      try {
        const j = JSON.parse(r.stdout.trim());
        const tv = typeof j.version === "string" && j.version.length > 0 ? j.version : null;
        const bv = typeof j.blood === "string" && j.blood.length > 0 ? j.blood : null;
        if (tv || bv) return { toolkit_version: tv, blood_version: bv };
      } catch {
        // try fallback binary
      }
    }
  }
  return { toolkit_version: null, blood_version: null };
}

const candMeta = probeVersionJson(binDir);
const oracleMeta = probeVersionJson(oracleDir);

for (const t of DIST_TOOLS) {
  const p = join(binDir, t);
  try {
    const buf = readFileSync(p);
    binSizes[t] = buf.length;
    binSha256[t] = sha256Hex(buf);
  } catch {
    binSizes[t] = 0;
    binSha256[t] = "";
  }
}

if (oracleDir) {
  for (const t of ALL_TOOLS) {
    const op = join(oracleDir, t);
    if (existsSync(op)) oracleSha256[t] = sha256Hex(readFileSync(op));
  }
}

if (oracleDir) {
  mkdirSync(parityDir, { recursive: true });
}

function normalizeOutPath(stdout: Buffer, outPath: string): Buffer {
  if (!outPath) return stdout;
  const text = stdout.toString("utf8").replaceAll(outPath, "<OUT>");
  return Buffer.from(text, "utf8");
}

function replaceBinPrefix(cmd: string, fromDir: string, toDir: string): string {
  const fromToken = `"${fromDir}/`;
  if (cmd.startsWith(fromToken)) {
    return `"${toDir}/` + cmd.slice(fromToken.length);
  }
  return cmd.replace(fromToken, `"${toDir}/`);
}

function p95FromHyperfine(r: any, fallbackMs: number): number {
  let timesSec: number[] = [];
  if (Array.isArray(r?.measurements) && r.measurements.length > 0) {
    timesSec = r.measurements
      .map((m: any) => m?.time_wall_clock?.value)
      .filter((v: any) => typeof v === "number" && Number.isFinite(v));
  } else if (Array.isArray(r?.times) && r.times.length > 0) {
    timesSec = r.times.filter((v: any) => typeof v === "number" && Number.isFinite(v));
  }
  if (timesSec.length === 0) return -1;
  const sorted = [...timesSec].sort((a, b) => a - b);
  const idx = Math.min(sorted.length - 1, Math.ceil(0.95 * sorted.length) - 1);
  return sorted[Math.max(0, idx)] * 1000;
}

let execFailures = 0;
let parityFailures = 0;

for (const rawLine of lines) {
  const [id, tool, sizeFile, cmd, outFile = "", parityMode = "exact"] = rawLine.split("|");
  const hfJson = join(corpusDir, `hf-${label}-${id}.json`);
  const rssJson = join(corpusDir, `rss-${label}-${id}.json`);

  let inputBytes = 0;
  if (sizeFile) {
    try { inputBytes = statSync(sizeFile).size; } catch { inputBytes = 0; }
  }

  const hf = spawnSync("hyperfine", [
    "--warmup", "2",
    "--min-runs", "5",
    "--max-runs", "10",
    "--export-json", hfJson,
    cmd,
  ], { stdio: ["ignore", "pipe", "pipe"], encoding: "utf8" });

  let meanMs = -1, stddevMs = -1, minMs = -1, maxMs = -1, p95Ms = -1, ok = hf.status === 0;
  let cpuCycles: number | null = null, instructions: number | null = null, cacheMisses: number | null = null, branchMisses: number | null = null;
  if (ok) {
    const data = JSON.parse(readFileSync(hfJson, "utf8"));
    const r = data.results[0];
    if (r.summary && r.summary.time_wall_clock) {
      const tw = r.summary.time_wall_clock;
      meanMs = tw.mean * 1000;
      stddevMs = tw.stddev * 1000;
      minMs = tw.min * 1000;
      maxMs = tw.max * 1000;
      p95Ms = p95FromHyperfine(r, maxMs);
      cpuCycles = r.summary.cpu_cycles?.mean ?? null;
      instructions = r.summary.instructions?.mean ?? null;
      cacheMisses = r.summary.cache_misses?.mean ?? null;
      branchMisses = r.summary.branch_misses?.mean ?? null;
    } else {
      meanMs = r.mean * 1000;
      stddevMs = r.stddev * 1000;
      minMs = r.min * 1000;
      maxMs = r.max * 1000;
      p95Ms = p95FromHyperfine(r, maxMs);
    }
  }

  const rss = spawnSync(measureRss, ["--out", rssJson, "--quiet", "--", "sh", "-c", cmd], { stdio: "ignore" });
  let maxRssKib = -1, rssWallMs = -1;
  if (rss.status !== 0) ok = false;
  if (ok && !(p95Ms > 0)) ok = false;
  try {
    const rd = JSON.parse(readFileSync(rssJson, "utf8"));
    maxRssKib = rd.max_rss_kib;
    rssWallMs = rd.wall_ms;
    if (rd.exit_code !== 0) ok = false;
  } catch {
    ok = false;
  }

  const throughputMbS = (ok && inputBytes > 0 && meanMs > 0)
    ? (inputBytes / (1024 * 1024)) / (meanMs / 1000)
    : null;

  let parity: string | null = null;
  let parityReason: string | null = null;
  let actualParityMode = "none";
  let oracleSha = "";

  if (parityMode === "self_check") {
    actualParityMode = "self_check";
    let candCmd = cmd;
    let candOutFile = "";
    if (outFile) {
      const sharedOutPath = join(corpusDir, outFile);
      const ext = extname(outFile) || ".out";
      candOutFile = join(parityDir, `${id}.cand${ext}`);
      mkdirSync(parityDir, { recursive: true });
      rmSync(candOutFile, { force: true });
      candCmd = candCmd.replaceAll(sharedOutPath, candOutFile);
    }
    const a = spawnSync("sh", ["-c", candCmd], { maxBuffer: 64 * 1024 * 1024 });
    if (a.error || a.status !== 0) {
      parity = "FAIL";
      parityReason = `self_check nonzero exit (cand=${a.status ?? "err"})`;
    } else {
      try {
        const outText = (a.stdout ?? Buffer.alloc(0)).toString("utf8");
        const j = JSON.parse(outText);
        let outBytes: Buffer | null = null;
        if (candOutFile) {
          outBytes = readFileSync(candOutFile);
          rmSync(candOutFile, { force: true });
        }
        const errMsg = verifySelfCheck(id, outText, j, outBytes, corpusDir);
        if (errMsg) {
          parity = "FAIL";
          parityReason = errMsg;
        } else {
          parity = "PASS";
        }
      } catch (e) {
        parity = "FAIL";
        parityReason = `self_check invalid JSON: ${e}`;
      }
    }
    if (parity === "FAIL") parityFailures++;
  } else if (oracleDir) {
    actualParityMode = parityMode;
    const oracleBin = join(oracleDir, tool);
    const candBin = join(binDir, tool);
    const sameBinary = existsSync(oracleBin) && existsSync(candBin)
      && (realpathSync(oracleBin) === realpathSync(candBin) || oracleSha256[tool] === binSha256[tool]);
    if (existsSync(oracleBin)) oracleSha = oracleSha256[tool] ?? "";
    if (!existsSync(oracleBin)) {
      parity = "FAIL";
      parityReason = `missing oracle executable: ${oracleBin} (refusing silent self_check fallback)`;
      parityFailures++;
    } else if (sameBinary) {
      parity = "FAIL";
      parityReason = `oracle executable is identical to candidate (${tool}); independent oracle required`;
      parityFailures++;
    } else {
      let candCmd = cmd;
      let oracleCmd = replaceBinPrefix(cmd, binDir, oracleDir);
      let candOutFile = "";
      let oracleOutFile = "";
      if (outFile) {
        const sharedOutPath = join(corpusDir, outFile);
        const ext = extname(outFile) || ".out";
        candOutFile = join(parityDir, `${id}.cand${ext}`);
        oracleOutFile = join(parityDir, `${id}.oracle${ext}`);
        rmSync(candOutFile, { force: true });
        rmSync(oracleOutFile, { force: true });
        candCmd = candCmd.replaceAll(sharedOutPath, candOutFile);
        oracleCmd = oracleCmd.replaceAll(sharedOutPath, oracleOutFile);
      }

      const a = spawnSync("sh", ["-c", candCmd], { maxBuffer: 64 * 1024 * 1024 });
      const b = spawnSync("sh", ["-c", oracleCmd], { maxBuffer: 64 * 1024 * 1024 });

      const aNorm = normalizeOutPath(a.stdout ?? Buffer.alloc(0), candOutFile);
      const bNorm = normalizeOutPath(b.stdout ?? Buffer.alloc(0), oracleOutFile);

      if (a.error || b.error || a.status !== 0 || b.status !== 0) {
        parity = "FAIL";
        parityReason = `nonzero/error exit (cand=${a.status ?? "err"} oracle=${b.status ?? "err"})`;
      } else if (parityMode === "json_superset") {
        try {
          const ca = JSON.parse(aNorm.toString("utf8"));
          const cb = JSON.parse(bNorm.toString("utf8"));
          const isJsonSuperset = (cand: any, orac: any): string => {
            if (orac === null || typeof orac !== "object" || Array.isArray(orac)) {
              return isDeepStrictEqual(cand, orac) ? "" : "differs from oracle";
            }
            if (cand === null || typeof cand !== "object" || Array.isArray(cand)) return "type differs from oracle";
            for (const k of Object.keys(orac)) {
              if (!(k in cand)) return `field '${k}' missing vs oracle`;
              const sub = isJsonSuperset(cand[k], orac[k]);
              if (sub) return `field '${k}' ${sub}`;
            }
            return "";
          };
          let mismatch = isJsonSuperset(ca, cb);
          if (!mismatch && (id === "bmap_stats_repo" || id === "bsql_info") && ca.complete !== true) {
            mismatch = `expected complete=true, got ${String(ca.complete)}`;
          }
          if (!mismatch && id === "bsql_query" && (ca.truncated_rows !== false || ca.truncated_cells !== 0)) {
            mismatch = `expected truncated_rows=false,truncated_cells=0`;
          }
          if (!mismatch && id === "bmap_stats_repo" && (ca.truncated !== false || ca.skipped_files !== 0)) {
            mismatch = `expected truncated=false,skipped_files=0`;
          }
          if (mismatch) {
            parity = "FAIL";
            parityReason = mismatch;
          } else {
            parity = "PASS";
          }
        } catch (e) {
          parity = "FAIL";
          parityReason = `json_superset parse error: ${e}`;
        }
      } else if (Buffer.compare(aNorm, bNorm) !== 0) {
        parity = "FAIL";
        parityReason = "stdout mismatch";
      } else if (outFile) {
        let candBytes: Buffer | null = null;
        let oracleBytes: Buffer | null = null;
        try { candBytes = readFileSync(candOutFile); } catch { candBytes = null; }
        try { oracleBytes = readFileSync(oracleOutFile); } catch { oracleBytes = null; }
        if (!candBytes || candBytes.length === 0 || !oracleBytes || oracleBytes.length === 0) {
          parity = "FAIL";
          parityReason = `missing or empty output file (cand=${candBytes?.length ?? -1}B oracle=${oracleBytes?.length ?? -1}B)`;
        } else if (Buffer.compare(candBytes, oracleBytes) !== 0) {
          parity = "FAIL";
          parityReason = `output file mismatch (cand=${sha256Hex(candBytes).slice(0, 12)} oracle=${sha256Hex(oracleBytes).slice(0, 12)})`;
        } else {
          parity = "PASS";
          rmSync(candOutFile, { force: true });
          rmSync(oracleOutFile, { force: true });
        }
      } else {
        parity = "PASS";
      }

      if (parity === "FAIL") {
        parityFailures++;
        writeFileSync(join(parityDir, `${id}.cand.out`), a.stdout ?? Buffer.alloc(0));
        writeFileSync(join(parityDir, `${id}.oracle.out`), b.stdout ?? Buffer.alloc(0));
      }
    }
  }

  if (!ok) execFailures++;

  results.push({
    id,
    tool,
    ok,
    input_bytes: inputBytes,
    mean_ms: meanMs >= 0 ? Number(meanMs.toFixed(3)) : null,
    p95_ms: p95Ms >= 0 ? Number(p95Ms.toFixed(3)) : null,
    stddev_ms: stddevMs >= 0 ? Number(stddevMs.toFixed(3)) : null,
    min_ms: minMs >= 0 ? Number(minMs.toFixed(3)) : null,
    max_ms: maxMs >= 0 ? Number(maxMs.toFixed(3)) : null,
    throughput_mib_s: throughputMbS !== null ? Number(throughputMbS.toFixed(2)) : null,
    max_rss_kib: maxRssKib,
    rss_wall_ms: rssWallMs >= 0 ? Number(rssWallMs.toFixed(3)) : null,
    cpu_cycles: cpuCycles !== null ? Math.round(cpuCycles) : null,
    instructions: instructions !== null ? Math.round(instructions) : null,
    cache_misses: cacheMisses !== null ? Math.round(cacheMisses) : null,
    branch_misses: branchMisses !== null ? Math.round(branchMisses) : null,
    binary_bytes: binSizes[tool] || 0,
    parity,
    parity_mode: parityMode,
    actual_parity_mode: actualParityMode,
    ...(oracleSha ? { oracle_sha256: oracleSha } : {}),
    ...(parityReason ? { parity_reason: parityReason } : {}),
  });
  const tpStr = throughputMbS !== null ? `${throughputMbS.toFixed(1)} MiB/s` : "-";
  const parStr = parity ? ` parity=${parity} [${actualParityMode}]${parityReason ? ` (${parityReason})` : ""}` : "";
  console.log(`[bench:${label}] ${id}: mean=${meanMs.toFixed(2)}ms p95=${p95Ms.toFixed(2)}ms tp=${tpStr} rss=${maxRssKib}KiB ok=${ok}${parStr}`);
}

const payload = {
  label,
  git_head: gitHead,
  blood_version: bloodVersion,
  host_blood_version: bloodVersion,
  candidate_toolkit_version: candMeta.toolkit_version,
  candidate_blood_version: candMeta.blood_version,
  oracle_toolkit_version: oracleMeta.toolkit_version,
  oracle_blood_version: oracleMeta.blood_version,
  corpus_sha256: corpusSha256,
  bin_dir: binDir,
  oracle_bin_dir: oracleDir || null,
  corpus_dir: corpusDir,
  timestamp_utc: new Date().toISOString(),
  binary_bytes: binSizes,
  binary_sha256: binSha256,
  oracle_binary_sha256: oracleSha256,
  summary: {
    total: results.length,
    failed: execFailures,
    parity_failed: parityFailures,
  },
  results,
};
writeFileSync(outJson, JSON.stringify(payload, null, 2) + "\n");

const mdLines: string[] = [
  `# Benchmark Results: ${label}`,
  ``,
  `- Git HEAD: \`${gitHead}\``,
  `- Candidate version: \`toolkit=${candMeta.toolkit_version ?? "unknown"}, blood=${candMeta.blood_version ?? "unknown"}\``,
  `- Host Blood version: \`${bloodVersion}\``,
  `- Corpus SHA-256: \`${corpusSha256}\``,
  `- Bin dir: \`${binDir}\``,
  `- Oracle: \`${oracleDir ? `${oracleDir} (toolkit=${oracleMeta.toolkit_version ?? "unknown"}, blood=${oracleMeta.blood_version ?? "unknown"})` : "none"}\``,
  `- Timestamp (UTC): \`${payload.timestamp_utc}\``,
  `- Summary: total=${results.length} failed=${execFailures} parity_failed=${parityFailures}`,
  ``,
  `| Benchmark | Tool | Mean (ms) | p95 (ms) | Stddev (ms) | Input (MiB) | Throughput (MiB/s) | Max RSS (KiB) | Binary (B) | OK | Parity |`,
  `| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | :---: | :---: |`,
];
for (const r of results) {
  const inMib = r.input_bytes > 0 ? (r.input_bytes / (1024 * 1024)).toFixed(2) : "-";
  const tp = r.throughput_mib_s !== null ? r.throughput_mib_s.toFixed(2) : "-";
  const mean = r.mean_ms !== null ? r.mean_ms.toFixed(2) : "ERR";
  const p95 = r.p95_ms !== null ? r.p95_ms.toFixed(2) : "-";
  const sd = r.stddev_ms !== null ? r.stddev_ms.toFixed(2) : "-";
  mdLines.push(`| \`${r.id}\` | \`${r.tool}\` | ${mean} | ${p95} | ${sd} | ${inMib} | ${tp} | ${r.max_rss_kib} | ${r.binary_bytes} | ${r.ok ? "ok" : "FAIL"} | ${r.parity || "-"} |`);
}
writeFileSync(outMd, mdLines.join("\n") + "\n");
console.log(`[bench:${label}] wrote ${outJson} and ${outMd}`);
console.log(`[bench:${label}] summary: total=${results.length} failed=${execFailures} parity_failed=${parityFailures}`);
if (execFailures > 0 || parityFailures > 0) {
  process.exit(1);
}
EOF
