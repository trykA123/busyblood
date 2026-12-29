<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/busyblood-banner-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="docs/assets/busyblood-banner-light.svg">
  <img src="docs/assets/busyblood-banner-dark.svg" alt="busyblood" width="560">
</picture>

**The BusyBox of native CLIs for AI agents.**<br>
16 capability-confined binaries and 7 zero-FFI libraries written in **100% pure [Blood](https://blood-lang.org)**.

<p>
  <a href="LICENSE"><img alt="MIT License" src="https://img.shields.io/badge/license-MIT-18181b?style=flat-square"></a>
  <a href="https://blood-lang.org"><img alt="Blood v0.0.26" src="https://img.shields.io/badge/blood-v0.0.26-dc2626?style=flat-square"></a>
  <img alt="100% Pure Blood" src="https://img.shields.io/badge/100%25-pure_Blood-dc2626?style=flat-square">
  <img alt="16 Native CLIs" src="https://img.shields.io/badge/tools-16_native_CLIs-18181b?style=flat-square">
  <img alt="Zero Net or Process Caps" src="https://img.shields.io/badge/caps-zero_.Net_%2F_.Process-18181b?style=flat-square">
</p>

[Get started](#get-started) · [Why busyblood](#why-busyblood) · [Tools](#tools) · [Libraries](#libraries) · [Capabilities](#capability-confinement) · [Benchmarks](#benchmarks) · [Limitations](#limitations)

</div>

---

> [!NOTE]
> Written for Blood `v0.0.26` (pre-alpha). All **16 binaries** and **7 workspace libraries** are **100% pure Blood** with zero C files, zero FFI, zero runtime dependencies, and compile-time capability confinement on every package.

## Why busyblood?

Coding agents waste most of their context window dumping raw logs, multi-megabyte YAML/XML/JSON files, SQLite tables, or archives through generic UNIX pipes (`cat`, `rg`, `jq`, `tar`, `sqlite3`).

`busyblood` replaces those multi-command dumps with **16 single-shot, non-interactive, fail-closed native binaries**. Every executable returns compact text or `--json` designed to answer the next engineering question in one call without flooding the prompt.

```text
Workload                        Raw / classic CLI              busyblood (single shot)
------------------------------------------------------------------------------------------------
14 MiB ANSI + JSONL build log   cat / rg  (~3.8M tokens)       blog triage       -> 12 lines  (3.6 ms)
9.6 MiB XML document stats      xmllint   (75.6 ms, 112 MiB)   bxml stats --json -> 4.5 MiB   (6.8 ms)
50k-row SQLite DB orientation   sqlite3 .schema + 4 queries    bsql snap --json  -> 1 call    (1.0 ms)
202-service Docker Compose      cat / yq  (leaks env values)   byq services      -> 0 leaks   (0.5 ms)
80 MiB .zip security audit      unzip -l  (no Zip-Slip check)  barc audit --json -> 2.7 MiB   (0.5 ms)
.env vs .env.example drift      diff -u   (leaks secrets!)     benv diff --json  -> 0 leaks   (0.4 ms)
```

Across **21 head-to-head agent workflows** ([BENCHMARKS.md](BENCHMARKS.md)):
- **99.63%** aggregate estimated token reduction vs raw commands (**97.38%** paired median vs raw; **99.94%** on heavy payloads `>= 64 KiB`; **59.98%** aggregate vs tuned shell pipelines)
- **53.9x** aggregate speedup vs raw workflows (**33.4x** vs tuned shell pipelines)
- **100%** ground-truth recall and **100%** zero-leak precision
- **16.5 MB** combined disk footprint for all 16 pure-Blood release binaries (`204/204` tests, `0` lint findings)

## Get started

Requires only [Blood `v0.0.26`](https://blood-lang.org) (no C compiler, no FFI, no runtime dependencies):

```sh
git clone https://github.com/trykA123/busyblood.git && cd busyblood

# 1. Type-check, lint, test (204 tests), and verify compile-time capability confinement (134 checks)
blood check && blood lint && blood test
sh scripts/verify-caps.sh

# 2. Build all 16 pure-Blood release binaries into ./bin/
sh scripts/build-all.sh

# 3. Optionally symlink into ~/.local/bin (never shadows system coreutils)
sh scripts/build-all.sh --install
```

Run the permanent 150-check binary-size, security, and adversarial ratchet gate (~156 ms):

```sh
sh scripts/bench/ratchet-check.sh ./bin
```

## Quick examples

```sh
# Deduplicate 14 MiB ANSI/JSONL logs (~3.6 ms) or Cargo / Blood compiler NDJSON diagnostics
./bin/blog build.log --top 15 --min-level warn
cargo check --message-format=json 2>&1 | ./bin/blog diagnostics --top 20 --json

# Map 13-language code skeletons or search literals grouped by enclosing symbol
./bin/bmap ./tools --stats
./bin/bmap ./tools --focus random_sip_key --json

# One-shot SQLite orientation, structural schema+row diff, and UTF-8-safe byte-capped queries (zero FFI)
./bin/bsql snap app.db --json
./bin/bsql diff old.db new.db --json
./bin/bsql query app.db "SELECT * FROM events" --max-rows 50 --max-cell 120 --json

# Zero-leak .env / TOML drift and Docker Compose service projection
./bin/benv diff .env .env.example --json
./bin/byq services docker-compose.yml --json

# Streaming XML stats (11x faster than libxml2 xmllint) and YAML merge-bomb validation
./bin/bxml stats feed.xml --json
./bin/byq check --strict config.yaml --json

# Audit ELF64/PE/Mach-O/AR portability, archives (Zip-Slip / bombs), and Markdown links
./bin/bbin check ./bin/bdiff --no-relr --no-home-paths --json
./bin/barc audit release.tar.gz --json
./bin/bdoc slice README.md --section get-started
```

## Tools

All 16 binaries are standalone pure-Blood executables supporting `--json`, uniform `--` option termination, `--json=true|false`, non-TTY stdin guards, and clean `EPIPE` exit.

### Logs, Code & Git
| Binary | Size | Purpose | Subcommands / Flags |
| :--- | ---: | :--- | :--- |
| **`blog`** | 868 KB | SIMD ANSI strip, log deduplication, Cargo + Blood NDJSON diagnostics | `triage`, `strip`, `diagnostics` |
| **`bmap`** | 1.00 MB | Parallel 13-language `.gitignore`-aware skeleton, stats & symbol-scoped search | `[PATH]`, `--stats`, `--focus`, `--pub-only` |
| **`bgit`** | 1.04 MB | Read-only Git & linked worktree snapshotter (zero `git` subprocesses) | `snap`, `status`, `log`, `worktrees` |
| **`bdiff`** | 356 KB | Mmap structured unified diff, JSON stats & metadata-first check | `diff`, `stat`, `check` |

### Structured Data & Databases
| Binary | Size | Purpose | Subcommands / Flags |
| :--- | ---: | :--- | :--- |
| **`bsql`** | 4.35 MB | Zero-FFI read-only SQLite 3 + WAL inspector, snapshot, schema/row diff & query | `info`, `snap`, `diff`, `tables`, `schema`, `query` |
| **`byq`** | 610 KB | YAML 1.2.2 -> JSON, path queries, merge-bomb guard & Compose services | `json`, `get`, `keys`, `docs`, `check`, `services` |
| **`bxml`** | 412 KB | Streaming XML 1.0 (+ fragment) -> JSON, tag/path/attr query, text & stats | `json`, `query`, `text`, `stats` |
| **`bparq`** | 827 KB | Zero-copy mmap Apache Parquet schema, footer O(RG) stats & 128-bit sum | `info`, `schema`, `rowgroups`, `stats`, `sum` |
| **`bgguf`** | 406 KB | Single-pass mmap GGUF v2/v3 inspector & VRAM / KV-cache fit calculator | `info`, `kv`, `tensors` |

### Security, Binaries & Archives
| Binary | Size | Purpose | Subcommands / Flags |
| :--- | ---: | :--- | :--- |
| **`benv`** | 761 KB | Zero-leak `.env` & TOML schema/shape/drift auditor (never prints values) | `check`, `diff`, `layers` |
| **`barc`** | 748 KB | Read-only streaming `tar`/`tar.gz`/`tar.zst`/`zip` inspector & security audit | `inspect`, `audit` |
| **`bbin`** | 532 KB | Zero-FFI ELF64 / PE32+ / Mach-O 64 / AR ABI, GLIBC, RELR & ISA auditor | `inspect`, `check`, `compare` |

### Docs, Diagrams & Media
| Binary | Size | Purpose | Subcommands / Flags |
| :--- | ---: | :--- | :--- |
| **`bdoc`** | 657 KB | GFM Markdown TOC, surgical section slicer, table extractor & offline link check | `toc`, `slice`, `tables`, `check` |
| **`bpdf`** | 580 KB | Mmap PDF metadata, page-range text, SIMD grep, split & merge | `info`, `text`, `grep`, `split`, `merge` |
| **`bmermaid`** | 1.43 MB | Parallel Mermaid flowchart/sequence/state -> static SVG 1.1 renderer | `check`, `render`, `extract-md` |
| **`bimg`** | 1.94 MB | Mmap image info, Lanczos/Bilinear resize, format convert & fail-closed SVG 1.1 | `info`, `resize`, `convert` |

## Libraries

Seven layered workspace packages under [`libs/`](libs/) with zero domain dependencies, zero FFI, and strict capability ceilings:

| Package | `caps` | What it provides |
| :--- | :--- | :--- |
| [`libs/bcore`](libs/bcore) | `[]` | Pull-based `ArgCursor` CLI parser, `ScanStatus`, `cap_utf8`, human size/duration formatters, `io_err` mapper |
| [`libs/bjson`](libs/bjson) | `[]` | Streaming `PrettyJson`, unified lossy-UTF-8 `quote_bytes_lossy`, structured `ErrorJson` |
| [`libs/bseed`](libs/bseed) | `[.Random]` | Fail-closed OS-entropy `random_sip_key()` and `secure_map` (HashDoS protection) |
| [`libs/bstdio`](libs/bstdio) | `[.Stdio]` | Broken-pipe-safe stdout writers, TTY detection, bounded stdin reader |
| [`libs/bfile`](libs/bfile) | `[.Fs]` | Bounded fd/mmap readers with 0-byte `/proc/*` fallback |
| [`libs/binput`](libs/binput) | `[.Fs, .Stdio]` | Unified file-or-stdin mmap opener composing `bfile` + `bstdio` |
| [`libs/btest`](libs/btest) | `[]` (`test_deps` only) | Deterministic `test_sip_key()`, `FailingRandom`, `TtyStdio` fakes (0 bytes in release binaries) |

## Capability confinement

Blood lets every package declare exact compile-time capabilities. In `busyblood`:

- **23 / 23** workspace manifests declare exact single `caps: [...]` and narrow `Dep.caps` subset ceilings
- **0** packages grant `.Net` or `.Process` (no tool can open a socket or spawn a shell)
- **0** production files call `provide { std.sys.Host }`
- **Fail-closed OS randomness**: every `SecureMap` hash seed comes from `bseed.random_sip_key()?` with zero silent deterministic fallbacks

```blood
Package {
    name: "benv"
    version: "0.1.0"
    caps: [.Env, .Fs, .Stdio]
    deps: [
        Dep { name: "bcore",  source: .Path { path: "../../libs/bcore" },  caps: [] }
        Dep { name: "bjson",  source: .Path { path: "../../libs/bjson" },  caps: [] }
        Dep { name: "bfile",  source: .Path { path: "../../libs/bfile" },  caps: [.Fs] }
        Dep { name: "bstdio", source: .Path { path: "../../libs/bstdio" }, caps: [.Stdio] }
    ]
}
```

Run `sh scripts/verify-caps.sh` to run all **134 checks** including negative `blood check` compilation proofs confirming unauthorized `.Fs` or `.Net` access is rejected by the compiler.

## Benchmarks

Selected highlights measured on Intel Core Ultra 5 245K (`hyperfine 2.0.0`, 100% pure Blood `v0.0.26`):

| Workload | Tool | Mean (ms) | p95 (ms) | Throughput | Peak RSS | Notes |
| :--- | :--- | ---: | ---: | ---: | ---: | :--- |
| 14 MiB ANSI+JSONL log triage | `blog` | **3.62** | 4.85 | 3,831 MiB/s | 18.1 MiB | 99.91% token drop vs raw |
| 9.6 MiB XML element stats | `bxml` | **6.84** | 8.92 | 1,392 MiB/s | 4.5 MiB | **11x faster** & **25x less RAM** than `xmllint` (`libxml2`) |
| 50k-row SQLite DB snapshot | `bsql` | **1.03** | 1.11 | 1,207 MiB/s | 7.6 MiB | Header + schema + counts + samples in 1 call (0 FFI) |
| 4 MiB unified diff stat | `bdiff` | **1.22** | 1.42 | 3,247 MiB/s | 11.4 MiB | 99.78% token drop vs `diff -u` |
| 32 MiB GGUF model header | `bgguf` | **0.39** | 0.42 | 83,889 MiB/s* | 4.4 MiB | Zero-copy mmap metadata inspection |
| 2.8 MiB Parquet footer stats | `bparq` | **0.35** | 0.40 | 7,806 MiB/s* | 4.2 MiB | Exact O(RG) footer fast-path |
| 202-service Compose graph | `byq` | **0.52** | 0.56 | 103 MiB/s | 4.5 MiB | 0/0 secret env values leaked |
| 200-page PDF SIMD grep | `bpdf` | **0.80** | 1.08 | 1,049 MiB/s | 4.4 MiB | 37.6x faster than `pdftotext \| rg` |
| ELF64/AR ABI & ISA check | `bbin` | **0.33** | 0.36 | 1,015 MiB/s | 4.4 MiB | Full GLIBC/RELR/ISA audit |

*\*Effective file-size metadata throughput (`total_file_bytes / elapsed_s`) via zero-copy `mmap` without reading tensor weights or decompressing data pages.*

Full 37-workload suite, 21-workflow 4-axis scorecard, and methodology live in [BENCHMARKS.md](BENCHMARKS.md), [DESIGN_PRINCIPLES.md](DESIGN_PRINCIPLES.md), and [PROJECT_GOALS.md](PROJECT_GOALS.md).

## Limitations

- **Blood `v0.0.26` target**: Blood is pre-alpha; future compiler releases may adjust standard library APIs.
- **Standalone `.Git` library imports**: Leaf libraries (`bcore`, `bjson`, `bseed`) can be imported standalone via `.Git`; layered adapters (`bfile`, `bstdio`, `binput`) currently require workspace `.Path` dependencies due to Blood `v0.0.26` lockfile rules on nested relative paths.
- **Read-only by design**: Inspection tools (`bsql`, `bgit`, `barc`, `benv`, `bbin`) never mutate target repositories, databases, or archives.

## License

[MIT](LICENSE)
