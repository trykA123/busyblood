import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { makeRes, q, runSh, withTempDir, type WorkflowCase } from "./scorecard-cases.ts";

function ensureV020Fixtures(corpusDir: string): {
  transcriptPath: string;
  cargoLockPath: string;
  watchDir: string;
} {
  const transcriptPath = join(corpusDir, "sample-transcript.jsonl");
  if (!existsSync(transcriptPath)) {
    const lines: string[] = [];
    for (let i = 0; i < 400; i++) {
      if (i % 4 === 0) {
        lines.push(JSON.stringify({ tool: "run_command", CommandLine: `blog app-${i}.log --top 20 --json && bmap src/ --stats` }));
      } else if (i % 4 === 1) {
        lines.push(JSON.stringify({
          message: { content: [{ type: "tool_use", name: "Bash", input: { command: `bjsonl audit trace-${i}.jsonl --json` } }] },
        }));
      } else if (i % 4 === 2) {
        lines.push(JSON.stringify({
          type: "function_call",
          name: "shell_command",
          arguments: JSON.stringify({ command: `cat raw-${i}.log | grep ERROR` }),
        }));
      } else {
        lines.push(JSON.stringify({ tool: "run_command", CommandLine: `bdeps summary Cargo.lock --json` }));
      }
    }
    lines.push("{malformed_line_for_resilience");
    writeFileSync(transcriptPath, lines.join("\n") + "\n");
  }

  const cargoLockPath = join(corpusDir, "sample-Cargo.lock");
  if (!existsSync(cargoLockPath)) {
    const blocks: string[] = ["version = 3\n"];
    blocks.push('[[package]]\nname = "app"\nversion = "1.0.0"\ndependencies = ["layer_0", "shared 1.0.0"]\n');
    for (let i = 0; i < 60; i++) {
      const next = i < 59 ? `["layer_${i + 1}"]` : '["leaf_core"]';
      blocks.push(`[[package]]\nname = "layer_${i}"\nversion = "0.1.${i}"\ndependencies = ${next}\n`);
    }
    blocks.push('[[package]]\nname = "leaf_core"\nversion = "2.4.0"\ndependencies = ["shared 2.0.0"]\n');
    blocks.push('[[package]]\nname = "shared"\nversion = "1.0.0"\n');
    blocks.push('[[package]]\nname = "shared"\nversion = "2.0.0"\n');
    writeFileSync(cargoLockPath, blocks.join("\n"));
  }

  const watchDir = join(corpusDir, "bwatch-sc-dir");
  if (!existsSync(watchDir)) {
    mkdirSync(watchDir, { recursive: true });
  }
  return { transcriptPath, cargoLockPath, watchDir };
}

export function buildScorecardCasesV020(binDir: string, corpusDir: string): WorkflowCase[] {
  const bin = (t: string) => q(join(binDir, t));
  const { transcriptPath, cargoLockPath, watchDir } = ensureV020Fixtures(corpusDir);

  return [
    {
      id: "bjsonl_audit",
      tool: "bjsonl",
      category: "core",
      question: "Audit 401-line agent transcript JSONL for busyblood vs fallback adoption",
      rawLabel: "cat sample-transcript.jsonl",
      rawCmd: `cat ${q(transcriptPath)}`,
      strongLabel: "grep -E 'blog|bmap|cat|grep' sample-transcript.jsonl | wc -l",
      strongCmd: `grep -oE '\\b(blog|bmap|bjsonl|bdeps|cat|grep)\\b' ${q(transcriptPath)} | sort | uniq -c`,
      bloodLabel: "bjsonl audit --json",
      bloodCmd: `${bin("bjsonl")} audit ${q(transcriptPath)} --json`,
      verifyRecall: (out) => {
        const j = JSON.parse(out);
        const checks = [
          j.ok === true && j.lines_total === 401 && j.valid_lines === 400 && j.malformed_lines === 1,
          j.busyblood_total === 400 && j.fallback_total === 200,
          Array.isArray(j.top_tools) && j.top_tools.length >= 4 && Array.isArray(j.top_fallbacks) && j.top_fallbacks.length === 2,
        ];
        return makeRes(checks.filter(Boolean).length, checks.length, "400 busyblood + 200 fallback + 1 malformed recalled");
      },
      verifyPrecision: (_out, bdir) =>
        withTempDir((d) => {
          const bad = join(d, "bad.jsonl");
          writeFileSync(bad, '{"ok":1}\n{not_json\n');
          const r = runSh(`${q(join(bdir, "bjsonl"))} audit ${q(bad)} --strict --json`);
          const j = r.stdout ? JSON.parse(r.stdout) : null;
          return makeRes(r.rc === 1 && j?.code === "parse_error" && j?.line === 2 ? 1 : 0, 1, "--strict rejects malformed line 2 cleanly");
        }),
    },
    {
      id: "bpty_run",
      tool: "bpty",
      category: "core",
      question: "Run interactive PTY command with ANSI sanitization, --send, and --wait",
      rawLabel: "sh -c interactive printf + read (raw ANSI)",
      rawCmd: `printf 'ready\\n' | /bin/sh -c "printf '\\033[1;32mhi\\033[0m\\n'; read x; printf '\\033[31mgot:%s\\033[0m\\n' \\"\\$x\\""`,
      strongLabel: "python3 -c pty capture + regex strip",
      strongCmd: `python3 -c "import pty,os,re; pid,fd=pty.fork(); os.execvp('/bin/sh',['/bin/sh','-c','printf \\'\\\\033[31mgot:ok\\\\033[0m\\\\n\\'']) if pid==0 else None; out=b'';\nwhile True:\n try:\n  c=os.read(fd,4096)\n  if not c: break\n  out+=c\n except OSError: break\nos.waitpid(pid,0); print(re.sub(r'\\x1b\\[[0-9;]*m','',out.decode()))"`,
      bloodLabel: "bpty run --send --wait --json",
      bloodCmd: `${bin("bpty")} run --timeout 3000 --send "ok\\n" --wait "got:ok" --json -- /bin/sh -c "printf '\\033[1;32mhi\\033[0m\\n'; read x; printf '\\033[31mgot:%s\\033[0m\\n' \\"\\$x\\""`,
      verifyRecall: (out) => {
        const j = JSON.parse(out);
        const rows: string[] = Array.isArray(j.rows_text) ? j.rows_text : [];
        const checks = [
          j.ok === true && j.timed_out === false,
          rows.some((r) => r.includes("got:ok")),
          !out.includes("\x1b") && !out.includes("\\u001b"),
        ];
        return makeRes(checks.filter(Boolean).length, checks.length, "Interactive --send/--wait + VT500 ANSI strip verified");
      },
      verifyPrecision: (_out, bdir) =>
        withTempDir((d) => {
          const pidFile = join(d, "child.pid");
          const r = runSh(
            `${q(join(bdir, "bpty"))} run --timeout 150 --json -- /bin/sh -c ${q(`echo $$ > ${q(pidFile)}; exec sleep 5`)}`,
          );
          const j = r.stdout ? JSON.parse(r.stdout) : null;
          let pid = 0;
          let childDead = false;
          if (existsSync(pidFile)) {
            pid = Number(readFileSync(pidFile, "utf8").trim());
            if (Number.isInteger(pid) && pid > 1) {
              try {
                process.kill(pid, 0);
                childDead = false;
              } catch (e: any) {
                childDead = e?.code === "ESRCH";
              }
            }
          }
          const ok = r.rc === 124 && j?.timed_out === true && j?.ok === false && pid > 1 && childDead;
          return makeRes(ok ? 1 : 0, 1, "Timeout exits 124 and kills child (ESRCH verified, 0 orphans)");
        }),
    },
    {
      id: "bdeps_why",
      tool: "bdeps",
      category: "core",
      question: "Compute shortest dependency chain and duplicates across 64-package Cargo.lock",
      rawLabel: "cat sample-Cargo.lock",
      rawCmd: `cat ${q(cargoLockPath)}`,
      strongLabel: "python3 -c tomllib BFS why-chain",
      strongCmd: `python3 -c "import tomllib,collections,sys; d=tomllib.load(open(sys.argv[1],'rb')); g={p['name']:[x.split()[0] for x in p.get('dependencies',[])] for p in d['package']}; q=collections.deque([['app']]); seen={'app'}\nwhile q:\n p=q.popleft()\n if p[-1]=='leaf_core': print(' -> '.join(p)); break\n for n in g.get(p[-1],[]):\n  if n not in seen: seen.add(n); q.append(p+[n])" ${q(cargoLockPath)}`,
      bloodLabel: "bdeps why Cargo.lock app leaf_core --json",
      bloodCmd: `${bin("bdeps")} why ${q(cargoLockPath)} app leaf_core --json`,
      verifyRecall: (out, bdir) => {
        const j = JSON.parse(out);
        const dr = runSh(`${q(join(bdir, "bdeps"))} dups ${q(cargoLockPath)} --json`);
        const dj = dr.rc === 0 ? JSON.parse(dr.stdout) : null;
        const checks = [
          j.ok === true && j.found === true && j.hops === 61 && j.path?.[0] === "app@1.0.0" && j.path?.[61] === "leaf_core@2.4.0",
          dj?.duplicate_packages === 1 && dj?.duplicates?.[0]?.name === "shared",
        ];
        return makeRes(checks.filter(Boolean).length, checks.length, "61-hop shortest path + SemVer dup recalled");
      },
      verifyPrecision: (_out, bdir) =>
        withTempDir((d) => {
          const bad = join(d, "bad.lock");
          writeFileSync(bad, "not valid toml [[[");
          const r = runSh(`${q(join(bdir, "bdeps"))} summary ${q(bad)} --format cargo --json`);
          const j = r.stdout ? JSON.parse(r.stdout) : null;
          return makeRes(r.rc === 1 && j?.code === "parse_error" ? 1 : 0, 1, "Malformed Cargo.lock rejected with parse_error");
        }),
    },
    {
      id: "bwatch_once",
      tool: "bwatch",
      category: "core",
      question: "Wait for one coalesced filesystem change via inotify without busy-wait polling",
      rawLabel: "sh mtime polling loop (20ms interval)",
      rawCmd: `(sleep 0.03; printf x >> ${q(join(watchDir, "raw.ev"))}) & prev=$(ls -la --full-time ${q(watchDir)}); n=0; while [ "$n" -lt 100 ]; do cur=$(ls -la --full-time ${q(watchDir)}); if [ "$cur" != "$prev" ]; then printf '%s\\n' "$cur"; break; fi; sleep 0.02; n=$((n+1)); done; wait`,
      strongLabel: "python3 -c os.scandir poll",
      strongCmd: `(sleep 0.03; printf x >> ${q(join(watchDir, "py.ev"))}) & python3 -c "import os,time,sys; d=sys.argv[1]; snap={e.name:(e.stat().st_mtime_ns,e.stat().st_size) for e in os.scandir(d)}\nfor _ in range(100):\n cur={e.name:(e.stat().st_mtime_ns,e.stat().st_size) for e in os.scandir(d)}\n if cur!=snap: print(sorted(k for k in set(cur)|set(snap) if cur.get(k)!=snap.get(k))); break\n time.sleep(0.02)" ${q(watchDir)}; wait`,
      bloodLabel: "bwatch --timeout 2000 --debounce 20 --json",
      bloodCmd: `(sleep 0.03; printf x >> ${q(join(watchDir, "bw.ev"))}) & ${bin("bwatch")} --timeout 2000 --debounce 20 --json ${q(watchDir)}; rc=$?; wait; exit $rc`,
      verifyRecall: (out) => {
        const j = JSON.parse(out);
        const evs: any[] = Array.isArray(j.events) ? j.events : [];
        const checks = [
          j.ok === true && j.timed_out === false && j.overflow === false,
          evs.some((e) => typeof e.path === "string" && e.path.endsWith("/bw.ev")),
        ];
        return makeRes(checks.filter(Boolean).length, checks.length, "Live filesystem change captured cleanly via inotify");
      },
      verifyPrecision: (_out, bdir) =>
        withTempDir((d) => {
          const miss = join(d, "nope");
          const r1 = runSh(`${q(join(bdir, "bwatch"))} --timeout 100 --json ${q(miss)}`);
          const j1 = r1.stdout ? JSON.parse(r1.stdout) : null;
          const r2 = runSh(`${q(join(bdir, "bwatch"))} --timeout 100 --json ${q(d)}`);
          const j2 = r2.stdout ? JSON.parse(r2.stdout) : null;
          return makeRes(
            (r1.rc === 2 && j1?.code === "io_not_found" ? 1 : 0) + (r2.rc === 124 && j2?.timed_out === true ? 1 : 0),
            2,
            "Missing path rc=2 + idle timeout rc=124 verified",
          );
        }),
    },
  ];
}
