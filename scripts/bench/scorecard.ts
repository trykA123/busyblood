#!/usr/bin/env bun
/**
 * Unified 25-workflow 4-Axis Head-to-Head Scorecard for busyblood.
 * Measures Speed (median/p95 ms, peak RSS KiB, speedup), Tokens (bytes & BPE vs raw & strong),
 * Accuracy/Recall (%), and Precision/Zero-Leak (%).
 */

import { spawnSync } from "node:child_process";
import { accessSync, constants, existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { performance } from "node:perf_hooks";
import { buildScorecardCases, type EvalResult } from "./scorecard-cases.ts";

interface CmdMeasure {
  label: string;
  ok: boolean;
  exit_code: number;
  bytes: number;
  approx_bpe_tokens: number;
  median_ms: number;
  p95_ms: number;
  peak_rss_kib: number;
}

interface ScorecardRow {
  id: string;
  tool: string;
  category: "core" | "extension";
  question: string;
  raw: CmdMeasure;
  strong: CmdMeasure;
  blood: CmdMeasure;
  speedup_vs_raw_x: number | null;
  speedup_vs_strong_x: number | null;
  approx_bpe_reduction_vs_raw_pct: number | null;
  approx_bpe_reduction_vs_strong_pct: number | null;
  recall: EvalResult;
  precision: EvalResult;
}

const BPE_PRETOKEN_RE =
  /'(?:[sdmt]|ll|ve|re)| ?[A-Za-z_][A-Za-z0-9_]*|\d{1,3}| ?[^\sA-Za-z0-9_\r\n]+|\r?\n|[ \t]+/g;

function estimateApproxBpeTokens(text: string): number {
  if (text.length === 0) return 0;
  let total = 0;
  BPE_PRETOKEN_RE.lastIndex = 0;
  let m: RegExpExecArray | null;
  while ((m = BPE_PRETOKEN_RE.exec(text)) !== null) {
    const tok = m[0];
    const len = tok.length;
    if (len <= 3) {
      total += 1;
      continue;
    }
    const c0 = tok.charCodeAt(0);
    if (c0 === 32 || c0 === 9) {
      const trimmed = tok.trimStart().length;
      total += trimmed === 0 ? Math.ceil(len / 4) : trimmed <= 8 ? 1 : Math.ceil(trimmed / 4);
    } else if ((c0 >= 65 && c0 <= 90) || (c0 >= 97 && c0 <= 122) || c0 === 95) {
      total += len <= 8 ? 1 : Math.ceil(len / 4);
    } else {
      total += Math.ceil(len / 2);
    }
  }
  return total;
}

function percentile(xs: number[], p: number): number {
  const sorted = [...xs].sort((a, b) => a - b);
  if (sorted.length === 0) return 0;
  const idx = Math.min(sorted.length - 1, Math.ceil((p / 100) * sorted.length) - 1);
  return sorted[Math.max(0, idx)];
}

function reductionPct(base: number, cand: number): number | null {
  if (base <= 0) return null;
  return Number((((base - cand) / base) * 100).toFixed(2));
}

function medianOrNull(xs: number[]): number | null {
  if (xs.length === 0) return null;
  const s = [...xs].sort((a, b) => a - b);
  const mid = Math.floor(s.length / 2);
  const v = s.length % 2 === 1 ? s[mid] : (s[mid - 1] + s[mid]) / 2;
  return Number(v.toFixed(2));
}

/// Heavy-payload workflows: raw verbose control emits at least 64 KiB of stdout.
const HEAVY_RAW_BYTES = 65536;

function isExecutable(p: string): boolean {
  try {
    accessSync(p, constants.X_OK);
    return true;
  } catch {
    return false;
  }
}

function ensureMeasureRss(corpusDir: string): string {
  const measureRssBin = join(corpusDir, "measure_rss");
  if (isExecutable(measureRssBin)) return measureRssBin;

  const measureRssSrc = join(import.meta.dir, "measure_rss.c");
  if (existsSync(measureRssSrc)) {
    mkdirSync(corpusDir, { recursive: true });
    const cc = spawnSync(
      "clang",
      ["-O2", "-Wall", "-Wextra", "-Werror", measureRssSrc, "-o", measureRssBin],
      { encoding: "utf8" },
    );
    if (cc.error || cc.status !== 0 || !isExecutable(measureRssBin)) {
      console.error(
        `[scorecard] ERROR: failed to compile ${measureRssSrc} -> ${measureRssBin}: ${(cc.stderr ?? String(cc.error ?? `rc=${cc.status}`)).trim()}`,
      );
      process.exit(1);
    }
    return measureRssBin;
  }

  const measureRssSh = join(import.meta.dir, "measure-rss.sh");
  if (isExecutable(measureRssSh)) return measureRssSh;

  console.error(
    `[scorecard] ERROR: executable RSS helper missing (${measureRssBin}, ${measureRssSrc}, ${measureRssSh})`,
  );
  process.exit(1);
}

function measureCommand(
  label: string,
  cmd: string,
  runs: number,
  warmup: number,
  measureRssBin: string,
  rssTmpPath: string,
  allowedExit: number[] = [0],
): { stats: CmdMeasure; stdout: string } {
  const maxBuffer = 64 * 1024 * 1024;
  for (let w = 0; w < warmup; w++) {
    spawnSync("sh", ["-c", cmd], { stdio: ["ignore", "pipe", "pipe"], maxBuffer });
  }
  const times: number[] = [];
  let firstOut = Buffer.alloc(0);
  let lastExit = -1;
  let ok = true;
  for (let r = 0; r < runs; r++) {
    const t0 = performance.now();
    const res = spawnSync("sh", ["-c", cmd], { stdio: ["ignore", "pipe", "pipe"], maxBuffer });
    times.push(performance.now() - t0);
    lastExit = res.status ?? -1;
    if (res.error || !allowedExit.includes(lastExit)) ok = false;
    if (r === 0) firstOut = res.stdout ?? Buffer.alloc(0);
  }

  rmSync(rssTmpPath, { force: true });
  const rssRes = spawnSync(measureRssBin, ["--out", rssTmpPath, "--quiet", "--", "sh", "-c", cmd], {
    stdio: ["ignore", "ignore", "pipe"],
    encoding: "utf8",
  });
  let peakRss = -1;
  const rssExitOk = !rssRes.error && allowedExit.includes(rssRes.status ?? -1);
  if (rssExitOk && existsSync(rssTmpPath)) {
    try {
      const rd = JSON.parse(readFileSync(rssTmpPath, "utf8"));
      if (typeof rd?.max_rss_kib === "number" && Number.isInteger(rd.max_rss_kib) && rd.max_rss_kib > 0) {
        peakRss = rd.max_rss_kib;
      }
    } catch {
      peakRss = -1;
    }
  }
  if (!rssExitOk || !Number.isInteger(peakRss) || peakRss <= 0) {
    console.error(
      `[scorecard] ERROR: failed to measure peak RSS for '${label}' via ${measureRssBin} (rc=${rssRes.status ?? "err"}, rss=${peakRss}): ${(rssRes.stderr ?? "").trim()}`,
    );
    process.exit(1);
  }

  const text = firstOut.toString("utf8");
  return {
    stdout: text,
    stats: {
      label,
      ok,
      exit_code: lastExit,
      bytes: firstOut.length,
      approx_bpe_tokens: estimateApproxBpeTokens(text),
      median_ms: Number(percentile(times, 50).toFixed(2)),
      p95_ms: Number(percentile(times, 95).toFixed(2)),
      peak_rss_kib: peakRss,
    },
  };
}

function parseOpts(argv: string[]) {
  const repoRoot = join(import.meta.dir, "..", "..");
  const opts = {
    binDir: join(repoRoot, "bin"),
    corpusDir: "/tmp/busyblood-bench",
    runs: 5,
    warmup: 1,
    outJson: "",
    outMd: "",
  };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === "--bin-dir" && i + 1 < argv.length) opts.binDir = argv[++i];
    else if (a === "--corpus-dir" && i + 1 < argv.length) opts.corpusDir = argv[++i];
    else if (a === "--runs" && i + 1 < argv.length) opts.runs = Number(argv[++i]);
    else if (a === "--warmup" && i + 1 < argv.length) opts.warmup = Number(argv[++i]);
    else if (a === "--out" && i + 1 < argv.length) opts.outJson = argv[++i];
    else if (a === "--md" && i + 1 < argv.length) opts.outMd = argv[++i];
  }
  if (!opts.outJson) opts.outJson = join(opts.corpusDir, "scorecard-v040.json");
  if (!opts.outMd) opts.outMd = join(opts.corpusDir, "scorecard-v040.md");
  return opts;
}

function main(): void {
  const opts = parseOpts(process.argv.slice(2));
  const measureRssBin = ensureMeasureRss(opts.corpusDir);
  const rssTmp = join(opts.corpusDir, "rss-scorecard-tmp.json");
  const cases = buildScorecardCases(opts.binDir, opts.corpusDir);

  let failures = 0;
  const rows: ScorecardRow[] = cases.map((wf) => {
    const raw = measureCommand(
      wf.rawLabel, wf.rawCmd, opts.runs, opts.warmup, measureRssBin, rssTmp, wf.rawAllowedExit ?? [0],
    );
    const strong = measureCommand(
      wf.strongLabel, wf.strongCmd, opts.runs, opts.warmup, measureRssBin, rssTmp, wf.strongAllowedExit ?? [0],
    );
    const blood = measureCommand(
      wf.bloodLabel, wf.bloodCmd, opts.runs, opts.warmup, measureRssBin, rssTmp, [0],
    );

    const recall = wf.verifyRecall(blood.stdout, opts.binDir, opts.corpusDir);
    const precision = wf.verifyPrecision(blood.stdout, opts.binDir, opts.corpusDir);

    if (!raw.stats.ok || !strong.stats.ok || !blood.stats.ok || recall.pct < 100 || precision.pct < 100) {
      failures++;
    }

    const spRaw = blood.stats.median_ms > 0 ? Number((raw.stats.median_ms / blood.stats.median_ms).toFixed(2)) : null;
    const spStrong = blood.stats.median_ms > 0 ? Number((strong.stats.median_ms / blood.stats.median_ms).toFixed(2)) : null;
    const bpeRaw = reductionPct(raw.stats.approx_bpe_tokens, blood.stats.approx_bpe_tokens);
    const bpeStrong = reductionPct(strong.stats.approx_bpe_tokens, blood.stats.approx_bpe_tokens);

    console.log(
      `[scorecard] ${wf.id}: med=${blood.stats.median_ms}ms p95=${blood.stats.p95_ms}ms rss=${blood.stats.peak_rss_kib}KiB | ` +
      `vs_raw=${spRaw}x vs_strong=${spStrong}x | approx_bpe=${blood.stats.approx_bpe_tokens} (raw:${bpeRaw}% strong:${bpeStrong}%) | ` +
      `recall=${recall.pct}% prec=${precision.pct}% ok=${raw.stats.ok && strong.stats.ok && blood.stats.ok}`,
    );

    return {
      id: wf.id,
      tool: wf.tool,
      category: wf.category,
      question: wf.question,
      raw: raw.stats,
      strong: strong.stats,
      blood: blood.stats,
      speedup_vs_raw_x: spRaw,
      speedup_vs_strong_x: spStrong,
      approx_bpe_reduction_vs_raw_pct: bpeRaw,
      approx_bpe_reduction_vs_strong_pct: bpeStrong,
      recall,
      precision,
    };
  });

  const sumRawMs = rows.reduce((s, r) => s + r.raw.median_ms, 0);
  const sumStrongMs = rows.reduce((s, r) => s + r.strong.median_ms, 0);
  const sumBloodMs = rows.reduce((s, r) => s + r.blood.median_ms, 0);
  const sumRawBpe = rows.reduce((s, r) => s + r.raw.approx_bpe_tokens, 0);
  const sumStrongBpe = rows.reduce((s, r) => s + r.strong.approx_bpe_tokens, 0);
  const sumBloodBpe = rows.reduce((s, r) => s + r.blood.approx_bpe_tokens, 0);
  const sumRawBytes = rows.reduce((s, r) => s + r.raw.bytes, 0);
  const sumStrongBytes = rows.reduce((s, r) => s + r.strong.bytes, 0);
  const sumBloodBytes = rows.reduce((s, r) => s + r.blood.bytes, 0);
  const meanRecall = Number((rows.reduce((s, r) => s + r.recall.pct, 0) / rows.length).toFixed(2));
  const meanPrecision = Number((rows.reduce((s, r) => s + r.precision.pct, 0) / rows.length).toFixed(2));
  const definedVsStrong = rows.map((r) => r.approx_bpe_reduction_vs_strong_pct).filter((v): v is number => v !== null);
  const definedVsRaw = rows.map((r) => r.approx_bpe_reduction_vs_raw_pct).filter((v): v is number => v !== null);
  const heavyRows = rows.filter((r) => r.raw.bytes >= HEAVY_RAW_BYTES);
  const heavyVsRaw = heavyRows.map((r) => r.approx_bpe_reduction_vs_raw_pct).filter((v): v is number => v !== null);
  const undefinedVsStrong = rows.filter((r) => r.approx_bpe_reduction_vs_strong_pct === null).map((r) => r.id);
  const undefinedVsRaw = rows.filter((r) => r.approx_bpe_reduction_vs_raw_pct === null).map((r) => r.id);
  const pairedMedianVsStrong = medianOrNull(definedVsStrong);
  const pairedMedianVsRaw = medianOrNull(definedVsRaw);
  const heavyMedianVsRaw = medianOrNull(heavyVsRaw);

  const report = {
    schema: "busyblood.scorecard.v1",
    token_count_method: "approx_bpe_heuristic_o200k_pretoken",
    generated_utc: new Date().toISOString(),
    runs: opts.runs,
    warmup: opts.warmup,
    summary: {
      workflows_total: rows.length,
      workflows_failed: failures,
      raw_total_median_ms: Number(sumRawMs.toFixed(2)),
      strong_total_median_ms: Number(sumStrongMs.toFixed(2)),
      blood_total_median_ms: Number(sumBloodMs.toFixed(2)),
      aggregate_speedup_vs_raw_x: Number((sumRawMs / sumBloodMs).toFixed(2)),
      aggregate_speedup_vs_strong_x: Number((sumStrongMs / sumBloodMs).toFixed(2)),
      raw_total_bytes: sumRawBytes,
      strong_total_bytes: sumStrongBytes,
      blood_total_bytes: sumBloodBytes,
      raw_total_approx_bpe_tokens: sumRawBpe,
      strong_total_approx_bpe_tokens: sumStrongBpe,
      blood_total_approx_bpe_tokens: sumBloodBpe,
      approx_bpe_reduction_vs_raw_pct: reductionPct(sumRawBpe, sumBloodBpe),
      approx_bpe_reduction_vs_strong_pct: reductionPct(sumStrongBpe, sumBloodBpe),
      paired_median_approx_bpe_reduction_vs_strong_pct: pairedMedianVsStrong,
      paired_median_approx_bpe_reduction_vs_raw_pct: pairedMedianVsRaw,
      paired_defined_vs_strong: definedVsStrong.length,
      paired_negative_vs_strong: definedVsStrong.filter((v) => v < 0).length,
      paired_undefined_vs_strong: undefinedVsStrong,
      paired_undefined_vs_raw: undefinedVsRaw,
      heavy_payload_raw_bytes_threshold: HEAVY_RAW_BYTES,
      heavy_payload_workflows: heavyRows.map((r) => r.id),
      heavy_payload_median_approx_bpe_reduction_vs_raw_pct: heavyMedianVsRaw,
      mean_recall_pct: meanRecall,
      mean_precision_pct: meanPrecision,
    },
    rows,
  };
  writeFileSync(opts.outJson, JSON.stringify(report, null, 2) + "\n");

  const md = [
    "# 4-Axis Head-to-Head Scorecard (busyblood v0.4.0)",
    "",
    `- Workflows: **${rows.length}**, failed: **${failures}**`,
    `- Token estimator: \`approx_bpe_heuristic_o200k_pretoken\` (offline heuristic pre-tokenization approximation; exact raw byte counts also recorded in JSON)`,
    `- **Axis 1 (Speed):** aggregate median **${report.summary.blood_total_median_ms} ms** vs raw classic/Rust **${report.summary.raw_total_median_ms} ms** (**${report.summary.aggregate_speedup_vs_raw_x}x**) and strong pipelines **${report.summary.strong_total_median_ms} ms** (**${report.summary.aggregate_speedup_vs_strong_x}x**)`,
    `- **Axis 2 (Tokens):** aggregate approx BPE **${sumBloodBpe}** vs raw **${sumRawBpe}** (**${report.summary.approx_bpe_reduction_vs_raw_pct}%** reduction) and strong pipelines **${sumStrongBpe}** (**${report.summary.approx_bpe_reduction_vs_strong_pct}%** reduction)`,
    `- **Axis 2b (Paired Tokens):** paired median approx-BPE reduction vs strong **${pairedMedianVsStrong}%** (${definedVsStrong.length} defined, ${definedVsStrong.filter((v) => v < 0).length} negative, undefined: ${undefinedVsStrong.join(", ") || "none"}), vs raw **${pairedMedianVsRaw}%** (undefined: ${undefinedVsRaw.join(", ") || "none"}), heavy-payload (raw >= ${HEAVY_RAW_BYTES} B, ${heavyRows.length} workflows) median vs raw **${heavyMedianVsRaw}%**`,
    `- **Axis 3 (Accuracy / Recall):** **${meanRecall}%** mean ground-truth recall`,
    `- **Axis 4 (Precision / Zero-Leak):** **${meanPrecision}%** mean precision & zero-leak verification`,
    "",
    "| Workflow | Tool | Blood Med/p95 (ms) | RSS (KiB) | Speed vs Raw | Speed vs Strong | Blood Approx BPE | Approx BPE vs Raw | Approx BPE vs Strong | Recall | Precision / Zero-Leak |",
    "| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | :--- |",
    ...rows.map(
      (r) =>
        `| \`${r.id}\` | \`${r.tool}\` | ${r.blood.median_ms}/${r.blood.p95_ms} | ${r.blood.peak_rss_kib} | ${r.speedup_vs_raw_x}x | ${r.speedup_vs_strong_x}x | ${r.blood.approx_bpe_tokens} | ${r.approx_bpe_reduction_vs_raw_pct ?? "-"}% | ${r.approx_bpe_reduction_vs_strong_pct ?? "-"}% | ${r.recall.pct}% | ${r.precision.pct}% (${r.precision.note}) |`,
    ),
  ];
  writeFileSync(opts.outMd, md.join("\n") + "\n");

  console.log(
    `\n[scorecard] DONE total=${rows.length} failed=${failures} | ` +
    `speed: ${report.summary.aggregate_speedup_vs_raw_x}x vs raw, ${report.summary.aggregate_speedup_vs_strong_x}x vs strong | ` +
    `approx_bpe: ${sumRawBpe}->${sumBloodBpe} (${report.summary.approx_bpe_reduction_vs_raw_pct}% vs raw, ${report.summary.approx_bpe_reduction_vs_strong_pct}% vs strong) | ` +
    `recall=${meanRecall}% precision=${meanPrecision}%`,
  );
  console.log(`Wrote ${opts.outJson} and ${opts.outMd}`);
  if (failures > 0) process.exit(1);
}

main();
