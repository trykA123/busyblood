// Astra R1 regression checks executed by scripts/conformance-suite.ts.
import { spawnSync } from "node:child_process";
import { existsSync, mkdirSync, rmSync, writeFileSync } from "node:fs";
import { join } from "node:path";

export interface RunResult {
  rc: number;
  outBuf: Buffer;
  out: string;
  err: string;
}

export interface ConformanceCtx {
  binDir: string;
  tmp: string;
  emptyF: string;
  mdF: string;
  mmdF: string;
  svgPartF: string;
  pngA: string;
  pngB: string;
  ymlF: string;
  envDupF: string;
  tarF: string;
  tarBuf: Buffer;
  dbA: string;
  gitRepo: string;
  check: (cond: boolean, label: string, detail?: string) => void;
  run: (tool: string, args: string[], cwd?: string, input?: Buffer) => RunResult;
  jsonOf: (r: RunResult, label: string) => any | null;
  isValidUtf8: (buf: Buffer) => boolean;
  makeTar: (entries: Array<[string, Buffer]>) => Buffer;
}

function makeStoredZip(entries: Array<[string, Buffer]>): Buffer {
  const crcTable = new Uint32Array(256);
  for (let i = 0; i < 256; i++) {
    let c = i;
    for (let k = 0; k < 8; k++) c = (c & 1) ? (0xedb88320 ^ (c >>> 1)) : (c >>> 1);
    crcTable[i] = c >>> 0;
  }
  const crc32 = (b: Buffer) => {
    let c = 0xffffffff;
    for (let i = 0; i < b.length; i++) c = crcTable[(c ^ b[i]) & 0xff] ^ (c >>> 8);
    return (c ^ 0xffffffff) >>> 0;
  };
  const locals: Buffer[] = [];
  const centrals: Buffer[] = [];
  let off = 0;
  for (const [name, body] of entries) {
    const nb = Buffer.from(name, "utf8");
    const crc = crc32(body);
    const lh = Buffer.alloc(30);
    lh.writeUInt32LE(0x04034b50, 0); lh.writeUInt16LE(20, 4); lh.writeUInt16LE(0x0800, 6);
    lh.writeUInt32LE(crc, 14); lh.writeUInt32LE(body.length, 18); lh.writeUInt32LE(body.length, 22);
    lh.writeUInt16LE(nb.length, 26);
    locals.push(lh, nb, body);
    const ch = Buffer.alloc(46);
    ch.writeUInt32LE(0x02014b50, 0); ch.writeUInt16LE((3 << 8) | 20, 4); ch.writeUInt16LE(20, 6);
    ch.writeUInt16LE(0x0800, 8); ch.writeUInt32LE(crc, 16);
    ch.writeUInt32LE(body.length, 20); ch.writeUInt32LE(body.length, 24);
    ch.writeUInt16LE(nb.length, 28); ch.writeUInt32LE((0o100644 << 16) >>> 0, 38); ch.writeUInt32LE(off, 42);
    centrals.push(ch, nb);
    off += lh.length + nb.length + body.length;
  }
  const cd = Buffer.concat(centrals);
  const eocd = Buffer.alloc(22);
  eocd.writeUInt32LE(0x06054b50, 0);
  eocd.writeUInt16LE(entries.length, 8); eocd.writeUInt16LE(entries.length, 10);
  eocd.writeUInt32LE(cd.length, 12); eocd.writeUInt32LE(off, 16);
  return Buffer.concat([...locals, cd, eocd]);
}

export function runAstraR1Regressions(ctx: ConformanceCtx): void {
  const { tmp, emptyF, mdF, mmdF, svgPartF, pngA, pngB, ymlF, tarF, tarBuf, dbA, gitRepo, check, run, jsonOf, isValidUtf8, makeTar } = ctx;

  // A. Visual QA + deterministic error paths + SVG default reject & --allow-partial disclosure
  {
    const rDims = run("bimg", ["dims", pngA, "--deterministic", "--json"]);
    check(rDims.rc === 0 && jsonOf(rDims, "bimg_dims")?.width === 32 && !rDims.out.includes(tmp), "bimg_dims", rDims.out);
    const rDiff = run("bimg", ["diff", pngA, pngB, "--deterministic", "--json"]);
    check(rDiff.rc === 0 && jsonOf(rDiff, "bimg_diff")?.mismatched === 0 && !rDiff.out.includes(tmp), "bimg_diff", rDiff.out);
    const sheetOut = join(tmp, "sheet.png");
    const rSheet = run("bimg", ["sheet", pngA, pngB, "-o", sheetOut, "--cols", "2", "--label", "--deterministic", "--json"]);
    check(rSheet.rc === 0 && jsonOf(rSheet, "bimg_sheet")?.count === 2 && !rSheet.out.includes(tmp), "bimg_sheet", rSheet.out);
    const rCon = run("bimg", ["contrast", "--fg", "#000000", "--bg", "#ffffff", "--aa", "--json"]);
    check(rCon.rc === 0 && jsonOf(rCon, "bimg_contrast")?.aa_normal === true, "bimg_contrast", rCon.out);
    const rConFail = run("bimg", ["contrast", "--fg", "#777777", "--bg", "#888888", "--aa", "--json"]);
    check(rConFail.rc === 1 && jsonOf(rConFail, "bimg_contrast_fail")?.code === "contrast_fail", "bimg_contrast_fail", rConFail.out);
    check(run("bimg", ["dims", emptyF, "--json"]).rc === 1 && run("bimg", ["sheet", pngA, "-o", sheetOut, "--cols", "0", "--json"]).rc === 2, "bimg_bad_inputs", "");
    check(run("bimg", ["contrast", "--fg", "nothex", "--bg", "#fff", "--json"]).rc === 2, "bimg_bad_hex", "");

    // Single-image bimg budget metadata + io_limit
    for (const [tag, args] of [
      ["bimg_info_budget", ["info", pngA, "--lines", "1", "--json"]],
      ["bimg_dims_budget", ["dims", pngA, "--max-bytes", "4096", "--json"]],
      ["bimg_diff_budget", ["diff", pngA, pngB, "--max-bytes", "4096", "--json"]],
      ["bimg_contrast_budget", ["contrast", "--fg", "#000", "--bg", "#fff", "--lines", "1", "--json"]],
    ] as Array<[string, string[]]>) {
      const r = run("bimg", args);
      check(r.rc === 0 && jsonOf(r, tag)?.truncated === false, tag, r.out);
    }
    const rImgLim = run("bimg", ["dims", pngA, "--max-bytes", "12", "--json"]);
    check(rImgLim.rc === 2 && jsonOf(rImgLim, "bimg_dims_iolimit")?.code === "io_limit", "bimg_dims_iolimit", rImgLim.out);

    // Deterministic missing-file, write-failure, and mixed-batch JSON must leak ZERO tmp path prefix
    const missImg = join(tmp, "missing_det.png");
    for (const [tag, args] of [
      ["det_bimg_info_miss", ["info", missImg, "--deterministic", "--json"]],
      ["det_bimg_dims_miss", ["dims", missImg, "--deterministic", "--json"]],
      ["det_bimg_diff_miss", ["diff", pngA, missImg, "--deterministic", "--json"]],
      ["det_bimg_batch_mix", ["info", pngA, missImg, "--deterministic", "--json"]],
      ["det_bimg_write_fail", ["convert", pngA, "-o", join(tmp, "no_dir", "x.png"), "--deterministic", "--json"]],
    ] as Array<[string, string[]]>) {
      const r = run("bimg", args);
      check(r.rc !== 0 && !r.out.includes(tmp) && jsonOf(r, tag) !== null, tag, r.out);
    }

    const rMer = run("bmermaid", ["render", mmdF, "-o", join(tmp, "flow.svg"), "--deterministic", "--json"]);
    check(rMer.rc === 0 && jsonOf(rMer, "bmermaid_det")?.output === null && !rMer.out.includes(tmp), "bmermaid_det", rMer.out);
    const rMerEx = run("bmermaid", ["extract-md", mdF, "--out-dir", tmp, "--deterministic", "--json"]);
    check(rMerEx.rc === 0 && !rMerEx.out.includes(tmp), "bmermaid_extract_det", rMerEx.out);
    const rMerMiss = run("bmermaid", ["check", join(tmp, "no_diag.mmd"), "--deterministic", "--json"]);
    check(rMerMiss.rc === 1 && !rMerMiss.out.includes(tmp) && jsonOf(rMerMiss, "bmermaid_det_miss")?.code === "io_not_found", "bmermaid_det_miss", rMerMiss.out);
    const rMerWr = run("bmermaid", ["render", mmdF, "-o", join(tmp, "no_dir", "x.svg"), "--deterministic", "--json"]);
    check(rMerWr.rc === 1 && !rMerWr.out.includes(tmp) && jsonOf(rMerWr, "bmermaid_det_wr")?.path === "x.svg", "bmermaid_det_wr", rMerWr.out);

    // bimg diff & sheet partial SVG default reject (rc=2) + --allow-partial disclosure
    const partPng = join(tmp, "part_ref.png");
    run("bimg", ["convert", svgPartF, "-o", partPng, "--allow-partial-svg", "--quiet"]);
    const rDiffRej = run("bimg", ["diff", svgPartF, partPng, "--json"]);
    const jDiffRej = jsonOf(rDiffRej, "bimg_diff_svg_rej");
    check(rDiffRej.rc === 2 && jDiffRej?.code === "svg_unsupported" && jDiffRej?.omitted_elements?.includes("text"), "bimg_diff_svg_rej", rDiffRej.out);
    const rDiffAllow = run("bimg", ["diff", svgPartF, partPng, "--allow-partial", "--json"]);
    const jDiffAllow = jsonOf(rDiffAllow, "bimg_diff_svg_allow");
    check(rDiffAllow.rc === 0 && jDiffAllow?.partial === true && jDiffAllow?.omitted_elements?.includes("text") && rDiffAllow.err.includes("warning:"), "bimg_diff_svg_allow", rDiffAllow.out);
    const rDiffQuiet = run("bimg", ["diff", svgPartF, partPng, "--allow-partial", "--quiet"]);
    check(rDiffQuiet.rc === 0 && rDiffQuiet.out.includes("partial SVG") && rDiffQuiet.err === "", "bimg_diff_svg_quiet", rDiffQuiet.err);

    const blockedSheet = join(tmp, "blocked_sheet.png");
    const rSheetRej = run("bimg", ["sheet", svgPartF, "-o", blockedSheet, "--json"]);
    const jSheetRej = jsonOf(rSheetRej, "bimg_sheet_svg_rej");
    check(rSheetRej.rc === 2 && jSheetRej?.code === "svg_unsupported" && jSheetRej?.omitted_elements?.includes("text") && !existsSync(blockedSheet), "bimg_sheet_svg_rej", rSheetRej.out);
    const okSheet = join(tmp, "partial_sheet.png");
    const rSheetAllow = run("bimg", ["sheet", svgPartF, partPng, "-o", okSheet, "--allow-partial", "--json"]);
    const jSheetAllow = jsonOf(rSheetAllow, "bimg_sheet_svg_allow");
    check(rSheetAllow.rc === 0 && jSheetAllow?.partial === true && jSheetAllow?.omitted_files === 1 && jSheetAllow?.omitted_elements?.includes("text") && rSheetAllow.err.includes("warning:"), "bimg_sheet_svg_allow", rSheetAllow.out);
  }

  // B. byq docs NDJSON --max-bytes + byq services uncapped text vs capped JSON
  {
    const twoDocs = join(tmp, "two.yml");
    writeFileSync(twoDocs, "a: 123\n---\nb: 456\n");
    const rNdLim = run("byq", ["docs", twoDocs, "--ndjson", "--json", "--lines", "1", "--max-bytes", "7"]);
    const jNdLim = jsonOf(rNdLim, "byq_ndjson_iolimit");
    check(rNdLim.rc === 2 && rNdLim.err === "" && jNdLim?.ok === false && jNdLim?.code === "io_limit", "byq_ndjson_iolimit", rNdLim.out);
    const rNdOne = run("byq", ["docs", twoDocs, "--ndjson", "--json", "--max-bytes", "12"]);
    check(rNdOne.rc === 0 && rNdOne.out === '{"a":123}\n', "byq_ndjson_one_rec", rNdOne.out);
    const rSvcTxt = run("byq", ["services", ymlF]);
    check(rSvcTxt.rc === 0 && rSvcTxt.out.includes("svc_0") && rSvcTxt.out.includes("svc_24"), "byq_services_text_uncapped", rSvcTxt.out.slice(-80));
  }

  // C. barc inspect --top truncated + barc cat UTF-8 boundary & --lines across TAR, tar.gz, ZIP
  {
    check(run("barc", ["cat", tarF, "../evil.txt", "--json"]).rc === 2, "barc_cat_traversal", "");
    check(jsonOf(run("barc", ["cat", tarF, "b.bin", "--json"]), "barc_cat_bin")?.encoding === "base64", "barc_cat_bin", "");
    check(jsonOf(run("barc", ["cat", "-", "hello.txt", "--json"], undefined, tarBuf), "barc_cat_stdin")?.content === "alpha-beta-gamma-delta\n", "barc_cat_stdin", "");
    const rTop = run("barc", ["inspect", tarF, "--top", "1", "--json"]);
    check(rTop.rc === 0 && jsonOf(rTop, "barc_inspect_top_trunc")?.truncated === true, "barc_inspect_top_trunc", rTop.out);

    const uPayload = Buffer.from("café\n日🚀\nend\n", "utf8");
    const uTarBuf = makeTar([["u.txt", uPayload]]);
    const uTar = join(tmp, "u.tar"); writeFileSync(uTar, uTarBuf);
    const uTgz = join(tmp, "u.tar.gz"); writeFileSync(uTgz, Bun.gzipSync(uTarBuf));
    const uZip = join(tmp, "u.zip"); writeFileSync(uZip, makeStoredZip([["u.txt", uPayload]]));
    for (const [tag, arch] of [["tar", uTar], ["tgz", uTgz], ["zip", uZip]] as Array<[string, string]>) {
      const rJ = run("barc", ["cat", arch, "u.txt", "--lines", "1", "--max-bytes", "7", "--json"]);
      const j = jsonOf(rJ, `barc_utf8_${tag}`);
      check(rJ.rc === 0 && j?.binary === false && j?.truncated === true && j?.content === "café\n", `barc_utf8_json_${tag}`, rJ.out);
      const rT = run("barc", ["cat", arch, "u.txt", "--max-bytes", "11"]);
      check(rT.rc === 0 && isValidUtf8(rT.outBuf) && rT.out === "café\n日", `barc_utf8_text_${tag}`, rT.out);
    }
  }

  // D. bsql & benv JSON budgets + complete:false
  {
    const rSqlInfo = run("bsql", ["info", dbA, "--lines", "1", "--json"]);
    const jSqlInfo = jsonOf(rSqlInfo, "bsql_info_budget");
    check(rSqlInfo.rc === 0 && jSqlInfo?.truncated === true && jSqlInfo?.complete === false, "bsql_info_budget", rSqlInfo.out);
    const rSqlSnap = run("bsql", ["snap", dbA, "--lines", "1", "--json"]);
    const jSqlSnap = jsonOf(rSqlSnap, "bsql_snap_budget");
    check(rSqlSnap.rc === 0 && jSqlSnap?.truncated === true && jSqlSnap?.complete === false, "bsql_snap_budget", rSqlSnap.out);
    const rSqlFull = run("bsql", ["query", dbA, "SELECT id, x FROM sqliteData ORDER BY id", "--json"]);
    const midBytes = rSqlFull.outBuf.length - 8;
    const rSqlMid = run("bsql", ["query", dbA, "SELECT id, x FROM sqliteData ORDER BY id", "--json", "--max-bytes", String(midBytes)]);
    const jSqlMid = jsonOf(rSqlMid, "bsql_query_mid_budget");
    check(rSqlMid.rc === 0 && rSqlMid.outBuf.length <= midBytes && jSqlMid?.truncated === true && jSqlMid?.rows?.length >= 1, "bsql_query_mid_budget", rSqlMid.out);

    const eTgt = join(tmp, "benv_t.env"); const eTpl = join(tmp, "benv_tpl.env");
    writeFileSync(eTgt, "A=1\nE1=1\nE2=2\nE3=3\n"); writeFileSync(eTpl, "A=1\n");
    const rEnvDiff = run("benv", ["diff", eTgt, eTpl, "--json", "--lines", "1"]);
    const jEnvDiff = jsonOf(rEnvDiff, "benv_diff_lines");
    check(rEnvDiff.rc === 1 && jEnvDiff?.truncated === true && jEnvDiff?.extra_keys?.length === 1, "benv_diff_lines", rEnvDiff.out);
  }

  // E. bgit diff --stat (clean, dirty, linked worktree vs native git), -C ., status JSON modes, budgets, bdiff --stat TSV, busyblood caps
  {
    const wtDir = join(tmp, "linked_wt");
    spawnSync("git", ["-C", gitRepo, "worktree", "add", "-q", "-b", "wt-clean", wtDir, "HEAD"], { encoding: "utf8" });
    const gClean = spawnSync("git", ["-C", gitRepo, "diff", "--stat"], { encoding: "utf8" }).stdout;
    const bClean = run("bgit", ["-C", gitRepo, "diff", "--stat", "--json"]);
    const bWtClean = run("bgit", ["-C", wtDir, "diff", "--stat", "--json"]);
    check(gClean === "" && bClean.rc === 0 && jsonOf(bClean, "bgit_diff_clean")?.files_changed === 0, "bgit_diff_clean", bClean.out);
    check(bWtClean.rc === 0 && jsonOf(bWtClean, "bgit_diff_wt_clean")?.files_changed === 0, "bgit_diff_wt_clean", bWtClean.out);

    // bgit -C . status and positional file under -C .
    const rDot = run("bgit", ["-C", ".", "status", "--json"], gitRepo);
    check(rDot.rc === 0 && jsonOf(rDot, "bgit_C_dot")?.status?.clean === true, "bgit_C_dot", rDot.out);
    const rDotFile = run("bgit", ["-C", ".", "status", "sub/code.rs", "--json"], gitRepo);
    check(rDotFile.rc === 0 && jsonOf(rDotFile, "bgit_C_dot_file")?.status?.clean === true, "bgit_C_dot_file", rDotFile.out);
    check(run("bgit", ["-C", gitRepo, "snap", "--assert-clean", "--json"]).rc === 0, "bgit_clean");

    // Dirty unstaged + staged comparison vs native git
    writeFileSync(join(gitRepo, "extra.txt"), "one\ntwo\nthree\n");
    const rDirty = run("bgit", ["-C", gitRepo, "diff", "--stat", "--json"]);
    const jDirty = jsonOf(rDirty, "bgit_diff_dirty");
    check(rDirty.rc === 0 && jDirty?.files_changed === 1 && jDirty?.total_added === 1 && jDirty?.total_removed === 0, "bgit_diff_dirty", rDirty.out);
    writeFileSync(join(gitRepo, "extra.txt"), "one\ntwo\n");

    // Untracked dir aggregation, --changed-hunks, --porcelain --json, --stat --json, and --lines budgets
    mkdirSync(join(gitRepo, "out"));
    for (let i = 0; i < 6; i++) writeFileSync(join(gitRepo, "out", `o${i}.o`), "x");
    const rSnap = run("bgit", ["-C", gitRepo, "snap", "--changed-hunks", "HEAD~1..HEAD", "--ext", ".rs", "--assert-clean", "--json"]);
    const jSnap = jsonOf(rSnap, "bgit_snap_dirty");
    check(rSnap.rc === 1 && jSnap?.code === "dirty_worktree" && jSnap?.status?.untracked_dirs?.[0]?.dir === "out/" && jSnap?.changed_hunks?.files?.length >= 1, "bgit_snap_dirty", rSnap.out);
    check(run("bgit", ["-C", gitRepo, "snap", "--changed-hunks", "bad", "--json"]).rc === 2, "bgit_bad_hunks_syn");
    check(run("bgit", ["-C", gitRepo, "snap", "--changed-hunks", "HEAD~1..NO_SUCH_REF", "--json"]).rc === 1, "bgit_bad_hunks_ref");

    const rPorcJson = run("bgit", ["-C", gitRepo, "status", "--porcelain", "--json"]);
    check(rPorcJson.rc === 2 && jsonOf(rPorcJson, "bgit_porc_json")?.code === "usage_error", "bgit_porc_json", rPorcJson.out);
    const rStatJson = run("bgit", ["-C", gitRepo, "status", "--stat", "--json"]);
    const jStatJson = jsonOf(rStatJson, "bgit_stat_json");
    check(rStatJson.rc === 0 && typeof jStatJson?.files_changed === "number" && Array.isArray(jStatJson?.stats), "bgit_stat_json", rStatJson.out);
    check(jsonOf(run("bgit", ["-C", gitRepo, "files", "--json", "--lines", "1"]), "bgit_files_lines")?.truncated === true, "bgit_files_lines");
    check(jsonOf(run("bgit", ["-C", gitRepo, "log", "-n", "2", "--json", "--lines", "1"]), "bgit_log_lines")?.truncated === true, "bgit_log_lines");
    check(jsonOf(run("bgit", ["-C", gitRepo, "diff", "HEAD~1..HEAD", "--stat", "--json", "--lines", "1"]), "bgit_diff_lines")?.truncated === true, "bgit_diff_lines");
    check(jsonOf(run("bgit", ["-C", gitRepo, "snap", "--all-untracked", "--max-files", "1", "--lines", "1", "--json"]), "bgit_snap_lines")?.truncated === true, "bgit_snap_lines");

    const rPorc = run("bgit", ["-C", gitRepo, "status", "--porcelain"]);
    check(rPorc.rc === 0 && rPorc.out.includes("?? out/"), "bgit_porcelain", rPorc.out);
    const qName = 'a "b" c.txt'; writeFileSync(join(gitRepo, qName), "q\n");
    const gPorc = spawnSync("git", ["-C", gitRepo, "status", "--porcelain"], { encoding: "utf8" }).stdout;
    const bPorcQ = run("bgit", ["-C", gitRepo, "status", "--porcelain"]).out;
    check(bPorcQ === gPorc, "bgit_porcelain_quoting", `bgit=${JSON.stringify(bPorcQ)} vs git=${JSON.stringify(gPorc)}`);
    rmSync(join(gitRepo, qName));

    // bdiff --porcelain & --stat TSV (5 tab-separated columns)
    const rBdiffP = run("bdiff", ["--porcelain", emptyF, mdF]);
    const rBdiffS = run("bdiff", ["--stat", emptyF, mdF]);
    check(rBdiffP.rc === 0 && rBdiffP.out.trim().split("\t").length === 5, "bdiff_porcelain", rBdiffP.out);
    check(rBdiffS.rc === 0 && rBdiffS.out.trim().split("\t").length === 5, "bdiff_stat_tsv", rBdiffS.out);

    // busyblood cheatsheet, list, for, and capability inventory sync (24 binaries)
    const rBbC = run("busyblood", ["--cheatsheet"]);
    const rBbL = run("busyblood", ["--list", "--json"]);
    const jBbL = jsonOf(rBbL, "bb_list");
    const rBbF = run("busyblood", ["for", ".yml", "--json"]);
    const toolsList: any[] = jBbL?.tools ?? [];
    const byName = (nm: string) => toolsList.find((x: any) => x.name === nm);
    check(rBbC.rc === 0 && rBbC.out.includes("bjsonl") && rBbC.out.includes("bpty") && rBbC.out.includes("bdeps") && rBbC.out.includes("bwatch") && rBbC.out.includes("bslot")
      && rBbC.out.includes("bpoly") && rBbC.out.includes("bmcp")
      && rBbL.rc === 0 && toolsList.length === 24
      && byName("bsql")?.caps?.includes("Random") && byName("barc")?.caps?.includes("Random")
      && byName("bpty")?.caps?.includes("Process") && byName("bslot")?.caps?.includes("Process")
      && byName("bpoly")?.caps?.includes("Scheduler") && !byName("bpoly")?.caps?.includes("Clock")
      && byName("bmcp")?.caps?.includes("Clock") && byName("bmcp")?.caps?.includes("Random") && byName("bmcp")?.caps?.includes("Scheduler")
      && !toolsList.some((x: any) => x.caps?.includes("Net"))
      && toolsList.filter((x: any) => x.caps?.includes("Process")).length === 2
      && rBbF.rc === 0 && jsonOf(rBbF, "bb_for")?.tool === "byq", "busyblood_caps_and_router", rBbL.out);
    check(jsonOf(run("busyblood", ["for", ".jsonl", "--json"]), "bb_for_jsonl")?.tool === "bjsonl", "bb_for_jsonl");
    check(jsonOf(run("busyblood", ["for", "Cargo.lock", "--json"]), "bb_for_deps")?.tool === "bdeps", "bb_for_deps");
    check(jsonOf(run("busyblood", ["for", "pty", "--json"]), "bb_for_pty")?.tool === "bpty", "bb_for_pty");
    check(jsonOf(run("busyblood", ["for", "watch", "--json"]), "bb_for_watch")?.tool === "bwatch", "bb_for_watch");
    check(jsonOf(run("busyblood", ["for", "slot", "--json"]), "bb_for_slot")?.tool === "bslot", "bb_for_slot");
    check(jsonOf(run("busyblood", ["for", "polyfill", "--json"]), "bb_for_bpoly")?.tool === "bpoly", "bb_for_bpoly");
    check(jsonOf(run("busyblood", ["for", "mcp", "--json"]), "bb_for_bmcp")?.tool === "bmcp", "bb_for_bmcp");
  }

  // F. Phase 1b v0.2.0 expansion conformance: bjsonl, bpty, bdeps (+ bmermaid check), bwatch
  {
    // bjsonl: schema, top, slice, audit, --strict vs resilient, stdin `-`, --max-bytes io_limit
    const jlF = join(tmp, "trace.jsonl");
    writeFileSync(jlF, '{"tool":"run_command","CommandLine":"blog a.log && bdeps summary Cargo.lock"}\n{"cmd":"cat x | rg y"}\n{broken\n');
    const rJlS = run("bjsonl", ["schema", jlF, "--json"]);
    check(rJlS.rc === 0 && jsonOf(rJlS, "bjsonl_schema")?.malformed_lines === 1, "bjsonl_schema", rJlS.out);
    const rJlSt = run("bjsonl", ["schema", jlF, "--strict", "--json"]);
    check(rJlSt.rc === 1 && jsonOf(rJlSt, "bjsonl_strict")?.code === "parse_error", "bjsonl_strict", rJlSt.out);
    const rJlA = run("bjsonl", ["audit", jlF, "--json"]);
    const jJlA = jsonOf(rJlA, "bjsonl_audit");
    check(rJlA.rc === 0 && jJlA?.busyblood_total === 2 && jJlA?.fallback_total === 2, "bjsonl_audit", rJlA.out);
    const rJlIn = run("bjsonl", ["top", "-", "--field", "k", "--json"], undefined, Buffer.from('{"k":"a"}\n{"k":"a"}\n{"k":"b"}\n'));
    check(rJlIn.rc === 0 && jsonOf(rJlIn, "bjsonl_stdin_top")?.values?.[0]?.count === 2, "bjsonl_stdin_top", rJlIn.out);
    check(run("bjsonl", ["schema", jlF, "--max-bytes", "8", "--json"]).rc === 2, "bjsonl_iolimit");

    // bpty: interactive --send/--wait, ANSI strip, timeout rc=124, validation rc=2, --propagate-exit
    const rPty = run("bpty", ["run", "--timeout", "3000", "--send", "hi\\n", "--wait", "got:hi", "--json", "--", "/bin/sh", "-c", "read v; printf '\\033[32mgot:%s\\033[0m\\n' \"$v\""]);
    const jPty = jsonOf(rPty, "bpty_interactive");
    check(rPty.rc === 0 && jPty?.ok === true && !rPty.out.includes("\\u001b") && (jPty?.rows_text ?? []).some((s: string) => s.includes("got:hi")), "bpty_interactive", rPty.out);
    const rPtyTo = run("bpty", ["run", "--timeout", "150", "--json", "--", "/bin/sh", "-c", "exec sleep 10"]);
    check(rPtyTo.rc === 124 && jsonOf(rPtyTo, "bpty_timeout")?.timed_out === true, "bpty_timeout", rPtyTo.out);
    check(run("bpty", ["run", "--timeout", "0", "--json", "--", "/bin/true"]).rc === 2, "bpty_timeout_zero");
    check(run("bpty", ["run", "--timeout", "60001", "--json", "--", "/bin/true"]).rc === 2, "bpty_timeout_ceil");
    check(run("bpty", ["run", "--propagate-exit", "--timeout", "2000", "--json", "--", "/bin/sh", "-c", "exit 9"]).rc === 9, "bpty_prop_exit");

    // bdeps: Cargo/Blood/npm, why, impact, dups, cycles, and --mermaid compatibility with bmermaid check
    const cLock = join(tmp, "Cargo.lock");
    writeFileSync(cLock, 'version = 3\n[[package]]\nname = "a"\nversion = "1.0.0"\ndependencies = ["b"]\n[[package]]\nname = "b"\nversion = "1.0.0"\ndependencies = ["c 1.0.0"]\n[[package]]\nname = "c"\nversion = "1.0.0"\n[[package]]\nname = "c"\nversion = "2.0.0"\n');
    const rDepInfo = run("bdeps", ["info", cLock, "--json"]);
    check(rDepInfo.rc === 0 && jsonOf(rDepInfo, "bdeps_info")?.packages === 4, "bdeps_info", rDepInfo.out);
    const rDepWhy = run("bdeps", ["why", cLock, "a", "c@1.0.0", "--mermaid"]);
    const mmPath = join(tmp, "deps_why.mmd");
    writeFileSync(mmPath, rDepWhy.out);
    const rMerChk = run("bmermaid", ["check", mmPath, "--json"]);
    check(rDepWhy.rc === 0 && rDepWhy.out.startsWith("flowchart LR") && rMerChk.rc === 0, "bdeps_mermaid_compat", rDepWhy.out + rMerChk.out);
    const rDepImp = run("bdeps", ["impact", cLock, "c@1.0.0", "--json"]);
    check(rDepImp.rc === 0 && jsonOf(rDepImp, "bdeps_impact")?.affected_count === 2, "bdeps_impact", rDepImp.out);
    const rDepDups = run("bdeps", ["dups", cLock, "--json"]);
    check(rDepDups.rc === 0 && jsonOf(rDepDups, "bdeps_dups")?.duplicate_packages === 1, "bdeps_dups", rDepDups.out);
    const cycLock = join(tmp, "package.lock");
    writeFileSync(cycLock, 'Lock { deps: [ LockedDep { name: "x" version: "0.1.0" deps: ["y"] } LockedDep { name: "y" version: "0.1.0" deps: ["x"] } ] }\n');
    check(jsonOf(run("bdeps", ["cycles", cycLock, "--json"]), "bdeps_cycles")?.cyclic === true, "bdeps_cycles");
    const npmIso = join(tmp, "package-lock.json");
    writeFileSync(npmIso, JSON.stringify({
      name: "app", version: "1.0.0", lockfileVersion: 3,
      packages: {
        "": { name: "app", version: "1.0.0", dependencies: { a: "1", b: "1" } },
        "node_modules/a": { version: "1.0.0", dependencies: { shared: "1" } },
        "node_modules/b": { version: "1.0.0", dependencies: { shared: "1" } },
        "node_modules/a/node_modules/shared": { version: "1.0.0", dependencies: { leaf: "1" } },
        "node_modules/b/node_modules/shared": { version: "1.0.0", dependencies: { leaf: "2" } },
        "node_modules/a/node_modules/leaf": { version: "1.0.0" },
        "node_modules/b/node_modules/leaf": { version: "2.0.0" },
      },
    }));
    const jNpmPos = jsonOf(run("bdeps", ["why", npmIso, "b", "leaf@2.0.0", "--format", "npm", "--json"]), "bdeps_npm_iso_pos");
    const jNpmNeg = jsonOf(run("bdeps", ["why", npmIso, "b", "leaf@1.0.0", "--format", "npm", "--json"]), "bdeps_npm_iso_neg");
    check(jNpmPos?.found === true && jNpmPos?.hops === 2 && jNpmNeg?.found === false, "bdeps_npm_multi_install_why", JSON.stringify([jNpmPos, jNpmNeg]));
    const jImp2 = jsonOf(run("bdeps", ["impact", npmIso, "leaf@2.0.0", "--format", "npm", "--json"]), "bdeps_npm_iso_imp2");
    const imp2Names = (jImp2?.affected ?? []).map((x: any) => x.name);
    check(imp2Names.includes("b") && imp2Names.includes("shared") && !imp2Names.includes("a"), "bdeps_npm_multi_install_imp", JSON.stringify(imp2Names));

    // bwatch: missing path rc=2, idle timeout rc=124, invalid timeout rc=2, live event capture rc=0
    const wDir = join(tmp, "watch_conf"); mkdirSync(wDir);
    check(run("bwatch", ["--timeout", "0", "--json", wDir]).rc === 2, "bwatch_timeout_zero");
    const rWTo = run("bwatch", ["--timeout", "100", "--json", wDir]);
    check(rWTo.rc === 124 && jsonOf(rWTo, "bwatch_timeout")?.timed_out === true, "bwatch_timeout", rWTo.out);
    const rWLive = spawnSync("sh", ["-c", `(sleep 0.04; printf ok > "${wDir}/hit.txt") & "${ctx.binDir}/bwatch" --timeout 2000 --debounce 20 --json "${wDir}"; rc=$?; wait; exit $rc`], { encoding: "utf8", timeout: 5000 });
    const jWLive = (() => { try { return JSON.parse(rWLive.stdout); } catch { return null; } })();
    check(rWLive.status === 0 && jWLive?.ok === true && (jWLive?.events ?? []).some((e: any) => e.path?.endsWith("/hit.txt")), "bwatch_live_event", rWLive.stdout + rWLive.stderr);

    // bslot: status --json, drop-in mode, exit propagation, invalid bucket rc=2, missing command rc=127
    const rSlotSt = run("bslot", ["status", "--json"]);
    const jSlotSt = jsonOf(rSlotSt, "bslot_status");
    check(rSlotSt.rc === 0 && jSlotSt?.ok === true && jSlotSt?.cpus >= 1 && jSlotSt?.recommended_jobs?.heavy >= 1, "bslot_status", rSlotSt.out);
    const rSlotDrop = run("bslot", ["/bin/sh", "-c", "exit 7"]);
    check(rSlotDrop.rc === 7, "bslot_dropin_exit", `rc=${rSlotDrop.rc}`);
    const rSlotJson = run("bslot", ["run", "--no-cgroup", "--bucket", "micro", "--json", "--", "/bin/true"]);
    const jSlotJson = jsonOf(rSlotJson, "bslot_run_json");
    check(rSlotJson.rc === 0 && jSlotJson?.ok === true && jSlotJson?.bucket === "micro" && jSlotJson?.cgroup_used === false, "bslot_run_json", rSlotJson.out);
    check(run("bslot", ["run", "--bucket", "bogus", "--json", "--", "/bin/true"]).rc === 2, "bslot_bad_bucket");
    const rSlotMiss = run("bslot", ["run", "--no-cgroup", "--json", "--", "no_such_bslot_bin_99182"]);
    check(rSlotMiss.rc === 127 && jsonOf(rSlotMiss, "bslot_missing_bin")?.code === "io_not_found", "bslot_missing_bin", rSlotMiss.out);
  }

  // G. v0.3.0 conformance: bpoly (scan, parity, caps, --help, invalid flag) and bmcp (--help, --list-tools, stdio JSON-RPC, confinement)
  {
    // bpoly: help, scan --json, --strict on untagged, caps --json, invalid flag rc=2
    const rPolyHelp = run("bpoly", ["--help"]);
    check(rPolyHelp.rc === 0 && rPolyHelp.out.includes("scan") && rPolyHelp.out.includes("parity") && rPolyHelp.out.includes("caps"), "bpoly_help", rPolyHelp.out);
    check(run("bpoly", ["scan", "--bogus-flag", "--json"]).rc === 2, "bpoly_invalid_flag");

    const polyWs = join(tmp, "poly_ws");
    mkdirSync(join(polyWs, "libs", "demo"), { recursive: true });
    writeFileSync(join(polyWs, "workspace.blood"), 'Workspace {\n    toolchain: "0.0.26"\n    members: ["libs/*"]\n    grants: []\n}\n');
    writeFileSync(join(polyWs, "libs", "demo", "package.blood"), 'Package {\n    name: "demo"\n    src: "."\n    caps: []\n}\n');
    writeFileSync(join(polyWs, "libs", "demo", "lib.blood"), '/// demo\nnamespace demo\n// blood-polyfill(0.0.26): sample_shim -> retire when std lands\npub fn x() -> u64 { 1 }\n');
    writeFileSync(join(polyWs, "libs", "POLYFILLS.md"), '| Marker Tag |\n| :--- |\n| `// blood-polyfill(0.0.26): sample_shim` |\n');

    const rPolyScan = run("bpoly", ["scan", polyWs, "--strict", "--json"]);
    const jPolyScan = jsonOf(rPolyScan, "bpoly_scan_clean");
    check(rPolyScan.rc === 0 && jPolyScan?.schema_version === "bpoly.scan.v1" && jPolyScan?.ok === true && jPolyScan?.summary?.current === 1, "bpoly_scan_clean", rPolyScan.out);

    const rPolyCaps = run("bpoly", ["caps", polyWs, "--strict", "--json"]);
    const jPolyCaps = jsonOf(rPolyCaps, "bpoly_caps_clean");
    check(rPolyCaps.rc === 0 && jPolyCaps?.schema_version === "bpoly.caps.v1" && jPolyCaps?.ok === true, "bpoly_caps_clean", rPolyCaps.out);

    writeFileSync(join(polyWs, "libs", "demo", "untagged.blood"), '/// bad\nnamespace demo\n// TODO(blood 0.0.26): untagged\npub fn y() -> u64 { 2 }\n');
    const rPolyStrict = run("bpoly", ["scan", polyWs, "--strict", "--json"]);
    check(rPolyStrict.rc === 1 && (jsonOf(rPolyStrict, "bpoly_scan_untagged")?.untagged?.length ?? 0) >= 1, "bpoly_scan_untagged", rPolyStrict.out);

    // bmcp: help, --list-tools --json, invalid flag rc=2, JSON-RPC initialize + tools/list + confined tools/call + escape reject
    const rMcpHelp = run("bmcp", ["--help"]);
    check(rMcpHelp.rc === 0 && rMcpHelp.out.includes("--list-tools") && rMcpHelp.out.includes("--root"), "bmcp_help", rMcpHelp.out);
    check(run("bmcp", ["--bogus-flag", "--json"]).rc === 2, "bmcp_invalid_flag");
    check(run("bmcp", ["--max-bytes", "0", "--json"]).rc === 2, "bmcp_max_bytes_zero");

    const rMcpList = run("bmcp", ["--list-tools", "--json"]);
    const jMcpList = jsonOf(rMcpList, "bmcp_list_tools");
    check(rMcpList.rc === 0 && Array.isArray(jMcpList?.tools) && jMcpList.tools.length === 7, "bmcp_list_tools", rMcpList.out);

    const mcpRoot = join(tmp, "mcp_root");
    mkdirSync(mcpRoot, { recursive: true });
    writeFileSync(join(mcpRoot, "notes.md"), "# Heading\n\nHello MCP.\n");
    const rpcReq = [
      JSON.stringify({ jsonrpc: "2.0", id: 1, method: "initialize", params: { protocolVersion: "2024-11-05", capabilities: {}, clientInfo: { name: "conf", version: "1" } } }),
      JSON.stringify({ jsonrpc: "2.0", id: 2, method: "tools/list", params: {} }),
      JSON.stringify({ jsonrpc: "2.0", id: 3, method: "tools/call", params: { name: "bdoc_slice", arguments: { path: "notes.md" } } }),
      JSON.stringify({ jsonrpc: "2.0", id: 4, method: "tools/call", params: { name: "bdoc_slice", arguments: { path: "../doc.md" } } }),
    ].join("\n") + "\n";
    const rMcpRpc = run("bmcp", ["--root", mcpRoot], undefined, Buffer.from(rpcReq, "utf8"));
    const rpcLines = rMcpRpc.out.trim().split("\n").filter(Boolean).map((l) => { try { return JSON.parse(l); } catch { return null; } });
    check(
      rMcpRpc.rc === 0 && rpcLines.length === 4
      && rpcLines[0]?.result?.serverInfo?.name === "bmcp"
      && rpcLines[1]?.result?.tools?.length === 7
      && rpcLines[2]?.result?.isError !== true && String(rpcLines[2]?.result?.content?.[0]?.text ?? "").includes("Heading")
      && rpcLines[3]?.result?.isError === true,
      "bmcp_stdio_rpc_and_confinement",
      rMcpRpc.out,
    );
  }
}
