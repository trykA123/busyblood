import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { isDeepStrictEqual } from "node:util";
import { buildTarHeader, makeRes, q, runSh, withTempDir, type WorkflowCase } from "./scorecard-cases.ts";
import { verifyBsqlSnapAgainstSqlite } from "./bench-selfcheck.ts";

function parseMaxGlibcFromReadelf(readelfOut: string): string | null {
  const re = /GLIBC_(\d+(?:\.\d+)+)/g;
  let bestParts: number[] | null = null;
  let bestStr: string | null = null;
  let m: RegExpExecArray | null;
  while ((m = re.exec(readelfOut)) !== null) {
    const parts = m[1].split(".").map((n) => Number(n));
    if (!bestParts) {
      bestParts = parts;
      bestStr = `GLIBC_${m[1]}`;
      continue;
    }
    const len = Math.max(bestParts.length, parts.length);
    for (let i = 0; i < len; i++) {
      const a = parts[i] ?? 0;
      const b = bestParts[i] ?? 0;
      if (a > b) {
        bestParts = parts;
        bestStr = `GLIBC_${m[1]}`;
        break;
      }
      if (a < b) break;
    }
  }
  return bestStr;
}

export function buildScorecardCasesPart2(binDir: string, corpusDir: string): WorkflowCase[] {
  const bin = (t: string) => q(join(binDir, t));
  const c = (rel: string) => join(corpusDir, rel);
  const bdiffPath = join(binDir, "bdiff");

  return [
    {
      id: "bparq_info",
      tool: "bparq",
      category: "core",
      question: "Inspect Parquet schema, 100k rows, 10 row groups, and codecs",
      rawLabel: "tail -c 65536 sample.parquet | strings -n 4",
      rawCmd: `tail -c 65536 ${q(c("sample.parquet"))} | strings -n 4`,
      strongLabel: "tail -c 8192 sample.parquet | strings -n 4 | head -30",
      strongCmd: `tail -c 8192 ${q(c("sample.parquet"))} | strings -n 4 | head -30`,
      bloodLabel: "bparq info --json",
      bloodCmd: `${bin("bparq")} info ${q(c("sample.parquet"))} --json`,
      verifyRecall: (out) => {
        const j = JSON.parse(out);
        const checks = [j.num_rows === 100000, j.num_row_groups === 10, j.num_columns === 4];
        return makeRes(checks.filter(Boolean).length, checks.length, "100k rows + 10 RGs + 4 cols");
      },
      verifyPrecision: (_out, bdir) =>
        withTempDir((d) => {
          const bad = join(d, "bad.parquet");
          writeFileSync(bad, "NOT_PARQUET");
          const r = runSh(`${q(join(bdir, "bparq"))} info ${q(bad)}`);
          return makeRes(r.rc !== 0 ? 1 : 0, 1, "Malformed Parquet rejected cleanly");
        }),
    },
    {
      id: "bmermaid_extract",
      tool: "bmermaid",
      category: "core",
      question: "Extract & validate 50 Mermaid diagrams from Markdown",
      rawLabel: "cat bmermaid-50.md",
      rawCmd: `cat ${q(c("bmermaid-50.md"))}`,
      strongLabel: "awk count mermaid fences",
      strongCmd: `awk '/^\`\`\`mermaid/{n++}END{print n}' ${q(c("bmermaid-50.md"))}`,
      bloodLabel: "bmermaid extract-md --check-only --json",
      bloodCmd: `${bin("bmermaid")} extract-md ${q(c("bmermaid-50.md"))} --check-only --json`,
      verifyRecall: (out) => {
        const j = JSON.parse(out);
        return makeRes(j.total === 50 && j.ok === 50 && j.failed === 0 ? 2 : 0, 2, "50/50 diagrams extracted & validated");
      },
      verifyPrecision: (_out, bdir) =>
        withTempDir((d) => {
          const bad = join(d, "bad.mmd");
          writeFileSync(bad, "not_a_diagram_type\n  --> ???\n");
          const r = runSh(`${q(join(bdir, "bmermaid"))} check ${q(bad)}`);
          return makeRes(r.rc !== 0 ? 1 : 0, 1, "Invalid Mermaid syntax rejected");
        }),
    },
    {
      id: "bimg_info",
      tool: "bimg",
      category: "core",
      question: "Header-only inspect 4x 2048x2048 images (PNG, JPEG, BMP, QOI)",
      rawLabel: "identify -verbose (4 images)",
      rawCmd: `identify -verbose ${q(c("img/sample-2048.png"))} ${q(c("img/sample-2048.jpg"))} ${q(c("img/sample-2048.bmp"))} ${q(c("img/sample-2048.qoi"))}`,
      strongLabel: "identify -format '%f %m %wx%h' (PNG/JPG/BMP)",
      strongCmd: `identify -format '%f %m %wx%h\\n' ${q(c("img/sample-2048.png"))} ${q(c("img/sample-2048.jpg"))} ${q(c("img/sample-2048.bmp"))}`,
      bloodLabel: "bimg info --json (4 images)",
      bloodCmd: `${bin("bimg")} info ${q(c("img/sample-2048.png"))} ${q(c("img/sample-2048.jpg"))} ${q(c("img/sample-2048.bmp"))} ${q(c("img/sample-2048.qoi"))} --json`,
      verifyRecall: (out) => {
        const j = JSON.parse(out);
        const list = Array.isArray(j) ? j : (j.files ?? j.images ?? []);
        const ok = list.length === 4 && list.every((x: any) => x.width === 2048 && x.height === 2048);
        return makeRes(ok ? 4 : 0, 4, "4/4 formats + 2048x2048 match");
      },
      verifyPrecision: (_out, bdir) =>
        withTempDir((d) => {
          const bad = join(d, "bad.png");
          writeFileSync(bad, "NOT_AN_IMAGE");
          const r = runSh(`${q(join(bdir, "bimg"))} info ${q(bad)}`);
          return makeRes(r.rc !== 0 ? 1 : 0, 1, "Corrupt image rejected cleanly");
        }),
    },
    {
      id: "bimg_svg",
      tool: "bimg",
      category: "extension",
      question: "Rasterize SVG 1.1 vector to 256x256 PNG and detect unsupported tags",
      rawLabel: "magick sample.svg -resize 256x256 out.png",
      rawCmd: `magick ${q(c("sample.svg"))} -resize 256x256 ${q(c("tmp-sc-magick.png"))}`,
      strongLabel: "vips copy sample.svg out.png",
      strongCmd: `vips copy ${q(c("sample.svg"))} ${q(c("tmp-sc-vips.png"))} 2>/dev/null`,
      bloodLabel: "bimg convert sample.svg -w 256 --json",
      bloodCmd: `${bin("bimg")} convert ${q(c("sample.svg"))} -o ${q(c("tmp-sc-blood.png"))} -w 256 --json`,
      verifyRecall: (out, bdir) => {
        const j = JSON.parse(out);
        const infoCheck = withTempDir((d) => {
          const uf = join(d, "u.svg");
          writeFileSync(uf, '<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16"><filter id="f"/><text>x</text></svg>');
          const r = runSh(`${q(join(bdir, "bimg"))} info ${q(uf)} --json`);
          const uj = r.rc === 0 ? JSON.parse(r.stdout) : null;
          return Array.isArray(uj?.unsupported_elements) && uj.unsupported_elements.includes("text") && uj.unsupported_elements.includes("filter");
        });
        const checks = [j.ok === true, j.dst_width === 256 && j.dst_height === 256, infoCheck];
        return makeRes(checks.filter(Boolean).length, checks.length, "256x256 raster + unsupported tag detection");
      },
      verifyPrecision: (_out, bdir) =>
        withTempDir((d) => {
          const uf = join(d, "u.svg");
          const outPng = join(d, "out.png");
          writeFileSync(uf, '<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16"><text>x</text></svg>');
          const r = runSh(`${q(join(bdir, "bimg"))} convert ${q(uf)} -o ${q(outPng)} --json`);
          return makeRes(r.rc === 1 && !existsSync(outPng) ? 1 : 0, 1, "Fail-closed rc=1 + 0 output written on <text>");
        }),
    },
    {
      id: "bdiff_stat",
      tool: "bdiff",
      category: "core",
      question: "Quantify added/removed lines and hunks between two 4 MiB files",
      rawLabel: "diff -u old new",
      rawCmd: `diff -u ${q(c("diff-old.txt"))} ${q(c("diff-new.txt"))}`,
      rawAllowedExit: [0, 1],
      strongLabel: "diff -u old new | delta --paging=never",
      strongCmd: `diff -u ${q(c("diff-old.txt"))} ${q(c("diff-new.txt"))} | delta --no-gitconfig --paging=never --color-only`,
      strongAllowedExit: [0, 1],
      bloodLabel: "bdiff stat --json",
      bloodCmd: `${bin("bdiff")} stat ${q(c("diff-old.txt"))} ${q(c("diff-new.txt"))} --json`,
      verifyRecall: (out, _bdir, cdir) => {
        const j = JSON.parse(out);
        const dr = runSh(`diff -u ${q(join(cdir, "diff-old.txt"))} ${q(join(cdir, "diff-new.txt"))}`);
        let add = 0, rem = 0;
        for (const ln of dr.stdout.split("\n")) {
          if (ln.startsWith("+") && !ln.startsWith("+++")) add++;
          else if (ln.startsWith("-") && !ln.startsWith("---")) rem++;
        }
        return makeRes((j.added === add ? 1 : 0) + (j.removed === rem ? 1 : 0), 2, `Exact diff -u parity (+${add}/-${rem})`);
      },
      verifyPrecision: (_out, bdir, cdir) => {
        const r = runSh(`${q(join(bdir, "bdiff"))} stat ${q(join(cdir, "diff-old.txt"))} ${q(join(cdir, "diff-old.txt"))} --json`);
        const j = r.rc === 0 ? JSON.parse(r.stdout) : null;
        return makeRes(j?.identical === true && j?.hunk_count === 0 ? 1 : 0, 1, "0 false hunks on identical file");
      },
    },
    {
      id: "bsql_query",
      tool: "bsql",
      category: "core",
      question: "Read-only query top 20 ordered rows from 50k-row SQLite3 DB",
      rawLabel: "sqlite3 -json SELECT ... ORDER BY id LIMIT 20",
      rawCmd: `sqlite3 -json ${q(c("bench.db"))} "SELECT id, name, score, region FROM items ORDER BY id LIMIT 20"`,
      strongLabel: "sqlite3 -csv SELECT ... ORDER BY id LIMIT 20",
      strongCmd: `sqlite3 -csv ${q(c("bench.db"))} "SELECT id, name, score, region FROM items ORDER BY id LIMIT 20"`,
      bloodLabel: "bsql query ... ORDER BY id LIMIT 20 --json",
      bloodCmd: `${bin("bsql")} query ${q(c("bench.db"))} "SELECT id, name, score, region FROM items ORDER BY id LIMIT 20" --json`,
      verifyRecall: (out, _bdir, cdir) => {
        const j = JSON.parse(out);
        const ref = JSON.parse(runSh(`sqlite3 -json ${q(join(cdir, "bench.db"))} "SELECT id, name, score, region FROM items ORDER BY id LIMIT 20"`).stdout);
        const rows = Array.isArray(j) ? j : (j.rows ?? []);
        let matched = 0;
        if (Array.isArray(rows) && Array.isArray(ref) && rows.length === 20 && ref.length === 20) {
          for (let i = 0; i < 20; i++) {
            if (isDeepStrictEqual(rows[i], ref[i])) matched++;
          }
        }
        return makeRes(matched, 20, `${matched}/20 rows & all 4 fields exact match sqlite3 -json`);
      },
      verifyPrecision: (_out, bdir, cdir) => {
        const r = runSh(`${q(join(bdir, "bsql"))} query ${q(join(cdir, "bench.db"))} "DROP TABLE items"`);
        return makeRes(r.rc !== 0 ? 1 : 0, 1, "Read-only guard rejects DROP TABLE");
      },
    },
    {
      id: "bsql_snap",
      tool: "bsql",
      category: "extension",
      question: "One-shot SQLite DB snapshot (header, schema, row counts, indexes, bounded sample rows)",
      rawLabel: "sqlite3 PRAGMA + .schema + COUNT + SELECT * LIMIT 3",
      rawCmd: `sqlite3 ${q(c("bench.db"))} "PRAGMA page_size; PRAGMA page_count; PRAGMA journal_mode;" && sqlite3 ${q(c("bench.db"))} ".schema" && sqlite3 -json ${q(c("bench.db"))} "SELECT COUNT(*) AS n FROM items" && sqlite3 -json ${q(c("bench.db"))} "SELECT * FROM items ORDER BY id LIMIT 3"`,
      strongLabel: "sqlite3 .schema + COUNT + SELECT * LIMIT 3 (csv)",
      strongCmd: `sqlite3 ${q(c("bench.db"))} ".schema" && sqlite3 -csv ${q(c("bench.db"))} "SELECT COUNT(*) FROM items; SELECT * FROM items ORDER BY id LIMIT 3"`,
      bloodLabel: "bsql snap --sample 3 --max-cell 120 --json",
      bloodCmd: `${bin("bsql")} snap ${q(c("bench.db"))} --sample 3 --max-cell 120 --json`,
      verifyRecall: (out, _bdir, cdir) => {
        const j = JSON.parse(out);
        const err = verifyBsqlSnapAgainstSqlite(join(cdir, "bench.db"), j);
        const tbl = j.tables?.[0];
        const checks = [
          j.complete === true && j.table_count === 1 && j.total_rows === 50000,
          tbl?.name === "items" && tbl?.rows === 50000 && tbl?.columns?.length === 4 && tbl?.sample_rows?.length === 3,
          err === "",
        ];
        return makeRes(checks.filter(Boolean).length, checks.length, err || "Header + ordered columns + indexes + 3 sample rows equal sqlite3");
      },
      verifyPrecision: (_out, bdir) =>
        withTempDir((d) => {
          const db = join(d, "mb.db");
          const mk = runSh(`sqlite3 ${q(db)} "CREATE TABLE m(t TEXT); INSERT INTO m VALUES ('ééééé日本語日本語'), ('ok');"`);
          if (mk.rc !== 0) return makeRes(0, 2, "sqlite3 fixture creation failed");
          const okCell = (s: any) => typeof s === "string" && Buffer.byteLength(s, "utf8") <= 7 && !s.includes("\uFFFD");
          const rs = runSh(`${q(join(bdir, "bsql"))} snap ${q(db)} --max-cell 7 --json`);
          const js = rs.rc === 0 ? JSON.parse(rs.stdout) : null;
          const snapOk = js?.truncated_cells === 1 && okCell(js?.tables?.[0]?.sample_rows?.[0]?.t) && js?.tables?.[0]?.sample_rows?.[1]?.t === "ok";
          const rq = runSh(`${q(join(bdir, "bsql"))} query ${q(db)} "SELECT t FROM m ORDER BY rowid" --max-cell 7 --json`);
          const jq = rq.rc === 0 ? JSON.parse(rq.stdout) : null;
          const queryOk = jq?.truncated_cells === 1 && okCell(jq?.rows?.[0]?.t) && jq?.rows?.[1]?.t === "ok";
          return makeRes((snapOk ? 1 : 0) + (queryOk ? 1 : 0), 2, "Multibyte UTF-8 cell truncation exact (--max-cell 7, snap + query)");
        }),
    },
    {
      id: "bbin_inspect",
      tool: "bbin",
      category: "core",
      question: "Audit ELF64 binary ABI, arch, needed libs, RELR, and max GLIBC",
      rawLabel: "readelf -aW bin/bdiff",
      rawCmd: `readelf -aW ${q(bdiffPath)}`,
      strongLabel: "readelf -h -d -V bin/bdiff",
      strongCmd: `readelf -h -d -V ${q(bdiffPath)}`,
      bloodLabel: "bbin inspect --json",
      bloodCmd: `${bin("bbin")} inspect ${q(bdiffPath)} --json`,
      verifyRecall: (out) => {
        const j = JSON.parse(out);
        const f = j.files?.[0];
        const re = runSh(`readelf -h -d -V ${q(bdiffPath)}`).stdout;
        const hasRelr = re.includes("RELR");
        const wantMaxGlibc = parseMaxGlibcFromReadelf(re);
        const checks = [
          f?.format === "ELF64" && re.includes("ELF64"),
          f?.arch === "x86_64" && re.includes("X86-64"),
          Array.isArray(f?.needed) && f.needed.includes("libc.so.6") && re.includes("libc.so.6"),
          f?.has_relr === hasRelr,
          wantMaxGlibc !== null && f?.max_glibc === wantMaxGlibc,
        ];
        return makeRes(checks.filter(Boolean).length, checks.length, `5/5 readelf ELF/arch/needed/RELR/max-GLIBC(${wantMaxGlibc}) parity`);
      },
      verifyPrecision: (_out, bdir) => {
        const r = runSh(`${q(join(bdir, "bbin"))} check ${q(join(bdir, "bdiff"))} --no-home-paths --json`);
        return makeRes(r.rc === 0 ? 1 : 0, 1, "0 false home-path leaks on clean release binary");
      },
    },
    {
      id: "benv_check",
      tool: "benv",
      category: "core",
      question: "Audit 200-key .env schema & shapes with zero secret-value leakage",
      rawLabel: "cat sample.env",
      rawCmd: `cat ${q(c("sample.env"))}`,
      strongLabel: "awk -F= key names only",
      strongCmd: `awk -F= '/^[A-Z]/{print $1}' ${q(c("sample.env"))}`,
      bloodLabel: "benv check --json",
      bloodCmd: `${bin("benv")} check ${q(c("sample.env"))} --json`,
      verifyRecall: (out, bdir, cdir) => {
        const j = JSON.parse(out);
        const allR = runSh(`${q(join(bdir, "benv"))} check ${q(join(cdir, "sample.env"))} --all --json`);
        const allJ = allR.rc === 0 ? JSON.parse(allR.stdout) : null;
        const dr = runSh(`${q(join(bdir, "benv"))} diff ${q(join(cdir, "sample.env"))} ${q(join(cdir, "sample.env.example"))} --json`);
        const dj = dr.rc === 0 ? JSON.parse(dr.stdout) : null;
        const checks = [
          j.ok === true && j.total_keys === 200,
          j.shown_entries === 20 && j.truncated === true && Array.isArray(j.files?.[0]?.entries) && j.files[0].entries.length === 20,
          Boolean(allJ && allJ.shown_entries === 200 && allJ.truncated === false && allJ.files?.[0]?.entries?.length === 200),
          dj?.in_sync === true,
        ];
        return makeRes(checks.filter(Boolean).length, checks.length, "200 keys + top-20 default + --all recall + template diff sync");
      },
      verifyPrecision: (_out, bdir) =>
        withTempDir((d) => {
          const tok = "CANARY_SCORECARD_99182";
          const f = join(d, "c.env");
          const tpl = join(d, "tpl.env");
          writeFileSync(f, `API_KEY=${tok}\nPORT=not_a_port\nEXTRA=${tok}\n`);
          writeFileSync(tpl, "API_KEY=CHANGEME\nPORT=8080\nMISSING=1\n");
          const r1 = runSh(`${q(join(bdir, "benv"))} check ${q(f)} --json`);
          const r2 = runSh(`${q(join(bdir, "benv"))} diff ${q(f)} ${q(tpl)} --json`);
          const zeroLeak = !r1.stdout.includes(tok) && !r1.stderr.includes(tok) && !r2.stdout.includes(tok) && !r2.stderr.includes(tok);
          const driftPrec = r2.rc === 1 && r2.stdout.includes("MISSING") && r2.stdout.includes("EXTRA") && r2.stdout.includes("PORT");
          return makeRes((zeroLeak ? 1 : 0) + (driftPrec ? 1 : 0), 2, "0/0 canary leaks + exact drift precision");
        }),
    },
    {
      id: "bdoc_slice",
      tool: "bdoc",
      category: "core",
      question: "Surgically slice target Markdown section, TOC (151 headings), and 20 tables",
      rawLabel: "cat sample-doc.md",
      rawCmd: `cat ${q(c("sample-doc.md"))}`,
      strongLabel: "rg -n '^#{1,6} ' sample-doc.md",
      strongCmd: `rg -n '^#{1,6} ' ${q(c("sample-doc.md"))}`,
      bloodLabel: "bdoc slice --section section-1-subsystem-1",
      bloodCmd: `${bin("bdoc")} slice ${q(c("sample-doc.md"))} --section section-1-subsystem-1`,
      verifyRecall: (out, bdir, cdir) => {
        const docPath = join(cdir, "sample-doc.md");
        const docText = readFileSync(docPath, "utf8");
        const startIdx = docText.indexOf("## Section 1: Subsystem 1\n");
        const endIdx = docText.indexOf("## Section 2: Subsystem 2\n");
        const expectedSlice = startIdx >= 0 && endIdx > startIdx ? docText.slice(startIdx, endIdx) : "";
        const tocR = runSh(`${q(join(bdir, "bdoc"))} toc ${q(docPath)} --json`);
        const tocJ = tocR.rc === 0 ? JSON.parse(tocR.stdout) : null;
        const tr = runSh(`${q(join(bdir, "bdoc"))} tables ${q(docPath)} --json`);
        const tj = tr.rc === 0 ? JSON.parse(tr.stdout) : null;
        const checks = [
          tocJ?.heading_count === 151,
          tj?.table_count === 20,
          expectedSlice.length > 0 && out === expectedSlice,
        ];
        return makeRes(checks.filter(Boolean).length, checks.length, "151 headings + 20 tables + full byte-exact slice");
      },
      verifyPrecision: (_out, bdir) =>
        withTempDir((d) => {
          const md = join(d, "fenced.md");
          writeFileSync(md, "# Real Heading\n\n```sh\n# Fake Comment Heading\n## Another Fake\n```\n\n## Second Real\n");
          const r = runSh(`${q(join(bdir, "bdoc"))} toc ${q(md)} --json`);
          const j = r.rc === 0 ? JSON.parse(r.stdout) : null;
          return makeRes(j?.heading_count === 2 && !r.stdout.includes("Fake") ? 1 : 0, 1, "0 false headings inside code fences");
        }),
    },
    {
      id: "barc_inspect",
      tool: "barc",
      category: "core",
      question: "Inspect 500-file .tar.gz archive & audit Zip-Slip / bomb hazards",
      rawLabel: "bsdtar -tvf sample.tar.gz",
      rawCmd: `bsdtar -tvf ${q(c("sample.tar.gz"))}`,
      strongLabel: "tar -tzf sample.tar.gz | head -30",
      strongCmd: `tar -tzf ${q(c("sample.tar.gz"))} | head -30`,
      bloodLabel: "barc inspect --json",
      bloodCmd: `${bin("barc")} inspect ${q(c("sample.tar.gz"))} --json`,
      verifyRecall: (out, bdir, cdir) => {
        const j = JSON.parse(out);
        const tarCnt = runSh(`tar -tzf ${q(join(cdir, "sample.tar.gz"))}`).stdout.trim().split("\n").filter(Boolean).length;
        const zipSlipCaught = withTempDir((d) => {
          const bad = join(d, "slip.tar");
          writeFileSync(bad, buildTarHeader("../evil.txt"));
          const r = runSh(`${q(join(bdir, "barc"))} audit ${q(bad)} --json`);
          return r.rc === 1 && r.stdout.includes('"kind":"zip_slip"');
        });
        const checks = [j.total_entries === tarCnt, j.counts?.files === 500, zipSlipCaught];
        return makeRes(checks.filter(Boolean).length, checks.length, `${tarCnt} entries + 500 files + Zip-Slip recalled`);
      },
      verifyPrecision: (_out, bdir, cdir) => {
        const r = runSh(`${q(join(bdir, "barc"))} audit ${q(join(cdir, "sample.tar.gz"))} --json`);
        const j = r.rc === 0 ? JSON.parse(r.stdout) : null;
        return makeRes(r.rc === 0 && j?.safe === true && j?.findings_total === 0 ? 1 : 0, 1, "0 false positives on clean 500-file archive");
      },
    },
  ];
}
