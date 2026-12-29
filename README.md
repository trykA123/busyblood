<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/busyblood-banner-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="docs/assets/busyblood-banner-light.svg">
  <img src="docs/assets/busyblood-banner-dark.svg" alt="busyblood" width="560">
</picture>

**The BusyBox of native CLIs for AI agents.**<br>
21 capability-confined binaries (20 agent CLIs + `busyblood`) and 5 zero-FFI libraries written in **100% pure [Blood](https://blood-lang.org)** (`v0.2.1`).

<p>
  <a href="LICENSE"><img alt="MIT License" src="https://img.shields.io/badge/license-MIT-18181b?style=flat-square"></a>
  <a href="https://blood-lang.org"><img alt="Blood v0.0.26" src="https://img.shields.io/badge/blood-v0.0.26-dc2626?style=flat-square"></a>
  <img alt="100% Pure Blood" src="https://img.shields.io/badge/100%25-pure_Blood-dc2626?style=flat-square">
  <img alt="21 Native CLIs" src="https://img.shields.io/badge/tools-21_native_CLIs-18181b?style=flat-square">
  <img alt="Zero Net Caps" src="https://img.shields.io/badge/caps-zero_.Net-18181b?style=flat-square">
</p>

[Get started](#get-started) · [Why busyblood](#why-busyblood) · [Tools](#tools) · [CLI contract](#uniform-cli-contract) · [Libraries](#libraries) · [Capabilities](#capability-confinement) · [Benchmarks](#benchmarks) · [Limitations](#limitations)

</div>

---

> [!NOTE]
> Written for Blood `v0.0.26` (pre-alpha). All **21 binaries** (20 agent tools plus the `busyblood` meta-binary) and **5 workspace libraries** (`bcore`, `bio`, `bjson`, `bseed`, `btest`) contain zero `.c`/`.h` source files in the repository, zero `.Net` capabilities, and compile-time capability confinement on every package.

## Why busyblood?

Coding agents waste most of their context window dumping raw logs, multi-megabyte YAML/XML/JSONL files, lockfiles, SQLite tables, or archives through generic UNIX pipes (`cat`, `rg`, `jq`, `tar`, `sqlite3`).

`busyblood` replaces those multi-command dumps with **21 single-shot, non-interactive, fail-closed native binaries**. Every executable returns compact text or `--json` designed to answer the next engineering question in one call without flooding the prompt.

```text
Workload                        Raw / classic CLI              busyblood (single shot)
------------------------------------------------------------------------------------------------
14 MiB ANSI + JSONL build log   cat / rg  (~3.8M tokens)       blog triage       -> 12 lines  (3.9 ms)
401-line agent transcript JSONL cat / jq  (unbounded dump)     bjsonl audit      -> adoption % (1.1 ms)
9.6 MiB XML document stats      xmllint   (156 ms, 112 MiB)    bxml stats --json -> 4.5 MiB   (7.4 ms)
50k-row SQLite DB orientation   sqlite3 .schema + 4 queries    bsql snap --json  -> 1 call    (1.6 ms)
64-pkg Cargo.lock why-chain     cat / python3 tomllib BFS      bdeps why --json  -> 11.8x     (1.1 ms)
Interactive PTY + VT500 screen  python3 pty + regex strip      bpty run --wait   -> 0 orphans (4.3 ms)
202-service Docker Compose      cat / yq  (leaks env values)   byq services      -> top 20, 0 leaks (1.1 ms)
80 MiB .zip security audit      unzip -l  (no Zip-Slip check)  barc audit --json -> 2.7 MiB   (1.2 ms)
.env vs .env.example drift      diff -u   (leaks secrets!)     benv diff --json  -> 0 leaks   (0.9 ms)
Visual QA diff & contrast       magick compare + manual calc   bimg diff / contrast -> JSON bbox + WCAG
```

Across **25 head-to-head agent workflows** (`scripts/bench/scorecard.ts`):
- **99.84%** aggregate estimated BPE token reduction vs raw commands (**83.07%** aggregate reduction vs tuned shell pipelines)
- **22.69x** aggregate speedup vs raw workflows (**14.06x** vs tuned shell pipelines)
- **100%** ground-truth recall and **100%** zero-leak precision
- **21.6 MB** (`21,574,448 B`) combined disk footprint for all 21 release binaries (`251/251` Blood tests, `183` `verify-caps.sh` checks across `26/26` manifests, `218/218` ratchet checks, `253/253` conformance checks)

## Get started

Requires [Blood `v0.0.26`](https://blood-lang.org) (zero runtime dependencies):

```sh
git clone https://github.com/trykA123/busyblood.git && cd busyblood

# 1. Type-check, lint, test (251 tests), verify capability confinement (183 checks), and test .Git library imports
blood check && blood lint && blood test
sh scripts/verify-caps.sh
sh scripts/test-git-libs.sh

# 2. Build all 21 release binaries into ./bin/
sh scripts/build-all.sh

# 3. Optionally symlink into ~/.local/bin (never shadows system coreutils)
sh scripts/build-all.sh --install
```

Run the permanent 218-check binary-size, `--version --json`, security, and adversarial ratchet gate (<1s):

```sh
sh scripts/bench/ratchet-check.sh ./bin
```

## Quick examples

```sh
# Discover the right tool and common flags in one call
./bin/busyblood --cheatsheet
./bin/busyblood for .jsonl --json

# Streaming bounded-memory JSONL / NDJSON schema, top values, slice, and transcript telemetry audit
./bin/bjsonl schema events.jsonl --sample 500 --json
./bin/bjsonl top events.jsonl --field level --top 10 --json
./bin/bjsonl audit transcript.jsonl --json

# Lockfile dependency graph: shortest why-chain, reverse blast radius, SemVer dups, and Tarjan cycles
./bin/bdeps summary Cargo.lock --json
./bin/bdeps why Cargo.lock app serde --mermaid | ./bin/bmermaid check -
./bin/bdeps impact package.lock bcore --json
./bin/bdeps cycles package-lock.json --json

# Headless PTY + VT500 interactive runner (hard timeout ceiling 60s, sanitized output, zero orphans)
./bin/bpty run --timeout 5000 --send 'hello\n' --wait 'got:hello' --json -- /bin/sh -c 'read x; echo got:$x'

# Bounded one-shot filesystem waiter (debounce coalescing, .gitignore support, explicit overflow)
./bin/bwatch --timeout 5000 --debounce 50 --json ./src

# Deduplicate 14 MiB ANSI/JSONL logs or Cargo / Blood compiler NDJSON diagnostics
./bin/blog build.log --top 15 --min-level warn
cargo check --message-format=json 2>&1 | ./bin/blog diagnostics --top 20 --json

# Map 13-language code skeletons or search literals grouped by enclosing symbol
./bin/bmap ./tools --stats
./bin/bmap ./tools --focus random_sip_key --json

# One-shot SQLite orientation, structural schema+row diff, and UTF-8-safe byte-capped queries (zero FFI)
./bin/bsql snap app.db --json
./bin/bsql diff old.db new.db --json
./bin/bsql query app.db "SELECT * FROM events" --max-rows 50 --max-cell 120 --json

# Zero-leak .env / TOML drift (top-20 issue-first default, --all for full entries) and Compose projection
./bin/benv check .env --json
./bin/benv diff .env .env.example --json
./bin/byq services docker-compose.yml --json

# Fail-closed Git snapshot, clean assertion, changed hunks, and untracked dir aggregation
./bin/bgit -C /path/to/repo snap --assert-clean --changed-hunks main..HEAD --ext .blood --json

# Streaming XML stats and YAML merge-bomb validation
./bin/bxml stats feed.xml --json
./bin/byq check --strict config.yaml --json

# Visual QA: header-only dims, pixel diff + dirty bbox, contact sheet, WCAG contrast
./bin/bimg dims screen.png --json
./bin/bimg diff expected.png actual.png --out-mask diff.png --deterministic --json
./bin/bimg sheet a.png b.png -o sheet.png --cols 2 --label --json
./bin/bimg contrast --fg '#f4f4f5' --bg '#18181b' --aa --json

# Audit ELF64/PE/Mach-O/AR portability, archives (Zip-Slip / bombs / bounded cat), and Markdown links
./bin/bbin check ./bin/bdiff --no-relr --no-home-paths --json
./bin/barc audit release.tar.gz --json
./bin/barc cat release.tar.gz README.md --max-bytes 4096
./bin/bdoc slice README.md --section get-started
```

## Uniform CLI contract

Every one of the 21 binaries enforces the same non-interactive contract:

- **Version metadata:** `-V`, `--version`, and `--version --json` (`{"name":"...","version":"0.2.1","blood":"0.0.26","impl":"blood","arch":"..."}`)
- **Output budgets:** `--lines N`, `--max-bytes N`, `--quiet` (note: `-q` in `bimg` remains `--quality`; `--quiet` is long-form everywhere), and explicit `"truncated": true|false` in JSON envelopes without slicing valid JSON mid-object
- **Unified JSON errors:** single-line `{"ok":false,"code":"...","message":"...","path":...}` on `stdout` (keeping `stderr` empty) for CLI/usage/TTY/I-O/parse failures while preserving existing domain JSON reports (`benv`, `bdiff`, `bsql`, `barc`, `blog`)
- **Option & stream hygiene:** uniform `--` option termination, `--json=true|false` validation, non-TTY stdin guards, `inspect`/`info` aliases (`bsql`, `bpdf`, `bparq`, `bimg`, `bgguf`, `bbin`, `barc`, `bjsonl`, `bdeps`), and clean `EPIPE` exit

## Tools

All 21 binaries are standalone Blood executables (`0` `.Net` across all 21 binaries; `.Process` strictly confined to `bpty`; `.Clock` strictly confined to `bsql`, `bpty`, and `bwatch`).

### Meta & Discovery
| Binary | Size | Purpose | Subcommands / Flags |
| :--- | ---: | :--- | :--- |
| **`busyblood`** | 285 KB | Self-contained discovery, cheatsheet, and extension/topic router (`caps: [.Env, .Stdio]`) | `--cheatsheet`, `--list`, `for <ext\|topic>` |

### Logs, Code, Dependencies & Git
| Binary | Size | Purpose | Subcommands / Flags |
| :--- | ---: | :--- | :--- |
| **`blog`** | 882 KB | SIMD ANSI strip, log deduplication, Cargo + Blood NDJSON diagnostics | `triage`, `strip`, `diagnostics` |
| **`bmap`** | 1.01 MB | Parallel 13-language `.gitignore`-aware skeleton, stats & symbol-scoped search | `[PATH]`, `--stats`, `--focus`, `--pub-only` |
| **`bgit`** | 1.38 MB | Read-only fail-closed Git & worktree snapshotter (`--assert-clean`, `--changed-hunks`, `--porcelain`) | `snap`, `status`, `log`, `diff` |
| **`bdiff`** | 403 KB | Mmap structured unified diff, JSON stats (`--stat`, `--porcelain`) & metadata-first check | `diff`, `stat`, `check` |
| **`bdeps`** | 1.01 MB | Cargo/Blood/npm lockfile dependency graph, why-chain, blast radius, SemVer dups & Tarjan cycles | `summary`/`info`/`inspect`, `why`, `impact`, `dups`, `cycles` |

### Structured Data & Databases
| Binary | Size | Purpose | Subcommands / Flags |
| :--- | ---: | :--- | :--- |
| **`bjsonl`** | 537 KB | Streaming bounded-memory JSONL/NDJSON schema, top values, slice & transcript telemetry audit | `schema`/`info`/`inspect`, `top`, `slice`, `audit` |
| **`bsql`** | 4.38 MB | Zero-FFI read-only SQLite 3 + WAL inspector, snapshot, schema/row diff & query | `info`/`inspect`, `snap`, `diff`, `tables`, `schema`, `query` |
| **`byq`** | 647 KB | YAML 1.2.2 -> JSON, path queries, merge-bomb guard & Compose services (`--top 20`, `--only-issues`, `--all`) | `json`, `get`, `keys`, `docs`, `check`, `services` |
| **`bxml`** | 443 KB | Streaming XML 1.0 (+ fragment) -> JSON, tag/path/attr query, text & stats | `json`, `query`, `text`, `stats` |
| **`bparq`** | 869 KB | Zero-copy mmap Apache Parquet schema, footer O(RG) stats & 128-bit sum | `info`/`inspect`, `schema`, `rowgroups`, `stats`, `sum` |
| **`bgguf`** | 448 KB | Single-pass mmap GGUF v2/v3 inspector & VRAM / KV-cache fit calculator | `info`/`inspect`, `kv`, `tensors` |

### Interactive Automation & Watching
| Binary | Size | Purpose | Subcommands / Flags |
| :--- | ---: | :--- | :--- |
| **`bpty`** | 1.46 MB | Headless PTY + VT500 runner with hard 60s timeout ceiling, ANSI sanitization & zero orphans | `run`, `--timeout`, `--send`, `--wait`, `--propagate-exit` |
| **`bwatch`** | 653 KB | Bounded one-shot filesystem waiter with debounce coalescing, `.gitignore` & overflow reporting | `--once`, `--timeout`, `--debounce`, `--ignore`, `--no-gitignore` |

### Security, Binaries & Archives
| Binary | Size | Purpose | Subcommands / Flags |
| :--- | ---: | :--- | :--- |
| **`benv`** | 796 KB | Zero-leak `.env` & TOML schema/shape/drift auditor (`--top 20`, `--only-issues`, `--all`) | `check`, `diff`, `layers` |
| **`barc`** | 824 KB | Read-only streaming `tar`/`tar.gz`/`tar.zst`/`zip` inspector, security audit & bounded `cat` | `inspect`/`info`, `audit`, `cat` |
| **`bbin`** | 566 KB | Zero-FFI ELF64 / PE32+ / Mach-O 64 / AR ABI, GLIBC, RELR & ISA auditor | `inspect`/`info`, `check`, `compare` |

### Docs, Diagrams & Media
| Binary | Size | Purpose | Subcommands / Flags |
| :--- | ---: | :--- | :--- |
| **`bdoc`** | 685 KB | GFM Markdown TOC, surgical section slicer, table extractor & offline link check | `toc`, `slice`, `tables`, `check` |
| **`bpdf`** | 615 KB | Mmap PDF metadata, page-range text, SIMD grep, split & merge | `info`/`inspect`, `text`, `grep`, `split`, `merge` |
| **`bmermaid`** | 1.45 MB | Parallel Mermaid flowchart/sequence/state -> static SVG 1.1 renderer (`--deterministic`) | `check`, `render`, `extract-md` |
| **`bimg`** | 2.23 MB | Mmap image `info`/`dims`, pixel `diff`, `sheet`, WCAG `contrast`, `resize`, `convert` (`--deterministic`) | `info`/`inspect`, `dims`, `diff`, `sheet`, `contrast`, `resize`, `convert` |

## Libraries

Five layered workspace packages under [`libs/`](libs/) with zero domain dependencies, zero FFI, and strict capability ceilings. All 5 packages are standalone `.Git`-importable (`v0.2.1+`; importing `bio` automatically resolves its transitive workspace siblings `bcore` and `bjson` at the same locked commit), verified end-to-end by [`scripts/test-git-libs.sh`](scripts/test-git-libs.sh):

| Package | `caps` | What it provides |
| :--- | :--- | :--- |
| [`libs/bcore`](libs/bcore) | `[]` | Pull-based `ArgCursor` CLI parser, `--version`, `OutputBudget`, `ScanStatus`, `cap_utf8`, `io_err` mapper |
| [`libs/bjson`](libs/bjson) | `[]` | Streaming `PrettyJson`, unified lossy-UTF-8 `quote_bytes_lossy`, structured `CliErrorJson` / `ErrorJson` |
| [`libs/bseed`](libs/bseed) | `[.Random]` | Fail-closed OS-entropy `random_sip_key()` and `secure_map` (HashDoS protection) |
| [`libs/bio`](libs/bio) | `[.Fs, .Stdio]` | Bounded fd/mmap readers with 0-byte `/proc/*` fallback, broken-pipe-safe stdout, TTY/stdin guards |
| [`libs/btest`](libs/btest) | `[]` (`test_deps` only) | Deterministic `test_sip_key()`, `FailingRandom`, `TtyStdio` fakes (0 bytes in release binaries) |

## Capability confinement

Blood lets every package declare exact compile-time capabilities. In `busyblood`:

- **26 / 26** workspace manifests declare exact single `caps: [...]` and narrow `Dep.caps` subset ceilings
- **`busyblood`** itself is confined to `caps: [.Env, .Stdio]` (zero `.Fs`, zero `.Net`, zero `.Process`)
- **0** packages grant `.Net` across all 21 binaries and 5 libraries
- **`.Process`** is permitted strictly on `tools/bpty` (zero other tools or libs)
- **`.Clock`** is permitted strictly on `tools/bpty`, `tools/bwatch`, and `tools/bsql`
- **FFI hygiene**: zero `ffi:`/`allow_ffi` in `libs/*`; zero C source files in `busyblood`; at most empty `ffi: Ffi {}` on `bpty`/`bwatch` for `std.os.Libc`; `allow_ffi: true` strictly allowlisted to locked upstream `.Blood` packages (`diff`, `walk`, `git`, `pty`, `watch`)
- **0** production files call `provide { std.sys.Host }`

Run `sh scripts/verify-caps.sh` to run all **183 checks** including negative `blood check` compilation proofs confirming unauthorized `.Fs`, `.Net`, and `.Process` access are rejected by the compiler.

## Benchmarks

Selected highlights measured on Intel Core Ultra 5 245K (`hyperfine 2.0.0` / `scorecard.ts`, Blood `v0.0.26`):

| Workload | Tool | Median (ms) | p95 (ms) | Peak RSS | Notes |
| :--- | :--- | ---: | ---: | ---: | :--- |
| 14 MiB ANSI+JSONL log triage | `blog` | **3.90** | 4.18 | 18.8 MiB | 99.91% approx-BPE drop vs raw |
| 401-line agent transcript audit | `bjsonl` | **1.10** | 1.21 | 4.4 MiB | 99.03% approx-BPE drop vs raw, bounded streaming |
| 64-pkg Cargo.lock why-chain | `bdeps` | **1.11** | 1.27 | 4.6 MiB | **11.8x faster** than `python3 tomllib` BFS |
| Interactive PTY + VT500 screen | `bpty` | **4.26** | 5.82 | 4.6 MiB | **3.2x faster** than `python3 pty`, 0 orphans |
| 9.6 MiB XML element stats | `bxml` | **7.44** | 12.32 | 4.5 MiB | **14.6x faster** than raw `xmllint` |
| 50k-row SQLite DB snapshot | `bsql` | **1.56** | 1.73 | 8.1 MiB | Header + schema + counts + samples in 1 call (0 FFI) |
| 4 MiB unified diff stat | `bdiff` | **2.07** | 2.47 | 11.8 MiB | 99.78% approx-BPE drop vs `diff -u` |
| 32 MiB GGUF model header | `bgguf` | **1.00** | 1.05 | 4.4 MiB | Zero-copy mmap metadata inspection |
| 2.8 MiB Parquet footer stats | `bparq` | **0.94** | 1.04 | 4.5 MiB | Exact O(RG) footer fast-path |
| 202-service Compose graph | `byq` | **1.10** | 1.18 | 4.5 MiB | 90.33% token drop vs `yq` pipeline, 0/0 secret leaks |
| 200-page PDF SIMD grep | `bpdf` | **1.39** | 1.40 | 4.5 MiB | 37.1x faster than `pdftotext` |
| ELF64/AR ABI & ISA check | `bbin` | **0.99** | 1.06 | 4.5 MiB | Full GLIBC/RELR/ISA audit |

Full 37-workload suite, 25-workflow 4-axis scorecard, and methodology live in [BENCHMARKS.md](BENCHMARKS.md), [DESIGN_PRINCIPLES.md](DESIGN_PRINCIPLES.md), and [PROJECT_GOALS.md](PROJECT_GOALS.md).

## Limitations

- **Blood `v0.0.26` target**: Blood is pre-alpha; future compiler releases may adjust standard library APIs.
- **Read-only by design**: Inspection tools (`bsql`, `bgit`, `barc`, `benv`, `bbin`, `bjsonl`, `bdeps`, `bwatch`) never mutate target repositories, databases, lockfiles, or archives.

## License

[MIT](LICENSE)
