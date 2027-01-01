// Cross-CLI black-box conformance suite for all 24 busyblood binaries.
import { spawnSync } from "node:child_process";
import { chmodSync, mkdirSync, readFileSync, rmSync, statSync, symlinkSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { Database } from "bun:sqlite";
import { runAstraR1Regressions, type ConformanceCtx } from "./conformance-regressions.ts";

const versionBloodPath = join(import.meta.dir, "..", "libs", "bcore", "version.blood");
const versionMatches = [...readFileSync(versionBloodPath, "utf8").matchAll(/^[ \t]*pub[ \t]+const[ \t]+TOOLKIT_VERSION:[ \t]*str[ \t]*=[ \t]*"([^"]+)"[ \t]*$/gm)];
if (versionMatches.length !== 1 || !versionMatches[0][1]) {
  throw new Error(`FAIL: expected exactly 1 TOOLKIT_VERSION in ${versionBloodPath} (found ${versionMatches.length})`);
}
const expectedVersion = versionMatches[0][1];

const binDir = process.argv[2];
const tmp = process.argv[3];
let pass = 0;
let fail = 0;

function check(cond: boolean, label: string, detail = "") {
  if (cond) { pass++; }
  else { fail++; console.error(`FAIL: ${label}: ${detail.trim()}`); }
}

function run(tool: string, args: string[], cwd?: string, input?: Buffer) {
  const r = spawnSync(join(binDir, tool), args, {
    cwd: cwd ?? tmp, input, encoding: "buffer", timeout: 8000,
    stdio: [input !== undefined ? "pipe" : "ignore", "pipe", "pipe"],
  });
  return {
    rc: r.status ?? -1,
    outBuf: r.stdout ?? Buffer.alloc(0),
    out: (r.stdout ?? Buffer.alloc(0)).toString("utf8"),
    err: (r.stderr ?? Buffer.alloc(0)).toString("utf8"),
  };
}

function jsonOf(r: ReturnType<typeof run>, label: string): any | null {
  try { return JSON.parse(r.out); }
  catch {
    fail++;
    console.error(`FAIL: ${label}: invalid JSON rc=${r.rc} out=${r.out.slice(0, 160)} err=${r.err.slice(0, 120)}`);
    return null;
  }
}

function isValidUtf8(buf: Buffer): boolean {
  const dec = new TextDecoder("utf-8", { fatal: true });
  try { return !dec.decode(buf).includes("\uFFFD"); } catch { return false; }
}

function makeTar(entries: Array<[string, Buffer]>): Buffer {
  const chunks: Buffer[] = [];
  for (const [name, body] of entries) {
    const hdr = Buffer.alloc(512, 0);
    hdr.write(name, 0, "utf8");
    hdr.write("0000644\0", 100, "ascii");
    hdr.write("0000000\0", 108, "ascii");
    hdr.write("0000000\0", 116, "ascii");
    hdr.write(body.length.toString(8).padStart(11, "0") + "\0", 124, "ascii");
    hdr.write("00000000000\0", 136, "ascii");
    hdr.fill(0x20, 148, 156);
    hdr[156] = 0x30;
    hdr.write("ustar\0", 257, "ascii");
    hdr.write("00", 263, "ascii");
    let sum = 0;
    for (let i = 0; i < 512; i++) sum += hdr[i];
    hdr.write(sum.toString(8).padStart(6, "0") + "\0 ", 148, "ascii");
    chunks.push(hdr, body, Buffer.alloc((512 - (body.length % 512)) % 512, 0));
  }
  chunks.push(Buffer.alloc(1024, 0));
  return Buffer.concat(chunks);
}

// --- Self-contained fixtures ---
const emptyF = join(tmp, "empty.txt"); writeFileSync(emptyF, "");
const logF = join(tmp, "app.log");
writeFileSync(logF, '{"level":"info","level":"error","msg":"dup_last_wins"}\n2026-12-29T00:00:00Z WARN disk=91%\n');
const mdF = join(tmp, "doc.md");
writeFileSync(mdF, "# One\n\n## Two\n\nBody.\n\n```mermaid\nflowchart LR\n  A --> B\n```\n");
const mmdF = join(tmp, "diag.mmd"); writeFileSync(mmdF, "flowchart LR\n  A --> B\n");
const svgF = join(tmp, "icon.svg");
writeFileSync(svgF, '<svg xmlns="http://www.w3.org/2000/svg" width="32" height="32"><rect width="32" height="32" fill="#224488"/></svg>\n');
const svgPartF = join(tmp, "part.svg");
writeFileSync(svgPartF, '<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16"><rect width="16" height="16" fill="#000"/><text x="1" y="8">x</text></svg>\n');
const pngA = join(tmp, "a.png"); const pngB = join(tmp, "b.png");
run("bimg", ["convert", svgF, "-o", pngA, "-w", "32"]);
run("bimg", ["convert", svgF, "-o", pngB, "-w", "32"]);
const xmlF = join(tmp, "data.xml"); writeFileSync(xmlF, '<root><item k="1">hello</item><item k="2">world</item></root>\n');
const ymlF = join(tmp, "app.yml");
let ymlBig = "services:\n";
for (let i = 0; i < 25; i++) ymlBig += `  svc_${i}:\n    image: alpine:${i}\n    ports:\n      - "${8000 + i}:80"\n`;
writeFileSync(ymlF, ymlBig);
const envDupF = join(tmp, "dup.env");
let envBig = "DUP_KEY=first\nDUP_KEY=second\n";
for (let i = 0; i < 25; i++) envBig += `KEY_${i}=val_${i}\n`;
writeFileSync(envDupF, envBig);

// Minimal GGUF v3 (64B)
const ggufF = join(tmp, "m.gguf");
const ggufBuf = Buffer.alloc(64, 0); ggufBuf.write("GGUF", 0); ggufBuf.writeUInt32LE(3, 4);
writeFileSync(ggufF, ggufBuf);

// Minimal PDF & USTAR tar
const pdfF = join(tmp, "doc.pdf");
{
  const p0 = "%PDF-1.4\n", p1 = "1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj\n",
    p2 = "2 0 obj<</Type/Pages/Count 1/Kids[3 0 R]>>endobj\n",
    p3 = "3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 100 100]>>endobj\n",
    body = p0 + p1 + p2 + p3, pad = (n: number) => String(n).padStart(10, "0");
  writeFileSync(pdfF, body + `xref\n0 4\n0000000000 65535 f \n${pad(p0.length)} 00000 n \n${pad(p0.length + p1.length)} 00000 n \n${pad(p0.length + p1.length + p2.length)} 00000 n \ntrailer<</Size 4/Root 1 0 R>>\nstartxref\n${body.length}\n%%EOF\n`);
}
const tarF = join(tmp, "pack.tar");
const tarBuf = makeTar([
  ["hello.txt", Buffer.from("alpha-beta-gamma-delta\n")],
  ["sub/utf8.txt", Buffer.from("café_日本語_🚀\n")],
  ["b.bin", Buffer.from([0, 255, 1, 65])],
]);
writeFileSync(tarF, tarBuf);

// SQLite DBs for LIKE, sqliteX/sqliteData visibility vs sqlite_sequence, duplicate cols, snap/diff
const dbA = join(tmp, "a.db"); const dbB = join(tmp, "b.db");
{
  const db = new Database(dbA);
  db.exec(`CREATE TABLE sqliteX (id INTEGER PRIMARY KEY AUTOINCREMENT, tag TEXT);
    CREATE TABLE sqliteData (id INTEGER PRIMARY KEY, x INT);
    INSERT INTO sqliteX (tag) VALUES ('a_b'), ('axb'), ('a%b');
    INSERT INTO sqliteData (id, x) VALUES (1, 10), (2, 20), (3, 30);`);
  db.close();
  const db2 = new Database(dbB);
  db2.exec(`CREATE TABLE sqliteX (id INTEGER PRIMARY KEY AUTOINCREMENT, tag TEXT);
    INSERT INTO sqliteX (tag) VALUES ('a_b');`);
  db2.close();
}

// Parquet builder (Thrift Compact): data=[10, 20], footer claims [0, 99] with exactFlags on/off
function makeParquet(exactFlags: boolean): Buffer {
  const bufs: number[] = [];
  const pushStr = (s: string) => { const b = Buffer.from(s, "utf8"); bufs.push(...b); };
  const uv = (v: number) => { while (v >= 0x80) { bufs.push((v & 0x7f) | 0x80); v >>>= 7; } bufs.push(v); };
  const zz = (n: number) => n >= 0 ? n * 2 : -n * 2 - 1;
  const fids: number[] = [];
  const fh = (fid: number, wt: number) => {
    const d = fid - fids[fids.length - 1]; fids[fids.length - 1] = fid;
    if (d > 0 && d <= 15) bufs.push((d << 4) | wt); else { bufs.push(wt); uv(zz(fid)); }
  };
  const stop = () => { bufs.push(0); fids.pop(); };
  const i32le = (n: number) => { const b = Buffer.alloc(4); b.writeInt32LE(n, 0); return [...b]; };
  pushStr("PAR1");
  const dataOff = bufs.length;
  fids.push(0); fh(1, 5); uv(0); fh(2, 5); uv(zz(8)); fh(3, 5); uv(zz(8)); fh(5, 12);
  fids.push(0); fh(1, 5); uv(zz(2)); fh(2, 5); uv(0); fh(3, 5); uv(zz(3)); fh(4, 5); uv(zz(3)); stop(); stop();
  bufs.push(...i32le(10), ...i32le(20));
  const compSz = bufs.length - dataOff;
  const fStart = bufs.length;
  fids.push(0);
  fh(1, 5); uv(zz(2));
  fh(2, 9); bufs.push((2 << 4) | 12);
  fids.push(0); fh(4, 8); uv(4); pushStr("root"); fh(5, 5); uv(zz(1)); stop();
  fids.push(0); fh(1, 5); uv(zz(1)); fh(3, 5); uv(0); fh(4, 8); uv(3); pushStr("val"); stop();
  fh(3, 6); uv(zz(2));
  fh(4, 9); bufs.push((1 << 4) | 12);
  fids.push(0); fh(1, 9); bufs.push((1 << 4) | 12);
  fids.push(0); fh(2, 6); uv(zz(dataOff)); fh(3, 12);
  fids.push(0); fh(1, 5); uv(zz(1)); fh(2, 9); bufs.push((1 << 4) | 5); uv(0);
  fh(3, 9); bufs.push((1 << 4) | 8); uv(3); pushStr("val"); fh(4, 5); uv(0);
  fh(5, 6); uv(zz(2)); fh(6, 6); uv(zz(compSz)); fh(7, 6); uv(zz(compSz)); fh(9, 6); uv(zz(dataOff));
  fh(12, 12); fids.push(0); fh(3, 6); uv(0);
  fh(5, 8); uv(4); bufs.push(...i32le(99));
  fh(6, 8); uv(4); bufs.push(...i32le(0));
  if (exactFlags) { fh(7, 1); fh(8, 1); }
  stop(); stop(); stop();
  fh(2, 6); uv(zz(compSz)); fh(3, 6); uv(zz(2)); fh(6, 6); uv(zz(compSz)); stop();
  fh(7, 9); bufs.push((1 << 4) | 12); bufs.push(0x1c, 0, 0);
  stop();
  const flen = bufs.length - fStart;
  bufs.push(...i32le(flen)); pushStr("PAR1");
  return Buffer.from(bufs);
}
const parqExact = join(tmp, "exact.parquet"); writeFileSync(parqExact, makeParquet(true));
const parqInexact = join(tmp, "inexact.parquet"); writeFileSync(parqInexact, makeParquet(false));

// Git repo fixture (with subdir, 2 commits, zero email TLD)
const gitRepo = join(tmp, "repo");
mkdirSync(join(gitRepo, "sub"), { recursive: true });
const git = (a: string[]) => spawnSync("git", ["-C", gitRepo, ...a], { encoding: "utf8" });
git(["init", "-q", "-b", "main"]);
git(["config", "user.email", "ci@localhost"]); git(["config", "user.name", "t"]);
writeFileSync(join(gitRepo, "sub", "code.rs"), "fn f() -> i32 { 1 }\n");
writeFileSync(join(gitRepo, "extra.txt"), "one\n");
git(["add", "sub/code.rs", "extra.txt"]); git(["commit", "-q", "-m", "c1"]);
writeFileSync(join(gitRepo, "sub", "code.rs"), "fn f() -> i32 { 2 }\n");
writeFileSync(join(gitRepo, "extra.txt"), "one\ntwo\n");
git(["add", "sub/code.rs", "extra.txt"]); git(["commit", "-q", "-m", "c2"]);

// 1. Missing files (all 20 file/path-taking tools) + bgit -C fail-closed
const missing = join(tmp, "no_such_file_99182");
const fileCalls: Array<[string, string[]]> = [
  ["barc", ["inspect", missing]], ["bbin", ["inspect", missing]], ["bdeps", ["summary", missing]],
  ["bdiff", ["stat", missing, missing]], ["bdoc", ["toc", missing]], ["benv", ["check", missing]],
  ["bgguf", ["info", missing]], ["bgit", ["snap", missing]], ["bimg", ["info", missing]],
  ["bjsonl", ["schema", missing]], ["blog", ["triage", missing]], ["bmap", [missing]],
  ["bmermaid", ["check", missing]], ["bparq", ["info", missing]], ["bpdf", ["info", missing]],
  ["bpoly", ["scan", missing]], ["bsql", ["info", missing]], ["bwatch", ["--timeout", "100", missing]],
  ["bxml", ["stats", missing]], ["byq", ["check", missing]],
];
for (const [t, a] of fileCalls) {
  const r = run(t, [...a, "--json"]);
  const j = jsonOf(r, `missing_${t}`);
  check(r.rc !== 0 && r.err === "" && j?.ok === false && j?.code === "io_not_found" && j?.path === missing,
    `missing_${t}`, `rc=${r.rc} err=${r.err} out=${r.out}`);
}
{
  const r1 = run("bgit", ["-C", join(gitRepo, "inexistent"), "snap", "--json"]);
  const j1 = jsonOf(r1, "bgit_C_inexistent");
  check(r1.rc === 1 && j1?.ok === false && j1?.code === "io_not_found" && j1?.branch === undefined, "bgit_C_inexistent", r1.out);
  const r2 = run("bgit", ["-C", join(gitRepo, "sub/code.rs"), "status", "--json"]);
  check(r2.rc === 1 && jsonOf(r2, "bgit_C_file")?.code === "io_not_dir", "bgit_C_file", r2.out);
  const r3 = run("bgit", ["-C", join(gitRepo, "sub"), "snap", "--json"]);
  check(r3.rc === 0 && jsonOf(r3, "bgit_C_sub")?.branch === "main", "bgit_C_sub", r3.out);
  const r4 = run("bgit", ["status", join(gitRepo, "inexistent"), "--json"]);
  check(r4.rc === 1 && jsonOf(r4, "bgit_pos_inexistent")?.code === "io_not_found", "bgit_pos_inexistent", r4.out);
  const validLink = join(tmp, "valid_repo_link"); symlinkSync(gitRepo, validLink);
  check(run("bgit", ["-C", validLink, "snap", "--json"]).rc === 0, "bgit_C_valid_symlink", "");
  const brokenLink = join(tmp, "broken_repo_link"); symlinkSync(join(tmp, "missing_target"), brokenLink);
  check(jsonOf(run("bgit", ["-C", brokenLink, "snap", "--json"]), "bgit_C_broken_symlink")?.code === "io_not_found", "bgit_C_broken_symlink", "");
  check(jsonOf(run("bgit", ["-C", join(gitRepo, "inexistent"), "-C", gitRepo, "snap", "--json"]), "bgit_C_chained_fail")?.code === "io_not_found", "bgit_C_chained_fail", "");
  const decoySub = join(gitRepo, "decoy_sub"); mkdirSync(join(decoySub, ".git"), { recursive: true });
  check(run("bgit", ["-C", decoySub, "snap", "--json"]).rc === 0, "bgit_C_decoy_dotgit", "");
  rmSync(decoySub, { recursive: true, force: true });
  const onlyEmpty = join(tmp, "only_empty_git"); mkdirSync(join(onlyEmpty, ".git"), { recursive: true });
  check(jsonOf(run("bgit", ["-C", onlyEmpty, "snap", "--json"]), "bgit_empty_git")?.code === "not_a_repo", "bgit_empty_git", "");
}

// 2. Permission denied (chmod 000; skip only if uid === 0)
const uid = process.getuid ? process.getuid() : 1000;
if (uid !== 0) {
  const npFile = join(tmp, "noperm.dat"); writeFileSync(npFile, "x\n"); chmodSync(npFile, 0o000);
  const npRs = join(tmp, "noperm.rs"); writeFileSync(npRs, "fn f(){}\n"); chmodSync(npRs, 0o000);
  const npDir = join(tmp, "noperm_dir"); mkdirSync(npDir); chmodSync(npDir, 0o000);
  const deniedCalls: Array<[string, string[]]> = [
    ["barc", ["inspect", npFile]], ["bbin", ["inspect", npFile]], ["bdeps", ["summary", npFile]],
    ["bdiff", ["stat", npFile, npFile]], ["bdoc", ["toc", npFile]], ["benv", ["check", npFile]],
    ["bgguf", ["info", npFile]], ["bimg", ["info", npFile]], ["bjsonl", ["schema", npFile]],
    ["blog", ["triage", npFile]], ["bmermaid", ["check", npFile]], ["bparq", ["info", npFile]],
    ["bpdf", ["info", npFile]], ["bxml", ["stats", npFile]], ["byq", ["check", npFile]],
  ];
  for (const [t, a] of deniedCalls) {
    const r = run(t, [...a, "--json"]);
    const j = jsonOf(r, `denied_${t}`);
    check(r.rc !== 0 && r.err === "" && j?.ok === false && j?.code === "io_denied", `denied_${t}`, r.out);
  }
  const rg = run("bgit", ["-C", npDir, "snap", "--json"]);
  check(rg.rc !== 0 && jsonOf(rg, "denied_bgit")?.code === "io_denied", "denied_bgit", rg.out);
  const rs = run("bsql", ["info", npFile, "--json"]);
  check(rs.rc !== 0 && jsonOf(rs, "denied_bsql")?.code === "io_denied", "denied_bsql", rs.out);
  const rm = run("bmap", [npRs, "--json"]);
  const jm = jsonOf(rm, "denied_bmap");
  check(rm.rc !== 0 && rm.err === "" && jm?.ok === false && jm?.code === "io_denied", "denied_bmap", `rc=${rm.rc} out=${rm.out}`);
  chmodSync(npFile, 0o644); chmodSync(npRs, 0o644); chmodSync(npDir, 0o755);
}

// 3. Unicode filenames and multi-byte UTF-8 payloads + mid-char --max-bytes split
{
  const uLog = join(tmp, "café_日本語_🚀.log");
  writeFileSync(uLog, "2026-12-29T00:00:00Z ERROR msg=café_日本語_🚀_αβγδ\n2026-12-29T00:00:01Z WARN item=ééé日🚀\n");
  const uMd = join(tmp, "café_日本語_🚀.md");
  writeFileSync(uMd, "# Café 日本語 🚀\n\nBody text ééé日🚀.\n");
  const rLog = run("blog", [uLog, "--json"]);
  check(rLog.rc === 0 && isValidUtf8(rLog.outBuf) && jsonOf(rLog, "utf8_blog")?.summary?.errors === 1, "utf8_blog", rLog.out);
  for (const b of [17, 25, 39]) {
    const rt = run("bdoc", ["toc", uMd, "--max-bytes", String(b)]);
    check(rt.rc === 0 && rt.outBuf.length <= b && isValidUtf8(rt.outBuf), `utf8_split_bdoc_${b}`, `len=${rt.outBuf.length}`);
    const rl = run("blog", ["strip", uLog, "--max-bytes", String(b)]);
    check(rl.rc === 0 && rl.outBuf.length <= b && isValidUtf8(rl.outBuf), `utf8_split_blog_${b}`, `len=${rl.outBuf.length}`);
  }
  const rJ = run("bdoc", ["toc", uMd, "--max-bytes", "35", "--json"]);
  check((rJ.rc === 0 && isValidUtf8(rJ.outBuf) && jsonOf(rJ, "utf8_json_doc") !== null) || (rJ.rc === 2 && jsonOf(rJ, "utf8_json_doc_lim")?.code === "io_limit"), "utf8_json_maxbytes", rJ.out);
}

// 4. Empty inputs / 0-result queries -> rc=0, valid JSON
{
  const eDir = join(tmp, "empty_dir"); mkdirSync(eDir);
  const empties: Array<[string, string[]]> = [
    ["blog", ["triage", emptyF, "--json"]], ["bdoc", ["toc", emptyF, "--json"]],
    ["byq", ["check", emptyF, "--json"]], ["benv", ["check", emptyF, "--json"]],
    ["bdiff", ["check", emptyF, emptyF, "--json"]], ["bmap", [eDir, "--json"]],
    ["bsql", ["query", dbA, "SELECT * FROM sqliteData WHERE id = -999", "--json"]],
    ["bpdf", ["grep", "NONEXISTENT_XYZ", pdfF, "--json"]],
    ["bmap", [mdF, "--focus", "NONEXISTENT_XYZ_SYM", "--json"]],
    ["byq", ["services", ymlF, "--port", "65534", "--json"]],
    ["bxml", ["query", "root/nope", xmlF, "--json"]],
    ["bparq", ["sum", parqInexact, "--col", "val", "--where", "val=999999", "--json"]],
  ];
  for (const [t, a] of empties) {
    const r = run(t, a);
    check(r.rc === 0 && jsonOf(r, `empty_${t}_${a[0]}`) !== null, `empty_${t}_${a[0]}`, `rc=${r.rc} out=${r.out}`);
  }
}

// 5. Truncation (--lines, --max-bytes, --top, benv/byq defaults, barc cat --max-bytes, io_limit rc=2)
{
  const rbEnv = run("benv", ["check", envDupF, "--json"]);
  const jbEnv = jsonOf(rbEnv, "benv_default_cap");
  check(jbEnv?.truncated === true && jbEnv?.files?.[0]?.entries?.length === 20, "benv_default_cap", rbEnv.out);
  const rByq = run("byq", ["services", ymlF, "--json"]);
  const jByq = jsonOf(rByq, "byq_default_cap");
  check(rByq.rc === 0 && jByq?.truncated === true && jByq?.complete === false && jByq?.services?.length === 20, "byq_default_cap", rByq.out);
  const rDocLines = run("bdoc", ["toc", mdF, "--lines", "1", "--json"]);
  check(rDocLines.rc === 0 && jsonOf(rDocLines, "bdoc_lines")?.truncated === true, "bdoc_lines", rDocLines.out);
  const rBarc = run("barc", ["cat", tarF, "hello.txt", "--max-bytes", "5", "--json"]);
  const jBarc = jsonOf(rBarc, "barc_cat_trunc");
  check(rBarc.rc === 0 && jBarc?.truncated === true && jBarc?.shown_bytes === 5 && jBarc?.content === "alpha", "barc_cat_trunc", rBarc.out);
  const rXmlLim = run("bxml", ["json", xmlF, "--max-bytes", "10", "--json"]);
  check(rXmlLim.rc === 2 && jsonOf(rXmlLim, "bxml_io_limit")?.code === "io_limit", "bxml_io_limit", rXmlLim.out);
  const rYqLim = run("byq", ["json", ymlF, "--max-bytes", "10", "--json"]);
  check(rYqLim.rc === 2 && jsonOf(rYqLim, "byq_io_limit")?.code === "io_limit", "byq_io_limit", rYqLim.out);
}

// 6. /proc/version and /proc/uptime (st.len == 0 pseudo-files)
{
  const rDiff = run("bdiff", ["stat", "/proc/version", "/proc/uptime", "--json"]);
  const jDiff = jsonOf(rDiff, "proc_bdiff");
  check(rDiff.rc === 0 && jDiff?.old_bytes > 0 && jDiff?.new_bytes > 0, "proc_bdiff", rDiff.out);
  const rMap = run("bmap", ["--lang", "markdown", "/proc/version", "--json"]);
  check(rMap.rc === 0 && jsonOf(rMap, "proc_bmap")?.totals?.lines >= 1, "proc_bmap", rMap.out);
  check(run("bdoc", ["toc", "/proc/version", "--json"]).rc === 0, "proc_bdoc", "");
  check(jsonOf(run("blog", ["triage", "/proc/version", "--json"]), "proc_blog")?.summary?.lines >= 1, "proc_blog", "");
  check(jsonOf(run("byq", ["check", "/proc/version", "--json"]), "proc_byq")?.documents === 1, "proc_byq", "");
  check(jsonOf(run("bxml", ["stats", "/proc/version", "--json"]), "proc_bxml")?.code === "parse_error", "proc_bxml", "");
  check(jsonOf(run("benv", ["check", "/proc/version", "--json"]), "proc_benv")?.files?.[0]?.ok === false, "proc_benv", "");
}

// 7. SQL LIKE (%, _, ESCAPE) and sqliteX/sqliteData visibility vs sqlite_sequence
{
  const rq1 = run("bsql", ["query", dbA, "SELECT tag FROM sqliteX WHERE tag LIKE 'a\\_b' ESCAPE '\\'", "--json"]);
  check(rq1.rc === 0 && jsonOf(rq1, "bsql_like_esc")?.row_count === 1, "bsql_like_esc", rq1.out);
  check(jsonOf(run("bsql", ["query", dbA, "SELECT tag FROM sqliteX WHERE tag LIKE 'a_b' ORDER BY tag", "--json"]), "bsql_like_wild")?.row_count === 3, "bsql_like_wild", "");
  check(jsonOf(run("bsql", ["query", dbA, "SELECT tag FROM sqliteX WHERE tag LIKE 'a\\%%' ESCAPE '\\'", "--json"]), "bsql_like_pct")?.row_count === 1, "bsql_like_pct", "");
  const rSnap = run("bsql", ["snap", dbA, "--json"]);
  const tNames = (jsonOf(rSnap, "bsql_snap_sqliteX")?.tables ?? []).map((x: any) => x.name);
  check(rSnap.rc === 0 && tNames.includes("sqliteX") && tNames.includes("sqliteData") && !tNames.includes("sqlite_sequence"), "bsql_snap_sqliteX", rSnap.out);
  const rDiff = run("bsql", ["diff", dbA, dbB, "--json"]);
  check(rDiff.rc === 1 && (jsonOf(rDiff, "bsql_diff_sqliteX")?.tables_removed ?? []).includes("sqliteData"), "bsql_diff_sqliteX", rDiff.out);
}

// 8. Duplicate JSON keys / duplicate columns / duplicate env keys
{
  check(jsonOf(run("blog", ["triage", logF, "--json"]), "dup_blog")?.summary?.errors === 1, "dup_blog", "");
  const row = jsonOf(run("bsql", ["query", dbA, "SELECT 1 AS x, 2 AS x, 3 AS x_2", "--json"]), "dup_bsql")?.rows?.[0];
  check(row?.x === 1 && row?.x_3 === 2 && row?.x_2 === 3, "dup_bsql", "");
  const rEnv = run("benv", ["check", envDupF, "--json"]);
  check(rEnv.rc === 1 && jsonOf(rEnv, "dup_benv")?.files?.[0]?.duplicate_count === 1, "dup_benv", rEnv.out);
}

// 9. Thrift .Some(true) footer-stats fast-path vs inexact fallback in bparq
{
  const jEx = jsonOf(run("bparq", ["stats", parqExact, "--col", "val", "--json"]), "bparq_exact_fastpath");
  check(jEx?.min === "0" && jEx?.max === "99", "bparq_exact_fastpath", JSON.stringify(jEx));
  const jIn = jsonOf(run("bparq", ["stats", parqInexact, "--col", "val", "--json"]), "bparq_inexact_fallback");
  check(jIn?.min === "10" && jIn?.max === "20", "bparq_inexact_fallback", JSON.stringify(jIn));
}

// 10. --version, -V, --version --json, --quiet (verified trigger + suppression), aliases, & QA tools
const allTools = [
  "barc", "bbin", "bdeps", "bdiff", "bdoc", "benv", "bgguf", "bgit", "bimg",
  "bjsonl", "blog", "bmap", "bmcp", "bmermaid", "bparq", "bpdf", "bpoly", "bpty",
  "bslot", "bsql", "bwatch", "bxml", "byq", "busyblood",
];
for (const t of allTools) {
  const rv = run(t, ["--version"]);
  const rV = run(t, ["-V"]);
  const rj = run(t, ["--version", "--json"]);
  const rj2 = run(t, ["--json", "--version"]);
  const jv = jsonOf(rj, `ver_json_${t}`);
  check(rv.rc === 0 && rv.out.startsWith(`${t} ${expectedVersion} `) && rV.rc === 0 && rV.out === rv.out, `ver_text_${t}`, rv.out);
  check(rj.rc === 0 && rj2.rc === 0 && rj2.out === rj.out && jv?.name === t && jv?.version === expectedVersion && jv?.blood === "0.0.30" && jv?.impl === "blood" && (jv?.arch === "x86_64" || jv?.arch === "aarch64" || jv?.arch === "unknown"), `ver_json_${t}`, rj.out);
  check(run(t, ["--version=foo", "--json"]).rc === 2 && run(t, ["--version", "--json=bad"]).rc === 2 && run(t, ["--max-bytes=abc", "--json"]).rc === 2, `flag_err_${t}`, "");
}
{
  // bmap --quiet: create 2+ source files so --max-files 1 ACTUALLY triggers warning without --quiet
  const qDir = join(tmp, "quiet_bmap_src"); mkdirSync(qDir);
  writeFileSync(join(qDir, "a.rs"), "pub fn a() {}\n");
  writeFileSync(join(qDir, "b.rs"), "pub fn b() {}\n");
  const rWarn = run("bmap", [qDir, "--max-files", "1"]);
  check(rWarn.rc === 0 && rWarn.err.includes("warning:"), "bmap_warn_triggers", rWarn.err);
  const rqMap = run("bmap", [qDir, "--max-files", "1", "--quiet"]);
  check(rqMap.rc === 0 && rqMap.err === "", "quiet_bmap", rqMap.err);

  const rImgWarn = run("bimg", ["convert", svgPartF, "-o", join(tmp, "pw.png"), "--allow-partial-svg"]);
  check(rImgWarn.rc === 0 && rImgWarn.err.includes("warning:"), "bimg_warn_triggers", rImgWarn.err);
  const rqImg = run("bimg", ["convert", svgPartF, "-o", join(tmp, "p.png"), "--allow-partial-svg", "--quiet"]);
  check(rqImg.rc === 0 && rqImg.err === "", "quiet_bimg", rqImg.err);
  const j20 = join(tmp, "q20.jpg"); const j95 = join(tmp, "q95.jpg");
  run("bimg", ["convert", pngA, "-o", j20, "-q", "20"]);
  run("bimg", ["convert", pngA, "-o", j95, "-q", "95"]);
  check(statSync(j20).size < statSync(j95).size, "bimg_q_quality", `${statSync(j20).size} vs ${statSync(j95).size}`);
}
const aliases: Array<[string, string, string]> = [
  ["bsql", "inspect", dbA], ["bpdf", "inspect", pdfF], ["bparq", "inspect", parqInexact],
  ["bimg", "inspect", pngA], ["bgguf", "inspect", ggufF], ["bbin", "info", join(binDir, "busyblood")],
  ["barc", "info", tarF], ["bjsonl", "info", emptyF], ["bjsonl", "inspect", emptyF],
];
for (const [t, sub, target] of aliases) {
  const r = run(t, [sub, target, "--json"]);
  check(r.rc === 0 && jsonOf(r, `alias_${t}_${sub}`) !== null, `alias_${t}_${sub}`, r.out);
}

const ctx: ConformanceCtx = {
  binDir, tmp, emptyF, mdF, mmdF, svgPartF, pngA, pngB, ymlF, envDupF, tarF, tarBuf, dbA, gitRepo,
  check, run, jsonOf, isValidUtf8, makeTar,
};
runAstraR1Regressions(ctx);

if (fail > 0) {
  console.error(`conformance summary: FAIL (${fail} failure(s))`);
  process.exit(1);
}
console.log(`Conformance suite summary: PASS=${pass} FAIL=0`);
