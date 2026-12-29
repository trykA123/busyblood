import { spawnSync } from "node:child_process";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { buildScorecardCasesPart1 } from "./scorecard-cases-core.ts";
import { buildScorecardCasesPart2 } from "./scorecard-cases-ext.ts";
import { buildScorecardCasesV020 } from "./scorecard-cases-v020.ts";

export interface EvalResult {
  passed: number;
  total: number;
  pct: number;
  note: string;
}

export interface WorkflowCase {
  id: string;
  tool: string;
  category: "core" | "extension";
  question: string;
  rawLabel: string;
  rawCmd: string;
  rawAllowedExit?: number[];
  strongLabel: string;
  strongCmd: string;
  strongAllowedExit?: number[];
  bloodLabel: string;
  bloodCmd: string;
  verifyRecall: (bloodStdout: string, binDir: string, corpusDir: string) => EvalResult;
  verifyPrecision: (bloodStdout: string, binDir: string, corpusDir: string) => EvalResult;
}

export const q = (p: string): string => `"${p.replaceAll('"', '\\"')}"`;

export function runSh(cmd: string): { rc: number; stdout: string; stderr: string } {
  const res = spawnSync("sh", ["-c", cmd], {
    stdio: ["ignore", "pipe", "pipe"],
    maxBuffer: 64 * 1024 * 1024,
    encoding: "utf8",
  });
  return { rc: res.status ?? -1, stdout: res.stdout ?? "", stderr: res.stderr ?? "" };
}

export function makeRes(passed: number, total: number, note: string): EvalResult {
  const pct = total > 0 ? Number(((passed / total) * 100).toFixed(1)) : 100;
  return { passed, total, pct, note };
}

export function withTempDir<T>(fn: (dir: string) => T): T {
  const d = mkdtempSync(join(tmpdir(), "bat-scorecard-"));
  try {
    return fn(d);
  } finally {
    rmSync(d, { recursive: true, force: true });
  }
}

export function buildTarHeader(name: string): Buffer {
  const hdr = Buffer.alloc(512, 0);
  hdr.write(name, 0, "utf8");
  hdr.write("0000644\0", 100, "ascii");
  hdr.write("0000000\0", 108, "ascii");
  hdr.write("0000000\0", 116, "ascii");
  hdr.write("00000000000\0", 124, "ascii");
  hdr.write("00000000000\0", 136, "ascii");
  hdr.fill(0x20, 148, 156);
  hdr[156] = 0x30;
  hdr.write("ustar\0", 257, "ascii");
  hdr.write("00", 263, "ascii");
  let sum = 0;
  for (let i = 0; i < 512; i++) sum += hdr[i];
  hdr.write(sum.toString(8).padStart(6, "0") + "\0 ", 148, "ascii");
  return Buffer.concat([hdr, Buffer.alloc(1024, 0)]);
}

export function buildScorecardCases(binDir: string, corpusDir: string): WorkflowCase[] {
  return [
    ...buildScorecardCasesPart1(binDir, corpusDir),
    ...buildScorecardCasesPart2(binDir, corpusDir),
    ...buildScorecardCasesV020(binDir, corpusDir),
  ];
}
