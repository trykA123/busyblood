// Semantic self_check validators for run-bench.sh workloads without an independent oracle binary.
// Each validator returns "" on success or a failure reason. `bsql_snap` is cross-checked field by
// field against the system `sqlite3` CLI (header, ordered columns, indexes, sample row values).
import { spawnSync } from "node:child_process";
import { mkdirSync, readFileSync, rmSync } from "node:fs";
import { join } from "node:path";
import { isDeepStrictEqual } from "node:util";

function sqliteJson(db: string, sql: string): any[] | null {
  const r = spawnSync("sqlite3", ["-json", db, sql], { encoding: "utf8", maxBuffer: 16 * 1024 * 1024 });
  if (r.error || r.status !== 0) return null;
  const t = (r.stdout ?? "").trim();
  if (t.length === 0) return [];
  try {
    return JSON.parse(t);
  } catch {
    return null;
  }
}

/// Verifies one `bsql snap --json` report against `sqlite3` ground truth for every table.
export function verifyBsqlSnapAgainstSqlite(db: string, j: any): string {
  const hdr = sqliteJson(db, "SELECT * FROM pragma_page_size, pragma_page_count, pragma_freelist_count, pragma_schema_version, pragma_user_version, pragma_journal_mode, pragma_encoding");
  if (!hdr || hdr.length !== 1) return "bsql_snap sqlite3 header query failed";
  for (const k of ["page_size", "page_count", "freelist_count", "schema_version", "user_version", "journal_mode", "encoding"]) {
    if (!isDeepStrictEqual(j[k], hdr[0][k])) return `bsql_snap header field '${k}' differs from sqlite3`;
  }
  const tables = sqliteJson(db, "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name");
  if (!tables || !Array.isArray(j.tables) || j.tables.length !== tables.length || j.table_count !== tables.length) {
    return "bsql_snap table set differs from sqlite3";
  }
  let totalRows = 0;
  for (let i = 0; i < tables.length; i++) {
    const name: string = tables[i].name;
    const t = j.tables[i];
    if (t?.name !== name) return `bsql_snap table order differs at ${i}`;
    const q = name.replaceAll("'", "''");
    const cnt = sqliteJson(db, `SELECT COUNT(*) AS n FROM "${name.replaceAll('"', '""')}"`);
    if (!cnt || t.rows !== cnt[0].n) return `bsql_snap row count differs for ${name}`;
    totalRows += cnt[0].n;
    const cols = sqliteJson(db, `SELECT cid, name, type, "notnull" AS nn, dflt_value, pk, hidden FROM pragma_table_xinfo('${q}') ORDER BY cid`);
    if (!cols || !Array.isArray(t.columns) || t.columns.length !== cols.length) return `bsql_snap column count differs for ${name}`;
    for (let c = 0; c < cols.length; c++) {
      const want = { cid: cols[c].cid, name: cols[c].name, type: cols[c].type, not_null: cols[c].nn !== 0, default: cols[c].dflt_value, pk: cols[c].pk, hidden: cols[c].hidden };
      if (!isDeepStrictEqual(t.columns[c], want)) return `bsql_snap column ${c} metadata differs for ${name}`;
    }
    const idx = sqliteJson(db, `SELECT name FROM sqlite_master WHERE type='index' AND tbl_name='${q}' AND name NOT LIKE 'sqlite_%' ORDER BY name`);
    const gotIdx = (t.indexes ?? []).map((x: any) => x?.name);
    if (!idx || !isDeepStrictEqual(gotIdx, idx.map((x: any) => x.name))) return `bsql_snap index list differs for ${name}`;
    const lim = Number(j.sample_limit);
    const sample = sqliteJson(db, `SELECT * FROM "${name.replaceAll('"', '""')}" ORDER BY rowid LIMIT ${lim}`);
    if (!sample || !isDeepStrictEqual(t.sample_rows, sample)) return `bsql_snap sample rows differ for ${name}`;
    if (t.sample_truncated !== (t.rows > sample.length)) return `bsql_snap sample_truncated wrong for ${name}`;
  }
  if (j.total_rows !== totalRows) return "bsql_snap total_rows differs from sqlite3";
  return "";
}

export function verifySelfCheck(id: string, outText: string, j: any, outBytes: Buffer | null, corpusDir: string): string {
  switch (id) {
    case "blog_diagnostics":
      if (j.format !== "cargo" || j.complete !== false || j.truncated !== true || j.malformed_lines !== 0) return "blog_diagnostics schema/truncation mismatch";
      if (j.summary?.total_diagnostics !== 1500 || j.summary?.unique !== 135 || j.summary?.errors !== 900 || j.summary?.warnings !== 600 || !Array.isArray(j.diagnostics) || j.diagnostics.length !== 20) return "blog_diagnostics counts mismatch";
      return "";
    case "bmap_focus":
      if (j.focus !== "process_" || j.complete !== true || j.truncated !== false || j.skipped_files !== 0) return "bmap_focus completeness mismatch";
      if (!Array.isArray(j.files) || j.total_matches < 15) return "bmap_focus match count mismatch";
      return "";
    case "bimg_svg_convert": {
      const pngMagic = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
      if (j.ok !== true || j.src_format !== "SVG" || j.dst_format !== "png" || j.dst_width !== 256 || j.dst_height !== 256) return "bimg_svg_convert schema mismatch";
      if (!outBytes || outBytes.length < 8 || Buffer.compare(outBytes.subarray(0, 8), pngMagic) !== 0) return "bimg_svg_convert output not PNG";
      return "";
    }
    case "byq_services":
      if (j.ok !== true || j.complete !== false || j.total_services !== 202 || j.matched_services !== 202 || j.shown_services !== 20 || j.truncated !== true || !Array.isArray(j.services) || j.services.length !== 20) return "byq_services count/cap mismatch";
      if (outText.includes("COMPOSE_BENCH_CANARY_")) return "byq_services secret leak";
      return "";
    case "bbin_inspect": {
      const f = j.files?.[0];
      if (!f || f.format !== "ELF64" || f.arch !== "x86_64" || !Array.isArray(f.needed) || !f.needed.includes("libc.so.6")) return "bbin_inspect ELF metadata mismatch";
      return "";
    }
    case "benv_check":
      if (j.ok !== true || j.total_keys !== 200 || j.shown_entries !== 20 || j.truncated !== true || !Array.isArray(j.files?.[0]?.entries) || j.files[0].entries.length !== 20 || j.files[0].truncated !== true) return "benv_check schema/cap mismatch";
      if (outText.includes("opaque_bench_token_")) return "benv_check secret value leak";
      return "";
    case "bdoc_toc":
      if (j.heading_count !== 151 || !Array.isArray(j.headings) || j.headings[0]?.slug !== "architecture-reference") return "bdoc_toc heading mismatch";
      return "";
    case "barc_inspect":
      if (j.format !== "tar.gz" || j.complete !== true || j.counts?.files !== 500 || j.total_entries < 500) return "barc_inspect counts mismatch";
      return "";
    case "bsql_snap":
      if (j.complete !== true || j.sample_limit !== 3 || j.max_cell !== 120) return "bsql_snap summary mismatch";
      return verifyBsqlSnapAgainstSqlite(join(corpusDir, "bench.db"), j);
    default:
      return `no semantic self_check validator registered for ${id}`;
  }
}

function runCliSelfCheck(): void {
  let binDir = "bin";
  let corpusDir = "/tmp/busyblood-bench";
  const argv = process.argv.slice(2);
  for (let i = 0; i < argv.length; i++) {
    if (argv[i] === "--bin-dir" && i + 1 < argv.length) binDir = argv[++i];
    else if (argv[i] === "--corpus-dir" && i + 1 < argv.length) corpusDir = argv[++i];
  }
  const tmpDir = join(corpusDir, "selfcheck-tmp");
  mkdirSync(tmpDir, { recursive: true });
  const svgOut = join(tmpDir, "out.png");
  const cases: Array<{ id: string; bin: string; args: string[]; outFile?: string }> = [
    { id: "blog_diagnostics", bin: "blog", args: ["diagnostics", join(corpusDir, "cargo-diag.ndjson"), "--top", "20", "--json"] },
    { id: "bmap_focus", bin: "bmap", args: [join(corpusDir, "bmap-repo"), "--focus", "process_", "--json"] },
    { id: "bimg_svg_convert", bin: "bimg", args: ["convert", join(corpusDir, "sample.svg"), "-o", svgOut, "-w", "256", "--json"], outFile: svgOut },
    { id: "byq_services", bin: "byq", args: ["services", join(corpusDir, "compose-services.yml"), "--json"] },
    { id: "bbin_inspect", bin: "bbin", args: ["inspect", join(binDir, "bdiff"), "--json"] },
    { id: "benv_check", bin: "benv", args: ["check", join(corpusDir, "sample.env"), "--json"] },
    { id: "bdoc_toc", bin: "bdoc", args: ["toc", join(corpusDir, "sample-doc.md"), "--json"] },
    { id: "barc_inspect", bin: "barc", args: ["inspect", join(corpusDir, "sample.tar.gz"), "--json"] },
    { id: "bsql_snap", bin: "bsql", args: ["snap", join(corpusDir, "bench.db"), "--sample", "3", "--max-cell", "120", "--json"] },
  ];

  let failed = 0;
  for (const c of cases) {
    if (c.outFile) rmSync(c.outFile, { force: true });
    const r = spawnSync(join(binDir, c.bin), c.args, { maxBuffer: 64 * 1024 * 1024 });
    const outText = (r.stdout ?? Buffer.alloc(0)).toString("utf8");
    let errMsg = "";
    if (r.error || r.status !== 0) {
      errMsg = `nonzero exit status=${r.status ?? "err"}`;
    } else {
      try {
        const j = JSON.parse(outText);
        const outBytes = c.outFile ? readFileSync(c.outFile) : null;
        errMsg = verifySelfCheck(c.id, outText, j, outBytes, corpusDir);
      } catch (e) {
        errMsg = `invalid JSON: ${e}`;
      }
    }
    if (errMsg) {
      console.error(`FAIL ${c.id}: ${errMsg}`);
      failed++;
    } else {
      console.log(`PASS ${c.id}`);
    }
  }

  // --all recall checks for default-capped commands
  const byqAll = spawnSync(join(binDir, "byq"), ["services", join(corpusDir, "compose-services.yml"), "--all", "--json"], { maxBuffer: 64 * 1024 * 1024 });
  let byqAllOk = false;
  if (!byqAll.error && byqAll.status === 0) {
    try {
      const j = JSON.parse((byqAll.stdout ?? Buffer.alloc(0)).toString("utf8"));
      byqAllOk = j.total_services === 202 && j.shown_services === 202 && j.truncated === false && j.complete === true && Array.isArray(j.services) && j.services.length === 202;
    } catch { byqAllOk = false; }
  }
  if (!byqAllOk) { console.error("FAIL byq_services_all: expected 202/202 untruncated services"); failed++; }
  else console.log("PASS byq_services_all");

  const benvAll = spawnSync(join(binDir, "benv"), ["check", join(corpusDir, "sample.env"), "--all", "--json"], { maxBuffer: 64 * 1024 * 1024 });
  let benvAllOk = false;
  if (!benvAll.error && benvAll.status === 0) {
    try {
      const s = (benvAll.stdout ?? Buffer.alloc(0)).toString("utf8");
      const j = JSON.parse(s);
      benvAllOk = j.ok === true && j.total_keys === 200 && j.shown_entries === 200 && j.truncated === false && j.files?.[0]?.entries?.length === 200 && !s.includes("opaque_bench_token_");
    } catch { benvAllOk = false; }
  }
  if (!benvAllOk) { console.error("FAIL benv_check_all: expected 200/200 untruncated entries with zero leaks"); failed++; }
  else console.log("PASS benv_check_all");

  rmSync(tmpDir, { recursive: true, force: true });
  if (failed > 0) process.exit(1);
}

if (import.meta.main) {
  runCliSelfCheck();
}
