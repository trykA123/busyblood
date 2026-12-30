[![BloodPkg](https://bloodpkg.org/badge/tryka123/busyblood.svg)](https://bloodpkg.org/pkg/tryka123/busyblood/)

<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/busyblood-banner-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="docs/assets/busyblood-banner-light.svg">
  <img src="docs/assets/busyblood-banner-dark.svg" alt="busyblood" width="560">
</picture>

**The BusyBox of native CLIs for AI agents.**<br>
24 capability-confined binaries (23 agent CLIs + `busyblood`), 16 zero-FFI backend libraries, and 1 pure UI token/motion library (`bui_tokens`) written in **100% pure [Blood](https://blood-lang.org)** (`v0.4.0`).

<p>
  <a href="LICENSE"><img alt="MIT License" src="https://img.shields.io/badge/license-MIT-18181b?style=flat-square"></a>
  <a href="https://blood-lang.org"><img alt="Blood v0.0.28" src="https://img.shields.io/badge/blood-v0.0.28-dc2626?style=flat-square"></a>
  <img alt="100% Pure Blood" src="https://img.shields.io/badge/100%25-pure_Blood-dc2626?style=flat-square">
  <img alt="24 Native CLIs" src="https://img.shields.io/badge/tools-24_native_CLIs-18181b?style=flat-square">
  <a href="https://github.com/trykA123/bloodykit"><img alt="16 Backend Libs" src="https://img.shields.io/badge/libs-16_backend_%2B_bui__tokens-18181b?style=flat-square"></a>
  <img alt="Zero Net Caps" src="https://img.shields.io/badge/caps-zero_.Net-18181b?style=flat-square">
</p>

[Get started](#get-started) · [Why busyblood](#why-busyblood) · [Architecture](#architecture) · [Output showcase](#what-the-agent-actually-sees) · [Tools](#tools) · [Libraries](#libraries) · [Capabilities](#capability-confinement) · [Benchmarks](#benchmarks)

</div>

---

> [!NOTE]
> Written for Blood `v0.0.28` (pre-alpha). All **24 binaries** (23 agent tools plus the `busyblood` meta-binary), **16 backend workspace libraries** (`bcore`, `bjson`, `bcrypto`, `bstats`, `bsched`, `bseed`, `bio`, `blex`, `bwalk`, `basync`, `bmotion`, `bhtml`, `burl`, `bnet`, `badblock`, `btest`), and companion UI token library (`libs-ui/bui_tokens`) contain zero `.c`/`.h` source files in the repository, zero `.Net` capabilities, and compile-time capability confinement on every package. Looking for just the reusable pure-Blood libraries (plus UI motion and FX packages)? See the standalone mirror [`trykA123/bloodykit`](https://github.com/trykA123/bloodykit).

## Why busyblood?

Coding agents waste most of their context window dumping raw logs, multi-megabyte YAML/XML/JSONL files, lockfiles, SQLite tables, or archives through generic UNIX pipes (`cat`, `rg`, `jq`, `tar`, `sqlite3`).

`busyblood` replaces those multi-command dumps with **24 single-shot, non-interactive, fail-closed native binaries** (including a read-only capability-confined MCP stdio server `bmcp` and parallel polyfill/parity/caps auditor `bpoly`). Every executable returns compact text or `--json` designed to answer the next engineering question in one call without flooding the prompt.

```text
Workload                        Raw / classic CLI              busyblood (single shot, P-core 0)
-------------------------------------------------------------------------------------------------
14 MiB ANSI + JSONL build log   cat / rg  (~2.89M tokens)      blog triage       -> top 20    (32.0 ms)
401-line agent transcript JSONL cat / jq  (unbounded dump)     bjsonl audit      -> adoption % (2.1 ms)
9.6 MiB XML document stats      xmllint   (157 ms, 103.8 MiB)  bxml stats --json -> 4.4 MiB   (11.9 ms)
50k-row SQLite DB orientation   sqlite3 .schema + 4 queries    bsql snap --json  -> 1 call     (2.5 ms)
64-pkg Cargo.lock why-chain     cat / python3 tomllib BFS      bdeps why --json  -> 13.5x      (1.6 ms)
Interactive PTY + VT500 screen  python3 pty + regex strip      bpty run --wait   -> 0 orphans  (2.9 ms)
Multi-agent build admission     unbounded cargo/blood builds   bslot run -- cmd  -> PSI+RAM cap, 0 OOM
202-service Docker Compose      cat / yq  (leaks env values)   byq services      -> top 20, 0 leaks (1.8 ms)
500-file .tar.gz audit/inspect  bsdtar -tvf (no Zip-Slip chk)  barc inspect      -> 4.4 MiB    (1.8 ms)
.env vs .env.example drift      diff -u   (leaks secrets!)     benv check --json -> 0 leaks    (1.7 ms)
Visual QA diff & contrast       magick compare + manual calc   bimg diff / contrast -> JSON bbox + WCAG
```

Across **25 head-to-head agent workflows** (`scripts/bench/scorecard.ts`, Blood `v0.0.28`, pinned to P-core 0 via `taskset -c 0`):
- **99.84%** aggregate estimated BPE token reduction vs raw commands (**83.66%** aggregate reduction vs tuned shell pipelines)
- **25.41x** aggregate speedup vs raw workflows (**15.19x** vs tuned shell pipelines)
- **100%** ground-truth recall and **100%** zero-leak precision
- **1.0157x** 37-workload geomean vs `v0.3.0` (`Blood v0.0.26`) on P-core 0 (`37/37` `ok=true`, `28` oracle comparisons (`exact`/`json_superset`) + `9` semantic `self_check` validators, `parity_failed=0`)
- **30.1 MiB** (`31.6 MB`, `31,585,200 B`) combined disk footprint for all 24 release binaries (`385/385` root Blood tests + `7/7` `libs-ui` tests, `249/249` `verify-caps.sh` checks across `40/40` root manifests, `16/16` `.Git` libs, `248/248` ratchet checks, `281/281` conformance checks)

## Architecture

All 24 binaries share the zero-FFI [`bloodykit`](https://github.com/trykA123/bloodykit) core while keeping inspection tools strictly separated from the three runtime/admission tools (`bpty`, `bwatch`, `bslot`) and enforcing zero `.Net` everywhere:

```mermaid
flowchart LR
    subgraph Inputs["Noisy Agent Inputs"]
        in_data["Logs, JSONL, SQLite, YAML, XML, Parquet, GGUF"]
        in_code["Git, Diffs, Lockfiles, .env, Archives, ELF, PDF, Images, Blood"]
        in_exec["Interactive PTYs, FS Watches, Builds & MCP Clients"]
    end

    subgraph Toolkit["busyblood (24 Pure-Blood CLIs - Zero .Net)"]
        inspect["20 Inspection, Audit & Media CLIs (Uniform JSON, --lines / --max-bytes)"]
        mcp["1 Read-Only MCP Stdio Server (bmcp - confined root, 7 in-process tools)"]
        exec["3 Runtime & Admission CLIs (bpty, bwatch, bslot - confined .Process / .Clock)"]
    end

    subgraph Out["Agent-Ready Output"]
        ctx["99.84% Smaller Context (Single-Shot JSON, 0 Secret Leaks)"]
        sched["PSI/RAM Build Admission (0 OOM, Adaptive Jobs, cgroup v2)"]
    end

    kit["bloodykit (16 backend libs + bui_tokens)"]

    in_data --> inspect
    in_code --> inspect
    in_exec --> exec
    in_exec --> mcp
    kit --> inspect
    kit --> mcp
    kit --> exec
    inspect --> ctx
    mcp --> ctx
    exec --> sched
```

## What the agent actually sees

Every tool emits compact, deterministic, fail-closed output ready for tool-use loops:

### 1. Zero-leak `.env` drift audit (`benv diff`)

Raw `diff -u .env .env.example` dumps `API_TOKEN` and `DATABASE_URL` credentials straight into prompt logs. `benv diff --json` reports drift and shapes while redacting every secret value (`0` leaks):

```sh
$ benv diff .env .env.example --json
```

```json
{"target":".env","template":".env.example","in_sync":false,"missing_keys":[{"key":"JWT_SECRET","line":4,"shape":"opaque"}],"extra_keys":[{"key":"DEBUG_EXTRA","line":4,"shape":"port"}],"empty_in_target":[],"placeholder_in_target":[],"shape_mismatch":[]}
```

### 2. 501-line ANSI build log collapsed to 4 lines (`blog triage`)

SIMD ANSI stripping + template folding collapses hundreds of noisy worker lines while keeping errors first with exact line ranges and first samples:

```sh
$ blog triage build.log --top 5
```

```text
lines=501 non_empty=501 unique=3 errors=3 warns=18 reduction_pct=99%
[ERROR x3 L499-L501] error[E0308]: mismatched types at src/net.rs:<NUM>:<NUM>: expected u64, found str | sample: error[E0308]: mismatched types at src/net.rs:84:12: expected u64, found str
[WARN x18 L481-L498] warning[W012]: unused variable `tmp` at src/parser.rs:<NUM>:<NUM> | sample: warning[W012]: unused variable `tmp` at src/parser.rs:10:9
[INFO x480 L1-L480] [INFO] worker=<NUM> compiled unit <NUM> in <NUM>ms | sample: [INFO] worker=0 compiled unit 0 in 4.0ms
```

### 3. Self-discovery, uniform `--version --json` & live PSI/RAM admission (`busyblood`, `bslot`)

```sh
$ busyblood --version --json
{"name":"busyblood","version":"0.4.0","blood":"0.0.28","impl":"blood","arch":"x86_64"}

$ busyblood for .jsonl --json
{"ok":true,"query":".jsonl","tool":"bjsonl","category":"data","summary":"Streaming bounded-memory JSONL/NDJSON schema, top values, slice, and transcript audit","subcommands":["schema","info","inspect","top","slice","audit"],"example":"bjsonl audit transcript.jsonl --json"}

$ bslot status --json
{"ok":true,"cpus":14,"cgroup_available":true,"mem":{"total_kb":32199356,"available_kb":15083656,"available_mb":14730,"swap_total_kb":16099324,"swap_free_kb":4615708,"swap_used_pct":71},"psi_memory":{"some_avg10_bp":2,"some_avg60_bp":19,"some_avg300_bp":14,"full_avg10_bp":2,"full_avg60_bp":19,"full_avg300_bp":14},"psi_cpu":{"some_avg10_bp":318,"some_avg60_bp":242,"some_avg300_bp":240,"full_avg10_bp":0,"full_avg60_bp":0,"full_avg300_bp":0},"recommended_jobs":{"micro":7,"med":5,"heavy":5},"med_slots_allowed":1,"admission":{"micro":"admit","med":"admit","heavy":"admit"},"budget":{"used_ram_mb":0,"max_ram_mb":23583,"active_heavy":0,"active_med":0,"active_micro":0},"active_locks":[],"stale_locks":[]}
```

## Get started

Requires [Blood `v0.0.28`](https://blood-lang.org) (zero runtime dependencies):

```sh
git clone https://github.com/trykA123/busyblood.git && cd busyblood

# 1. Type-check, lint, test (385 root + 7 libs-ui tests), verify caps (249 checks across 40 manifests), and test 16 .Git libs
blood --frozen check && blood lint && blood test
(cd libs-ui && blood check && blood lint && blood test)
sh scripts/verify-caps.sh
sh scripts/test-git-libs.sh

# 2. Build all 24 release binaries into ./bin/
sh scripts/build-all.sh

# 3. Optionally symlink into ~/.local/bin (never shadows system coreutils)
sh scripts/build-all.sh --install
```

Run the permanent 248-check binary-size, `--version --json`, security, and adversarial ratchet gate (<1s):

```sh
sh scripts/bench/ratchet-check.sh ./bin
```

## Quick examples

```sh
# Discover the right tool and common flags in one call
./bin/busyblood --cheatsheet
./bin/busyblood for .jsonl --json

# Adaptive PSI/RAM-aware build slot scheduler (drop-in cargo-slot v2 replacement)
./bin/bslot status --json
./bin/bslot -- cargo build --release

# Deduplicate 14 MiB ANSI/JSONL logs, map 13-language code skeletons, or inspect Git cleanly
./bin/blog build.log --top 15 --min-level warn
./bin/bmap ./tools --focus random_sip_key --json
./bin/bgit -C /path/to/repo snap --assert-clean --changed-hunks main..HEAD --ext .blood --json

# Zero-FFI SQLite snapshot, lockfile dependency why-chain, and zero-leak .env drift
./bin/bsql snap app.db --json
./bin/bdeps why Cargo.lock app serde --mermaid | ./bin/bmermaid check -
./bin/benv diff .env .env.example --json
```

<details>
<summary>More copy-pasteable recipes (bjsonl, bpty, bwatch, byq, bxml, bimg, bbin, barc, bdoc)</summary>

```sh
# Streaming bounded-memory JSONL / NDJSON schema, top values, slice, and transcript telemetry audit
./bin/bjsonl schema events.jsonl --sample 500 --json
./bin/bjsonl top events.jsonl --field level --top 10 --json
./bin/bjsonl audit transcript.jsonl --json

# Lockfile blast radius, SemVer dups, and Tarjan cycles
./bin/bdeps summary Cargo.lock --json
./bin/bdeps impact package.lock bcore --json
./bin/bdeps cycles package-lock.json --json

# Headless PTY + VT500 interactive runner (hard timeout ceiling 60s, sanitized output, zero orphans)
./bin/bpty run --timeout 5000 --send 'hello\n' --wait 'got:hello' --json -- /bin/sh -c 'read x; echo got:$x'

# Bounded one-shot filesystem waiter (debounce coalescing, .gitignore support, explicit overflow)
./bin/bwatch --timeout 5000 --debounce 50 --json ./src

# Cargo / Blood compiler NDJSON diagnostics and SQLite schema+row diff / bounded query
cargo check --message-format=json 2>&1 | ./bin/blog diagnostics --top 20 --json
./bin/bsql diff old.db new.db --json
./bin/bsql query app.db "SELECT * FROM events" --max-rows 50 --max-cell 120 --json

# Streaming XML stats, YAML merge-bomb validation, and Compose service projection
./bin/bxml stats feed.xml --json
./bin/byq check --strict config.yaml --json
./bin/byq services docker-compose.yml --json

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

</details>

## Uniform CLI contract

Every one of the 24 binaries enforces the same non-interactive contract:

- **Version metadata:** `-V`, `--version`, and `--version --json` (`{"name":"...","version":"0.4.0","blood":"0.0.28","impl":"blood","arch":"..."}`)
- **Output budgets:** `--lines N`, `--max-bytes N`, `--quiet` (note: `-q` in `bimg` remains `--quality`; `--quiet` is long-form everywhere), and explicit `"truncated": true|false` in JSON envelopes without slicing valid JSON mid-object
- **Unified JSON errors:** single-line `{"ok":false,"code":"...","message":"...","path":...}` on `stdout` (keeping `stderr` empty) for CLI/usage/TTY/I-O/parse failures while preserving existing domain JSON reports (`benv`, `bdiff`, `bsql`, `barc`, `blog`)
- **Option & stream hygiene:** uniform `--` option termination, `--json=true|false` validation, non-TTY stdin guards, `inspect`/`info` aliases (`bsql`, `bpdf`, `bparq`, `bimg`, `bgguf`, `bbin`, `barc`, `bjsonl`, `bdeps`), and clean `EPIPE` exit

## Tools

All 24 binaries are standalone Blood executables (`0` `.Net` across all 24 binaries; `.Process` strictly confined to `bpty` and `bslot`; `.Clock` strictly confined to `bsql`, `bpty`, `bslot`, `bwatch`, and `bmcp`).

### Meta, MCP & Discovery
| Binary | Size | Purpose | Subcommands / Flags |
| :--- | ---: | :--- | :--- |
| **`busyblood`** | 294 KB | Self-contained discovery, cheatsheet, and extension/topic router (`caps: [.Env, .Stdio]`) | `--cheatsheet`, `--list`, `for <ext\|topic>` |
| **`bmcp`** | 7.57 MB | Read-only capability-confined pure-Blood MCP JSON-RPC 2.0 stdio server (`7` in-process tools, zero `.Net`/`.Process`) | `--root`, `--list-tools`, `--max-bytes` |

### Logs, Code, Dependencies & Git
| Binary | Size | Purpose | Subcommands / Flags |
| :--- | ---: | :--- | :--- |
| **`blog`** | 887 KB | SIMD ANSI strip, log deduplication, Cargo + Blood NDJSON diagnostics | `triage`, `strip`, `diagnostics` |
| **`bmap`** | 1.08 MB | Parallel 13-language `.gitignore`-aware skeleton, stats & symbol-scoped search | `[PATH]`, `--stats`, `--focus`, `--pub-only` |
| **`bgit`** | 1.36 MB | Read-only fail-closed Git & worktree snapshotter (`--assert-clean`, `--changed-hunks`, `--porcelain`) | `snap`, `status`, `log`, `diff` |
| **`bdiff`** | 406 KB | Mmap structured unified diff, JSON stats (`--stat`, `--porcelain`) & metadata-first check | `diff`, `stat`, `check` |
| **`bdeps`** | 997 KB | Cargo/Blood/npm lockfile dependency graph, why-chain, blast radius, SemVer dups & Tarjan cycles | `summary`/`info`/`inspect`, `why`, `impact`, `dups`, `cycles` |
| **`bpoly`** | 1.16 MB | Parallel Blood polyfill graduation auditor, offline library SHA-256 hash-parity verifier & workspace capability auditor | `scan`, `parity`, `caps` |

### Structured Data & Databases
| Binary | Size | Purpose | Subcommands / Flags |
| :--- | ---: | :--- | :--- |
| **`bjsonl`** | 652 KB | Streaming bounded-memory JSONL/NDJSON schema, top values, slice & transcript telemetry audit | `schema`/`info`/`inspect`, `top`, `slice`, `audit` |
| **`bsql`** | 4.41 MB | Zero-FFI read-only SQLite 3 + WAL inspector, snapshot, schema/row diff & query | `info`/`inspect`, `snap`, `diff`, `tables`, `schema`, `query` |
| **`byq`** | 651 KB | YAML 1.2.2 -> JSON, path queries, merge-bomb guard & Compose services (`--top 20`, `--only-issues`, `--all`) | `json`, `get`, `keys`, `docs`, `check`, `services` |
| **`bxml`** | 420 KB | Streaming XML 1.0 (+ fragment) -> JSON, tag/path/attr query, text & stats | `json`, `query`, `text`, `stats` |
| **`bparq`** | 871 KB | Zero-copy mmap Apache Parquet schema, footer O(RG) stats & 128-bit sum | `info`/`inspect`, `schema`, `rowgroups`, `stats`, `sum` |
| **`bgguf`** | 433 KB | Single-pass mmap GGUF v2/v3 inspector & VRAM / KV-cache fit calculator | `info`/`inspect`, `kv`, `tensors` |

### Interactive Automation, Watching & Scheduling
| Binary | Size | Purpose | Subcommands / Flags |
| :--- | ---: | :--- | :--- |
| **`bpty`** | 1.44 MB | Headless PTY + VT500 runner with hard 60s timeout ceiling, ANSI sanitization & zero orphans | `run`, `--timeout`, `--send`, `--wait`, `--propagate-exit` |
| **`bwatch`** | 652 KB | Bounded one-shot filesystem waiter with debounce coalescing, `.gitignore` & overflow reporting | `--once`, `--timeout`, `--debounce`, `--ignore`, `--no-gitignore` |
| **`bslot`** | 935 KB | Adaptive Linux PSI/RAM-aware bucketed build slot scheduler & drop-in `cargo-slot` v2 (`systemd-run` cgroup v2 + fallback reaper) | `status`, `run`, `<CMD> [ARGS...]`, `--bucket`, `--ram-mb`, `--jobs` |

### Security, Binaries & Archives
| Binary | Size | Purpose | Subcommands / Flags |
| :--- | ---: | :--- | :--- |
| **`benv`** | 843 KB | Zero-leak `.env` & TOML schema/shape/drift auditor (`--top 20`, `--only-issues`, `--all`) | `check`, `diff`, `layers` |
| **`barc`** | 828 KB | Read-only streaming `tar`/`tar.gz`/`tar.zst`/`zip` inspector, security audit & bounded `cat` | `inspect`/`info`, `audit`, `cat` |
| **`bbin`** | 557 KB | Zero-FFI ELF64 / PE32+ / Mach-O 64 / AR ABI, GLIBC, RELR & ISA auditor | `inspect`/`info`, `check`, `compare` |

### Docs, Diagrams & Media
| Binary | Size | Purpose | Subcommands / Flags |
| :--- | ---: | :--- | :--- |
| **`bdoc`** | 702 KB | GFM Markdown TOC, surgical section slicer, table extractor & offline link check | `toc`, `slice`, `tables`, `check` |
| **`bpdf`** | 620 KB | Mmap PDF metadata, page-range text, SIMD grep, split & merge | `info`/`inspect`, `text`, `grep`, `split`, `merge` |
| **`bmermaid`** | 1.59 MB | Parallel Mermaid flowchart/sequence/state -> static SVG 1.1 renderer (`--deterministic`) | `check`, `render`, `extract-md` |
| **`bimg`** | 2.24 MB | Mmap image `info`/`dims`, pixel `diff`, `sheet`, WCAG `contrast`, `resize`, `convert` (`--deterministic`) | `info`/`inspect`, `dims`, `diff`, `sheet`, `contrast`, `resize`, `convert` |

## Libraries

Sixteen zero-FFI backend workspace libraries under [`libs/`](libs/) plus one pure UI token and motion library under the separate zero-GPU workspace [`libs-ui/`](libs-ui/) - also published standalone (alongside `bui_motion` and `bui_fx`) with copy-pasteable `.Git` recipes at **[`trykA123/bloodykit`](https://github.com/trykA123/bloodykit)**. All 16 backend packages are `.Git`-importable and verified end-to-end by [`scripts/test-git-libs.sh`](scripts/test-git-libs.sh):

| Package | `caps` | What it provides |
| :--- | :--- | :--- |
| [`libs/bcore`](libs/bcore) | `[]` | Pull-based `ArgCursor` CLI parser, `--version`, `OutputBudget`, `ScanStatus`, `cap_utf8`, `io_err` mapper |
| [`libs/bjson`](libs/bjson) | `[]` | Streaming `PrettyJson`, unified lossy-UTF-8 `quote_bytes_lossy`, strict RFC 8259 duplicate-key parser, canonical sorted-key JSON emitter, `CliErrorJson` / `ErrorJson` |
| [`libs/bcrypto`](libs/bcrypto) | `[]` | FIPS 180-4 SHA-256, RFC 2104 HMAC-SHA256, constant-time `ct_eq`, deterministic SplitMix64 & Xoshiro256** PRNG |
| [`libs/bstats`](libs/bstats) | `[]` | Lanczos `ln_gamma`, Lentz incomplete beta, Clopper-Pearson upper bound, paired task-cluster bootstrap, exact/MC sign-flip test, Holm-Bonferroni FWER step-down |
| [`libs/bsched`](libs/bsched) | `[]` | Fail-closed integer-bp Linux `/proc/pressure/{memory,cpu}` & `/proc/meminfo` parsers, `Bucket` classifier, 2D CPU+RAM `BudgetState`, adaptive job & cgroup `MemoryHigh` scaling |
| [`libs/bseed`](libs/bseed) | `[.Random]` | Fail-closed OS-entropy `random_sip_key()` and `secure_map` (HashDoS protection) |
| [`libs/bio`](libs/bio) | `[.Fs, .Stdio]` | Bounded fd/mmap readers with 0-byte `/proc/*` fallback, broken-pipe-safe stdout, TTY/stdin guards |
| [`libs/blex`](libs/blex) | `[]` | Polyglot comment/string state-machine lexer (10+ languages), scoped Rust `#[cfg(test)]` exclusion, exact NBNC LOC counter |
| [`libs/bwalk`](libs/bwalk) | `[.Fs]` | Deterministic sorted symlink-safe repo walker, `resolve_confined`, linear-time fnmatch globs, language/test classifiers, `O_NOFOLLOW` bounded reads |
| [`libs/basync`](libs/basync) | `[.Fs, .Scheduler]` | Tokio-style `Notify`, `Oneshot`, `Watch`, `Broadcast`, writer-preferring `RwLock`, `Gate`, `OnceCell`, and ABA-safe non-blocking `Poll` + `Waker` + `TimerHeap` `Reactor` |
| [`libs/bmotion`](libs/bmotion) | `[]` | Fixed-substep spring physics, liquid springs with capped overshoot and exact zero-frame rest snap, motion presets, reduced-motion snap, gooey bridges |
| [`libs/bhtml`](libs/bhtml) | `[]` | Bounded HTML entity decoding (named/decimal/hex rejecting NUL/surrogates/out-of-range) and bounded tag/attribute scanning with comment/script/style skipping |
| [`libs/burl`](libs/burl) | `[]` | WHATWG URL parsing, IPv4/IPv6 canonicalization, RFC 3492 IDNA Punycode, dot-segment normalization, relative URL resolution, tuple `Origin`, percent codecs, and omnibox classification |
| [`libs/bnet`](libs/bnet) | `[]` | Fail-closed public hostname and IPv4/IPv6 SSRF guards, raster magic validation rejecting SVG/HTML/XML/polyglots, bounded 16 KiB `<head>` icon href extraction, HTTP/1.1 + chunked parsing, and SSRF-safe redirect-hop validation |
| [`libs/badblock`](libs/badblock) | `[]` | Pure ABP/EasyList parsing, WebKit `ContentRuleList` JSON compilation with regex safety checks, and fast domain-index host matching |
| [`libs/btest`](libs/btest) | `[]` (`test_deps` only) | Deterministic `test_sip_key()`, `FailingRandom`, `TtyStdio` fakes (0 bytes in release binaries) |
| [`libs-ui/bui_tokens`](libs-ui/bui_tokens) | `[]` (companion workspace) | Night/Day `Palette` (sRGB + IEC 61966-2-1 linear-light `RgbaLinear`), opaque dividers, WCAG `contrast_ratio`, 16-color `AnsiPalette`, spacing/radius/type scales, interruptible springs, zero-frames-at-rest `FrameClock` |

See [`libs/INDEX.md`](libs/INDEX.md), [`libs-ui/INDEX.md`](libs-ui/INDEX.md), and [`libs/POLYFILLS.md`](libs/POLYFILLS.md) for API catalogs and Blood `0.0.28` polyfill graduation checklists.

## Capability confinement

Blood lets every package declare exact compile-time capabilities. In `busyblood`:

- **40 / 40** root workspace manifests (`24` tools + `16` backend libs) plus `libs-ui/bui_tokens` declare exact single `caps: [...]` and narrow `Dep.caps` subset ceilings
- **`busyblood`** itself is confined to `caps: [.Env, .Stdio]` (zero `.Fs`, zero `.Net`, zero `.Process`)
- **0** packages grant `.Net` across all 24 binaries and 17 workspace libraries
- **`.Process`** is permitted strictly on `tools/bpty` and `tools/bslot` (zero other tools or libs)
- **`.Clock`** is permitted strictly on `tools/bpty`, `tools/bslot`, `tools/bwatch`, `tools/bsql`, and `tools/bmcp`
- **FFI hygiene**: zero `ffi:`/`allow_ffi` in `libs/*` or `libs-ui/*`; zero C source files in `busyblood`; at most empty `ffi: Ffi {}` on `bpty`/`bwatch` for `std.os.Libc`; `allow_ffi: true` strictly allowlisted to locked upstream `.Blood` packages (`diff`, `walk`, `git`, `pty`, `watch`)
- **0** production files call `provide { std.sys.Host }`

<details>
<summary>Verification & ratchet proof summary (392 tests, 249 cap checks, 16/16 .Git libs, 248 ratchet checks, 281 conformance checks)</summary>

| Gate | Command | Verified Result |
| :--- | :--- | :--- |
| **Root Type-check, Lint & Tests** | `blood --frozen check && blood lint && blood test` | `385 / 385` passed, `0` lint findings |
| **UI Companion Workspace** | `(cd libs-ui && blood check && blood lint && blood test)` | `7 / 7` passed, `0` lint findings |
| **Capability & Negative Proofs** | `sh scripts/verify-caps.sh` | `249 / 249` checks across `40 / 40` manifests, including negative `blood check` rejections of `.Fs`, `.Net`, `.Process` |
| **External `.Git` Library Proof** | `sh scripts/test-git-libs.sh` | `16 / 16` backend `.Git` deps + standalone transitive `bio`, `bstats`, & `bnet` lock, check, lint (`0`), and test |
| **Binary Ratchet Gate** | `sh scripts/bench/ratchet-check.sh ./bin` | `248 / 248` checks (`30.1 MiB` / `31.6 MB` combined footprint, `--version --json`, security & adversarial vectors) |
| **CLI Conformance Suite** | `sh scripts/conformance-check.sh ./bin` | `281 / 281` checks across all 24 binaries |

</details>

## Benchmarks

Selected highlights measured on Intel Core Ultra 5 245K pinned to P-core 0 (`taskset -c 0`, `scorecard.ts` / `hyperfine 2.0.0`, Blood `v0.0.28` `#de7e0ab5`, store vintage `#b6a0044a`):

| Workload | Tool | Median (ms) | p95 (ms) | Peak RSS | Notes |
| :--- | :--- | ---: | ---: | ---: | :--- |
| 14 MiB ANSI+JSONL log triage | `blog` | **32.01** | 32.34 | 17.1 MiB | 99.91% approx-BPE drop vs raw (5.84x faster than tuned pipeline; single-core pinned) |
| 401-line agent transcript audit | `bjsonl` | **2.05** | 2.11 | 4.5 MiB | 98.52% approx-BPE drop vs raw, bounded streaming |
| 64-pkg Cargo.lock why-chain | `bdeps` | **1.63** | 1.67 | 4.4 MiB | **13.53x faster** than `python3 tomllib` BFS |
| Interactive PTY + VT500 screen | `bpty` | **2.85** | 2.90 | 4.5 MiB | **7.71x faster** than `python3 pty`, 0 orphans (`ESRCH` verified) |
| 9.6 MiB XML element stats | `bxml` | **11.92** | 12.27 | 4.4 MiB | **13.16x faster** than raw `xmllint` (76.68x faster than `xq`) |
| 50k-row SQLite DB snapshot | `bsql` | **2.51** | 2.59 | 7.9 MiB | Header + schema + counts + samples in 1 call (0 FFI) |
| 3.07 MiB (50k-line) file diff stat | `bdiff` | **2.81** | 3.01 | 9.7 MiB | 99.74% approx-BPE drop vs `diff -u` (4.70x faster) |
| 32 MiB GGUF model header | `bgguf` | **1.56** | 1.75 | 4.5 MiB | Zero-copy mmap metadata inspection (98.09% token drop) |
| 2.8 MiB Parquet footer stats | `bparq` | **1.55** | 1.60 | 4.4 MiB | Exact O(RG) footer fast-path (97.47% token drop) |
| 202-service Compose graph | `byq` | **1.75** | 1.78 | 4.5 MiB | 90.33% token drop vs `yq` pipeline (32.81x faster), 0/0 secret leaks |
| 200-page PDF SIMD grep | `bpdf` | **2.11** | 2.16 | 4.4 MiB | **41.45x faster** than `pdftotext` (99.97% token drop) |
| ELF64/AR ABI & ISA check | `bbin` | **1.51** | 1.61 | 4.5 MiB | Full GLIBC/RELR/ISA audit (98.44% token drop vs `readelf -aW`) |

Full 37-workload suite (`1.0157x` geomean vs `v0.3.0` Blood `0.0.26`), 25-workflow 4-axis scorecard (`25.41x` vs raw, `15.19x` vs strong, `99.84%` token drop, `100%` recall/precision), and methodology live in [BENCHMARKS.md](BENCHMARKS.md), [DESIGN_PRINCIPLES.md](DESIGN_PRINCIPLES.md), and [PROJECT_GOALS.md](PROJECT_GOALS.md).

## Limitations

- **Blood `v0.0.28` target**: Blood is pre-alpha; future compiler releases may adjust standard library APIs.
- **Read-only by design**: Inspection tools (`bsql`, `bgit`, `barc`, `benv`, `bbin`, `bjsonl`, `bdeps`, `bwatch`) never mutate target repositories, databases, lockfiles, or archives.

## License

[MIT](LICENSE)
