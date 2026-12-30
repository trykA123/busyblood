#!/bin/sh
set -eu

# Canonical deterministic SHA-256 over the full benchmark corpus.
# Covers all regular fixture files, all files inside bmap-repo, and all
# working-tree files + logical git state (HEAD, refs, staged index, worktrees)
# inside git-repo (plus linked worktrees). Fails closed if any fixture is missing.
# Usage: sh scripts/bench/corpus-hash.sh [CORPUS_DIR]

CORPUS_DIR="${1:-/tmp/busyblood-bench}"

bun - "$CORPUS_DIR" <<'EOF'
import { createHash } from "node:crypto";
import { spawnSync } from "node:child_process";
import { existsSync, readdirSync, readFileSync, statSync } from "node:fs";
import { join, relative } from "node:path";

const corpusDir = process.argv[2];

const REGULAR_FIXTURES = [
  "bench.db",
  "blog-ansi.log",
  "blog-hashdos.log",
  "blog-mixed.log",
  "bmermaid-50.md",
  "bmermaid-60.mmd",
  "bxml-large.xml",
  "byq-large.yml",
  "byq-mergebomb.yml",
  "cargo-diag.ndjson",
  "compose-services.yml",
  "diff-new.txt",
  "diff-old.txt",
  "img/sample-2048.bmp",
  "img/sample-2048.jpg",
  "img/sample-2048.png",
  "img/sample-2048.qoi",
  "sample-200p.pdf",
  "sample-doc.md",
  "sample.env",
  "sample.env.example",
  "sample.gguf",
  "sample.parquet",
  "sample.svg",
  "sample.tar.gz",
];

function fail(msg: string): never {
  console.error(`FAIL: corpus-hash: ${msg}`);
  process.exit(1);
}

function sha256Hex(buf: Buffer | string): string {
  return createHash("sha256").update(buf).digest("hex");
}

function collectFiles(root: string, skipGitDir: boolean): string[] {
  const out: string[] = [];
  const stack = [root];
  while (stack.length > 0) {
    const dir = stack.pop()!;
    for (const ent of readdirSync(dir, { withFileTypes: true })) {
      if (skipGitDir && ent.name === ".git") continue;
      const full = join(dir, ent.name);
      if (ent.isDirectory()) {
        stack.push(full);
      } else if (ent.isFile()) {
        out.push(full);
      }
    }
  }
  out.sort();
  return out;
}

if (!existsSync(corpusDir) || !statSync(corpusDir).isDirectory()) {
  fail(`corpus directory missing: ${corpusDir}`);
}

const hasher = createHash("sha256");

for (const rel of REGULAR_FIXTURES) {
  const full = join(corpusDir, rel);
  if (!existsSync(full)) fail(`missing fixture: ${rel}`);
  const st = statSync(full);
  if (!st.isFile() || st.size === 0) fail(`fixture empty or not a regular file: ${rel}`);
  const data = readFileSync(full);
  hasher.update(`file:${rel}:${data.length}:${sha256Hex(data)}\n`);
}

// Hash all files in bmap-repo deterministically
const bmapRepo = join(corpusDir, "bmap-repo");
if (!existsSync(join(bmapRepo, ".gitignore"))) {
  fail("missing bmap-repo/.gitignore");
}
const bmapGit = join(bmapRepo, ".git");
if (!existsSync(bmapGit) || !statSync(bmapGit).isDirectory()) {
  fail("missing bmap-repo/.git directory");
}
hasher.update("bmap-dir:bmap-repo/.git:dir\n");
const bmapFiles = collectFiles(bmapRepo, true);
if (bmapFiles.length < 200) {
  fail(`bmap-repo incomplete (${bmapFiles.length} files, expected >= 200)`);
}
for (const full of bmapFiles) {
  const rel = relative(corpusDir, full).replaceAll("\\", "/");
  const data = readFileSync(full);
  hasher.update(`bmap:${rel}:${data.length}:${sha256Hex(data)}\n`);
}

// Hash git-repo + linked worktrees (working tree bytes + read-only logical git state)
const gitRepo = join(corpusDir, "git-repo");
if (!existsSync(join(gitRepo, ".git"))) {
  fail("missing git-repo/.git");
}
for (const treeName of ["git-repo", "git-wt-1", "git-wt-2"]) {
  const treeDir = join(corpusDir, treeName);
  if (!existsSync(treeDir) || !statSync(treeDir).isDirectory()) {
    fail(`missing git fixture directory: ${treeName}`);
  }
  const files = collectFiles(treeDir, true);
  if (files.length < 1000) {
    fail(`${treeName} incomplete (${files.length} files, expected >= 1000)`);
  }
  for (const full of files) {
    const rel = relative(corpusDir, full).replaceAll("\\", "/");
    const data = readFileSync(full);
    hasher.update(`git-wt:${rel}:${data.length}:${sha256Hex(data)}\n`);
  }
}

const gitQueries: Array<[string, string[]]> = [
  ["head", ["rev-parse", "HEAD"]],
  ["refs", ["show-ref", "--head"]],
  ["stage", ["ls-files", "--stage"]],
  ["worktrees", ["worktree", "list", "--porcelain"]],
];
for (const [tag, args] of gitQueries) {
  const res = spawnSync("git", ["--no-optional-locks", "-C", gitRepo, ...args], {
    encoding: "utf8",
    maxBuffer: 16 * 1024 * 1024,
  });
  if (res.error || res.status !== 0) {
    fail(`git ${tag} query failed (rc=${res.status ?? "err"}): ${res.stderr ?? ""}`);
  }
  const normalized = (res.stdout ?? "").replaceAll(corpusDir, "<CORPUS>");
  hasher.update(`git-${tag}:${normalized.length}:${sha256Hex(normalized)}\n`);
}

process.stdout.write(hasher.digest("hex") + "\n");
EOF
