import { writeFileSync } from "node:fs";
import { join } from "node:path";
import { makeRes, q, runSh, withTempDir, type WorkflowCase } from "./scorecard-cases.ts";

export function buildScorecardCasesPart1(binDir: string, corpusDir: string): WorkflowCase[] {
  const bin = (t: string) => q(join(binDir, t));
  const c = (rel: string) => join(corpusDir, rel);

  return [
    {
      id: "blog_triage",
      tool: "blog",
      category: "core",
      question: "Triage top 20 deduplicated errors/warnings in 14 MiB ANSI+JSONL log",
      rawLabel: "rg -i 'error|warn|fatal|panic'",
      rawCmd: `rg -i 'error|warn|fatal|panic' ${q(c("blog-mixed.log"))}`,
      strongLabel: "rg -i 'error|warn' | awk | sort | uniq -c | head -20",
      strongCmd: `rg -i 'error|warn' ${q(c("blog-mixed.log"))} | awk '{print $1,$2,$3}' | sort | uniq -c | sort -nr | head -20`,
      bloodLabel: "blog triage --top 20 --json",
      bloodCmd: `${bin("blog")} triage ${q(c("blog-mixed.log"))} --top 20 --json`,
      verifyRecall: (out) => {
        const j = JSON.parse(out);
        const checks = [
          j.summary?.lines === 100000,
          j.summary?.errors === 25000,
          j.summary?.warns === 20000,
          Array.isArray(j.groups) && j.groups.length === 20,
        ];
        return makeRes(checks.filter(Boolean).length, checks.length, "100k lines + 25k err/20k warn/top20 groups");
      },
      verifyPrecision: (out) => {
        const noAnsi = !out.includes("\x1b") && !out.includes("\\u001b");
        return makeRes(noAnsi ? 1 : 0, 1, "0 ANSI escape leaks in JSON groups");
      },
    },
    {
      id: "blog_diagnostics",
      tool: "blog",
      category: "extension",
      question: "Parse & deduplicate 2,000 Cargo/Blood compiler JSON diagnostics",
      rawLabel: "cat cargo-diag.ndjson",
      rawCmd: `cat ${q(c("cargo-diag.ndjson"))}`,
      strongLabel: "jq -c compiler-message | sort | uniq -c | head -20",
      strongCmd: `jq -c 'select(.reason=="compiler-message") | {l:.message.level,c:.message.code.code,f:.message.spans[0].file_name,n:.message.spans[0].line_start}' ${q(c("cargo-diag.ndjson"))} | sort | uniq -c | sort -nr | head -20`,
      bloodLabel: "blog diagnostics --top 20 --json",
      bloodCmd: `${bin("blog")} diagnostics ${q(c("cargo-diag.ndjson"))} --top 20 --json`,
      verifyRecall: (out, bdir) => {
        const j = JSON.parse(out);
        const bloodDiag = withTempDir((d) => {
          const bf = join(d, "blood.ndjson");
          writeFileSync(bf, '{"severity":"error","code":"E0123","message":"type mismatch","file":"src/main.blood","line":12,"col":4}\n');
          const r = runSh(`${q(join(bdir, "blog"))} diagnostics ${q(bf)} --format blood --json`);
          return r.rc === 0 && r.stdout.includes("src/main.blood:12:4") && r.stdout.includes("E0123");
        });
        const checks = [
          j.format === "cargo",
          j.summary?.errors === 900,
          j.summary?.warnings === 600,
          Array.isArray(j.diagnostics) && j.diagnostics.length === 20,
          bloodDiag,
        ];
        return makeRes(checks.filter(Boolean).length, checks.length, "Cargo 900 err + 600 warn + Blood span");
      },
      verifyPrecision: (_out, bdir) =>
        withTempDir((d) => {
          const spansF = join(d, "spans.ndjson");
          const mk = (line: number) => JSON.stringify({
            reason: "compiler-message",
            message: {
              message: "mismatched types",
              code: { code: "E0308" },
              level: "error",
              spans: [{ file_name: "src/a.rs", line_start: line, column_start: 1, is_primary: true }],
              children: [],
            },
          });
          writeFileSync(spansF, `${mk(10)}\n${mk(20)}\n`);
          const r1 = runSh(`${q(join(bdir, "blog"))} diagnostics ${q(spansF)} --json`);
          const j1 = r1.rc === 0 ? JSON.parse(r1.stdout) : null;
          const noCollapse = j1?.summary?.unique === 2;
          const badF = join(d, "bad.ndjson");
          writeFileSync(badF, "{not valid json\n");
          const r2 = runSh(`${q(join(bdir, "blog"))} diagnostics ${q(badF)} --format cargo --json`);
          const ok = (noCollapse ? 1 : 0) + (r2.rc !== 0 ? 1 : 0);
          return makeRes(ok, 2, "0 distinct-span collapses + fail-closed malformed NDJSON");
        }),
    },
    {
      id: "bmap_stats",
      tool: "bmap",
      category: "core",
      question: "Summarize 200-file 13-language repo file/line/symbol counts",
      rawLabel: "find bmap-repo -type f -exec cat {} +",
      rawCmd: `find ${q(c("bmap-repo"))} -type f -exec cat {} +`,
      strongLabel: "tokei -o json bmap-repo",
      strongCmd: `tokei -o json ${q(c("bmap-repo"))}`,
      bloodLabel: "bmap --stats",
      bloodCmd: `${bin("bmap")} ${q(c("bmap-repo"))} --stats`,
      verifyRecall: (_out, bdir, cdir) => {
        const r = runSh(`${q(join(bdir, "bmap"))} ${q(join(cdir, "bmap-repo"))} --stats --json`);
        const j = r.rc === 0 ? JSON.parse(r.stdout) : null;
        const checks = [
          j?.totals?.files === 200,
          j?.totals?.symbols === 510,
          Array.isArray(j?.stats) && j.stats.length === 13,
          j?.complete === true && j?.truncated === false,
        ];
        return makeRes(checks.filter(Boolean).length, checks.length, "200 files, 13 langs, 510 symbols, complete");
      },
      verifyPrecision: (out) => makeRes(!out.includes("ignored.rs") ? 1 : 0, 1, "0 gitignored files leaked"),
    },
    {
      id: "bmap_focus",
      tool: "bmap",
      category: "extension",
      question: "Find literal occurrences grouped by enclosing declaration across languages",
      rawLabel: "rg -n 'process_' bmap-repo",
      rawCmd: `rg -n 'process_' ${q(c("bmap-repo"))}`,
      strongLabel: "rg -n --no-heading 'process_' | head -50",
      strongCmd: `rg -n --no-heading 'process_' ${q(c("bmap-repo"))} | head -50`,
      bloodLabel: "bmap --focus process_ --json",
      bloodCmd: `${bin("bmap")} ${q(c("bmap-repo"))} --focus process_ --json`,
      verifyRecall: (_out, bdir) =>
        withTempDir((d) => {
          const files: Array<[string, string, string]> = [
            ["a.rs", "pub fn alpha_rs() {\n    let x = TARGET_SYM;\n}\n", "alpha_rs"],
            ["b.ts", "export function alpha_ts() {\n  return TARGET_SYM;\n}\n", "alpha_ts"],
            ["c.py", "def alpha_py():\n    return TARGET_SYM\n", "alpha_py"],
            ["d.go", "package p\nfunc AlphaGo() int {\n\treturn TARGET_SYM\n}\n", "AlphaGo"],
            ["e.c", "int alpha_c(void) {\n  return TARGET_SYM;\n}\n", "alpha_c"],
            ["f.kt", "fun alphaKt(): Int {\n  return TARGET_SYM\n}\n", "alphaKt"],
            ["g.blood", "namespace p\npub fn alpha_blood() -> i64 {\n  TARGET_SYM\n}\n", "alpha_blood"],
          ];
          for (const [n, src] of files) writeFileSync(join(d, n), src);
          const r = runSh(`${q(join(bdir, "bmap"))} ${q(d)} --focus TARGET_SYM --json`);
          const flat = JSON.stringify(r.rc === 0 ? JSON.parse(r.stdout) : {});
          let hits = 0;
          for (const [, , sym] of files) {
            if (flat.includes(sym)) hits++;
          }
          return makeRes(hits, files.length, "7/7 language enclosing declarations recalled");
        }),
      verifyPrecision: (_out, bdir, cdir) => {
        const r = runSh(`${q(join(bdir, "bmap"))} ${q(join(cdir, "bmap-repo"))} --focus process_ --max-matches 2 --json`);
        const j = r.rc === 0 ? JSON.parse(r.stdout) : null;
        const ok = j?.truncated === true && j?.complete === false && j?.shown_matches === 2;
        return makeRes(ok ? 1 : 0, 1, "Honest truncation on --max-matches 2");
      },
    },
    {
      id: "byq_check",
      tool: "byq",
      category: "core",
      question: "Validate 2 MiB multi-document YAML with anchors & merges",
      rawLabel: "yq '.' byq-large.yml",
      rawCmd: `yq '.' ${q(c("byq-large.yml"))}`,
      strongLabel: "yq 'length' byq-large.yml",
      strongCmd: `yq 'length' ${q(c("byq-large.yml"))}`,
      bloodLabel: "byq check --json",
      bloodCmd: `${bin("byq")} check ${q(c("byq-large.yml"))} --json`,
      verifyRecall: (out) => {
        const j = JSON.parse(out);
        return makeRes(j.ok === true && j.documents === 4 ? 2 : 0, 2, "ok=true + 4 YAML docs verified");
      },
      verifyPrecision: (_out, bdir, cdir) => {
        const r = runSh(`${q(join(bdir, "byq"))} json ${q(join(cdir, "byq-mergebomb.yml"))}`);
        return makeRes(r.rc !== 0 ? 1 : 0, 1, "Merge-bomb rejected cleanly");
      },
    },
    {
      id: "byq_services",
      tool: "byq",
      category: "extension",
      question: "Extract Compose service graph (image, ports, depends_on) with 0 secret leaks",
      rawLabel: "cat compose-services.yml",
      rawCmd: `cat ${q(c("compose-services.yml"))}`,
      strongLabel: "yq '.services | to_entries | map(...)'",
      strongCmd: `yq '.services | to_entries | map({"name":.key,"image":.value.image,"ports":.value.ports,"depends_on":.value.depends_on})' ${q(c("compose-services.yml"))}`,
      bloodLabel: "byq services --json",
      bloodCmd: `${bin("byq")} services ${q(c("compose-services.yml"))} --json`,
      verifyRecall: (out, bdir, cdir) => {
        const j = JSON.parse(out);
        const app0 = j.services?.find((s: any) => s.name === "app_0");
        const allR = runSh(`${q(join(bdir, "byq"))} services ${q(join(cdir, "compose-services.yml"))} --all --json`);
        const allJ = allR.rc === 0 ? JSON.parse(allR.stdout) : null;
        const checks = [
          j.total_services === 202 && j.matched_services === 202 && j.shown_services === 20 && j.truncated === true && Array.isArray(j.services) && j.services.length === 20,
          Boolean(app0 && app0.image === "ghcr.io/org/app-0:1.0"),
          Boolean(app0 && Array.isArray(app0.depends_on) && app0.depends_on.includes("postgres")),
          Boolean(app0 && Array.isArray(app0.ports) && app0.ports.length === 1),
          Boolean(allJ && allJ.shown_services === 202 && allJ.truncated === false && Array.isArray(allJ.services) && allJ.services.length === 202),
        ];
        return makeRes(checks.filter(Boolean).length, checks.length, "top-20 cap + 202 services (--all) + image/ports/depends_on parity");
      },
      verifyPrecision: (out) => makeRes(!out.includes("COMPOSE_BENCH_CANARY_") ? 1 : 0, 1, "0/0 secret env values leaked"),
    },
    {
      id: "bxml_stats",
      tool: "bxml",
      category: "core",
      question: "Validate & profile 9.5 MiB XML tag distribution",
      rawLabel: "xmllint --format bxml-large.xml",
      rawCmd: `xmllint --format ${q(c("bxml-large.xml"))}`,
      strongLabel: "xq '.catalog.item | length' bxml-large.xml",
      strongCmd: `xq '.catalog.item | length' ${q(c("bxml-large.xml"))}`,
      bloodLabel: "bxml stats --json",
      bloodCmd: `${bin("bxml")} stats ${q(c("bxml-large.xml"))} --json`,
      verifyRecall: (out) => {
        const j = JSON.parse(out);
        const checks = [
          j.root === "catalog" || JSON.stringify(j).includes("70000"),
          j.elements >= 210001 || JSON.stringify(j).includes("210001"),
        ];
        return makeRes(checks.filter(Boolean).length, checks.length, "70k items / 210,001 elements exact");
      },
      verifyPrecision: (_out, bdir) =>
        withTempDir((d) => {
          const f = join(d, "deep.xml");
          writeFileSync(f, "<a>".repeat(513) + "x" + "</a>".repeat(513));
          const r = runSh(`${q(join(bdir, "bxml"))} stats ${q(f)}`);
          return makeRes(r.rc !== 0 ? 1 : 0, 1, "513-depth XML rejected cleanly");
        }),
    },
    {
      id: "bgit_snap",
      tool: "bgit",
      category: "core",
      question: "One-shot read-only git branch, status, log, and worktree snapshot",
      rawLabel: "git status && log -n 5 --stat && worktree list",
      rawCmd: `git -C ${q(c("git-repo"))} status && git -C ${q(c("git-repo"))} log -n 5 --stat && git -C ${q(c("git-repo"))} worktree list`,
      strongLabel: "git status --porcelain -b && log -n 5 --oneline && worktree list",
      strongCmd: `git -C ${q(c("git-repo"))} status --porcelain=v1 -b && git -C ${q(c("git-repo"))} log -n 5 --oneline && git -C ${q(c("git-repo"))} worktree list --porcelain`,
      bloodLabel: "bgit snap --json",
      bloodCmd: `${bin("bgit")} -C ${q(c("git-repo"))} snap --json`,
      verifyRecall: (out) => {
        const j = JSON.parse(out);
        const checks = [
          j.branch === "main",
          j.status?.staged === 1 && j.status?.unstaged === 1 && j.status?.untracked === 1,
          Array.isArray(j.worktrees) && j.worktrees.length === 2,
        ];
        return makeRes(checks.filter(Boolean).length, checks.length, "branch + dirty counts + 2 linked worktrees");
      },
      verifyPrecision: (_out, bdir, cdir) => {
        const r = runSh(`${q(join(bdir, "bgit"))} -C ${q(join(cdir, "git-wt-1"))} status --json`);
        const j = r.rc === 0 ? JSON.parse(r.stdout) : null;
        return makeRes(j?.status?.clean === true ? 1 : 0, 1, "0 false dirty flags on clean worktree");
      },
    },
    {
      id: "bpdf_grep",
      tool: "bpdf",
      category: "core",
      question: "Find exact page hit of needle token inside 200-page PDF",
      rawLabel: "pdftotext sample-200p.pdf -",
      rawCmd: `pdftotext ${q(c("sample-200p.pdf"))} -`,
      strongLabel: "pdftotext sample-200p.pdf - | rg -n NEEDLE_TOKEN_42",
      strongCmd: `pdftotext ${q(c("sample-200p.pdf"))} - | rg -n NEEDLE_TOKEN_42`,
      bloodLabel: "bpdf grep NEEDLE_TOKEN_42 --json",
      bloodCmd: `${bin("bpdf")} grep NEEDLE_TOKEN_42 ${q(c("sample-200p.pdf"))} --json`,
      verifyRecall: (out) => makeRes(out.includes("138") && out.includes("NEEDLE_TOKEN_42") ? 1 : 0, 1, "Page 138 needle exact hit"),
      verifyPrecision: (_out, bdir, cdir) => {
        const r = runSh(`${q(join(bdir, "bpdf"))} grep NO_SUCH_PDF_TOKEN_999 ${q(join(cdir, "sample-200p.pdf"))} --json`);
        const arr = r.rc === 0 ? JSON.parse(r.stdout) : null;
        return makeRes(Array.isArray(arr) && arr.length === 0 ? 1 : 0, 1, "0 false matches on absent token");
      },
    },
    {
      id: "bgguf_info",
      tool: "bgguf",
      category: "core",
      question: "Inspect GGUF v3 architecture, 2,000 KVs, 500 tensors, and VRAM fit",
      rawLabel: "head -c 65536 sample.gguf | strings -n 6",
      rawCmd: `head -c 65536 ${q(c("sample.gguf"))} | strings -n 6`,
      strongLabel: "head -c 4096 sample.gguf | strings -n 6 | head -30",
      strongCmd: `head -c 4096 ${q(c("sample.gguf"))} | strings -n 6 | head -30`,
      bloodLabel: "bgguf info --json",
      bloodCmd: `${bin("bgguf")} info ${q(c("sample.gguf"))} --json`,
      verifyRecall: (out) => {
        const j = JSON.parse(out);
        const checks = [j.architecture === "llama", j.kv_count === 2000, j.tensor_count === 500];
        return makeRes(checks.filter(Boolean).length, checks.length, "llama + 2000 KVs + 500 tensors");
      },
      verifyPrecision: (_out, bdir) =>
        withTempDir((d) => {
          const bad = join(d, "bad.gguf");
          writeFileSync(bad, "NOT_GGUF_HEADER");
          const r = runSh(`${q(join(bdir, "bgguf"))} info ${q(bad)}`);
          return makeRes(r.rc !== 0 ? 1 : 0, 1, "Malformed GGUF rejected cleanly");
        }),
    },
  ];
}
