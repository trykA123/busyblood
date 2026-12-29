# Design Principles

## Context & Constraints

This workspace is a 100% pure Blood (`v0.0.26`) CLI suite designed for AI agents and developer/DevOps workflows. Every executable is a stateless, deterministic information-reduction interface: it projects, summarizes, validates, or filters local files and streams so an agent gets the exact evidence needed for its next decision without flooding context windows.

Hard constraints governing all libraries and tools in this workspace:

- **Toolchain & Runtime:** 100% pure Blood `v0.0.26` (zero C, zero FFI), zero runtime interpreter dependencies, zero resident daemons.
- **Offline & Local-Only:** Zero network egress (`.Net` is banned across the workspace), zero subprocess spawning (`.Process` is banned across production tools), zero secrets or credentials read/logged into agent output.
- **Cold-Start & Memory Ceilings:** Sub-millisecond to low-millisecond cold `mmap` startup, bounded stream caps (`<= 128 MiB` default for non-regular streams/pseudo-files), strict per-binary size ratchets in `scripts/bench/ratchet-check.sh`.
- **Pre-Alpha Cryptography Guardrail:** Upstream Blood `v0.0.26` explicitly marks `std.crypto`, BLAKE3 in `std.hash`, `pkg/tls`, `pkg/jwt`, and asymmetric crypto packages as unaudited pre-alpha. Defensive SipHash seeding for `std.SecureMap` is permitted; production authentication, encryption, signing, and TLS networking are prohibited.

## Ranked Principles

| Rank | Principle | Concrete Failure Mode Prevented | Mechanical Check / Review Gate |
| :--- | :--- | :--- | :--- |
| 1 | **Boundary discipline and least-privilege authority** | A pure formatter or JSON encoder silently acquiring `.Fs`, `.Net`, or `.Process` access; a workspace manifest defaulting to unrestricted host authority. | 100% of `libs/*/package.blood` and `tools/*/package.blood` declare explicit `caps: [...]`; zero `provide { std.sys.Host }` in production `main.blood`; `scripts/verify-caps.sh` compiles negative tests proving unauthorized `.Fs` in `caps: []` and `.Net` in `[.Env, .Fs, .Stdio]` fail `blood check`. |
| 2 | **Subtract before adding** | Building parallel standard-library clones (`bytes_eq`, `trim_ascii`, manual hex), re-implementing upstream Blood `apps/*` CLIs (`bgrep`, `bfd`, `bjq`, `btoml`, `bcsv`), or creating monolithic umbrella libraries. | Audit pinned Blood `std` and `apps/*` before adding helpers or tools; consolidate intra-tool subcommand option structs first; track duplicate LOC and net production LOC deltas. |
| 3 | **Model outcomes and domain invariants explicitly** | Capped scans (`bmap --max-files 0`), unreadable sidecar files (`bsql` WAL stat errors), or partial results looking identical to valid empty zero results. | Algebraic `bcore.ScanStatus` (`Complete`, `Truncated`, `Incomplete`); explicit `"complete"`, `"truncated"`, `"searched_files"`, `"skipped_files"` JSON fields; structured WAL status in `bsql info`. |
| 4 | **Fail closed on ambiguity and missing entropy** | Production HashDoS maps silently falling back to deterministic `test_sip_key()`; missing benchmark receipts passing release gates; malformed flags silently enabling unintended modes (`bmap --json=false`). | `bseed.random_sip_key()` fails closed with `std.os.Errno` and is verified via `btest.FailingRandom` unit tests in every consumer (`blog`, `byq`, `bxml`, `bsql`); `btest` is `test_deps`-only (0 production bytes); uniform `--` termination and boolean flag validation across all 12 tools. |
| 5 | **Prove every guarantee mechanically** | Prose claims about safety, parity, performance, or token reduction drifting from reality. | `blood check`, `blood lint`, `blood test`, `sh scripts/verify-caps.sh`, `sh scripts/build-all.sh`, `sh scripts/bench/ratchet-check.sh bin`, and `bun scripts/bench/scorecard.ts bin`. |
| 6 | **Keep reversible and irreversible choices separate** | Locking into unstable internal layouts or premature cross-repo packages while breaking external CLI wire formats. | Freeze CLI flag contracts, exit codes (`0` ok / `1` runtime or diff / `2` usage), JSON schemas, and capability boundaries early; keep internal parsers, option structs, and workspace library splits easy to refactor behind differential tests. |
| 7 | **State explicit Non-Goals and empirical thresholds** | Scope creep into general database shells, headless browsers, persistent daemons, or unverified dependencies. | Every major decision and refused feature is recorded in Explicit Non-Goals and the ADR log below with concrete revisit triggers. |

## Explicit Non-Goals

| Out of Scope | Rationale / Existing Solution | Revisit Trigger |
| :--- | :--- | :--- |
| Re-authoring classic Unix/data CLIs (`bgrep`, `bfd`, `bjq`, `btoml`, `bcsv`, `bmd`, `bdu`, `bsort`, `bwc`, `bsed`, `bawk2`, `blood-loc`) | Already covered by upstream Blood `v0.0.26:apps/*` or mature host tools (`rg`, `fd`, `jq`). | An agent workflow proves a `>= 25%` paired task token win that upstream CLIs cannot cover cleanly. |
| HTTPS, TLS, JWT, signing, or credential-handling CLIs | Upstream Blood `v0.0.26` `packages.md` marks crypto/TLS unaudited pre-alpha; dedicated host web tools own network access. | Upstream Blood reaches audited post-1.0 crypto/TLS maturity with independent security assurance. |
| Resident daemons, persistent semantic indexes, or always-on MCP servers | Cold `mmap` binaries start in `< 1 ms`; daemons add invalidation/lifecycle complexity; always-on MCP schemas impose permanent `L0+L1` context tax. | Repeated-query benchmarks demonstrate amortized latency gains exceeding daemon complexity without `L0+L1` tax. |
| Multi-language Tree-sitter AST CLI (`bast`) or HTML5 DOM scraper (`bhtml`) | Upstream `pkg/tree_sitter` ships no `.bstb` tables or non-JS scanners and `pkg/html` is an escaper without an HTML5 parser. | Upstream ships maintained grammars/parsers passing differential corpus parity. |
| Replacing Pure-Blood `bxml` with C FFI | Pure-Blood `bxml` (`--opt 3 --lto off`, `411 KiB`) parses 9.6 MiB XML in `6.84 ms` (`1,392 MiB/s`, 11x faster than `libxml2` with 25x less RAM) while preserving compile-time memory safety and `caps: [.Env, .Fs, .Stdio, .Random]` confinement. | Only if a multi-gigabyte streaming XML batch workload requires SIMD C beyond Blood's capabilities. |
| Expanding `bsql` into a read-write SQLite shell | `bsql` is a read-only agent inspector; `sqlite3` already exists and `bsql` accounts for ~39% of suite bytes. | Explicit owner requirement for transactional write tooling with separate capability isolation. |
| Monolithic shared umbrella library or domain deps inside `libs/*` | Pulling `git`, `bsqlite`, `image`, `yaml`, `parquet`, or `walk` into shared libraries bloats unrelated binaries and widens authority. | Never for umbrella packages; domain helpers extract only when two independent consumers share an identical stable contract. |

## Architecture Decision Log (ADRs)

Baseline revision for all decisions below: `2c2b80f6ea6373ea45962874a88d0e53239e07c4` (Blood `0.0.26`, `#9278c48e`).

### ADR-01: Retain Separate Standalone Executables
- **Decision:** Ship one focused binary per tool (`blog`, `bmap`, `byq`, etc.) rather than a single multicall binary.
- **Rejected Alternatives:** Single multicall busybox-style binary combining all tools.
- **Trade-offs Accepted:** Aggregate binary footprint (~14.2 MB across 12 tools) is higher than a shared binary, in exchange for minimal per-tool capability ceilings, independent build/size ratchets, and zero cross-tool FFI blast radius.
- **Revisit Trigger:** A multicall prototype cuts total distribution size by `>= 40%` without widening per-command capability isolation or regressing startup latency `> 5%`.

### ADR-02: Shared CLI Flag Contract via Pull-Based `bcore.ArgCursor` (Spike L2)
- **Decision:** Adopt minimal pure pull-based `bcore.ArgCursor` (`caps: []`, byte-loop `split_flag_eq`) across all 12 tools with uniform `--` option termination, uniform `--flag=true|false` boolean parsing (rejecting invalid inline values with `rc=2`), and `reject_flag_value` on `--help=val`.
- **Rejected Alternatives:** Blood `std.cli` (`@derive(cli.Command)` + `std.cli.prescan`) and retaining 12 divergent ad-hoc parsers. Spike L2 empirically measured `@derive(cli.Command)` at `+468` to `+498 KiB` per binary (`+57.8%` to `+143.0%`, failing all binary ratchets and compile-time gates) vs `ArgCursor` at `-6.2 KiB` to `+5.4 KiB` and `-6%` to `-13%` compile time. Replacing `arg.find("=")` with a 5-line byte loop saved an additional ~8 KiB per small binary by avoiding two-way SIMD substring search.
- **Trade-offs Accepted:** Explicit match loops per tool rather than derive macros, preserving legitimate tool-specific flags (such as `bimg resize -h <height>`) while guaranteeing uniform `--` termination, boolean inline flag handling, and exit code `2` on invalid usage.
- **Revisit Trigger:** If a future Blood `std.cli` release drops runtime binary overhead below `<= 8 KiB`/bin and supports attached/inline short flags (`-U=3`) within `<= +5%` compile time.

### ADR-03: Strict Pure vs Effect-Adapter Layering in `libs/*`
- **Decision:** Split shared utilities into narrow, domain-free packages: pure `caps: []` (`bcore`, `bjson`), single-capability adapters (`bseed` `[.Random]`, `bstdio` `[.Stdio]`, `bfile` `[.Fs]`), composed input adapter (`binput` `[.Fs, .Stdio]`), and test-only `btest` (`caps: []`, `test_deps` only).
- **Rejected Alternatives:** Keeping all helpers in one `libs/bcore` package that mixes pure formatting, `Stdio`, `Fs`, and `Random`; pulling domain packages into `libs/*`.
- **Trade-offs Accepted:** Six small workspace packages instead of one, strictly bounded by `<= 1%` / `<= 8 KiB` per-binary size overhead and zero domain/FFI dependencies.
- **Revisit Trigger:** If any split package exceeds `8 KiB` per-binary overhead or `> 5%` clean/incremental compile regression, collapse the offending split.

### ADR-04: Develop Libraries Inside `libs/*` Before Standalone `blood-libs`
- **Decision:** Author, harden, and dogfood all shared libraries inside `blood-agent-tools/libs/*` first. Defer publishing a standalone Git-tagged `blood-libs@v0.1.0` repository until at least two external `v0.0.26` consumers (such as `gantry-blood` and `agy-blood`) pass frozen Git-tag integration tests.
- **Rejected Alternatives:** Immediately splitting a separate Git repo before stabilizing interfaces and upgrading sibling repos from `v0.0.20`/`v0.0.25` to `v0.0.26`.
- **Trade-offs Accepted:** Temporary single-repo home in exchange for atomic refactors, unified `package.lock`, and zero premature cross-repo version churn.
- **Revisit Trigger:** Two external `v0.0.26` consumers validate frozen subfolder imports without vendoring or capability expansion.

#### Phase 5 (`blood-libs@v0.1.0`) Readiness Findings (Empirical Scratch Consumer Probe)

Isolated scratch copies of `gantry-blood` (`v1.2.0`) and `agy-blood` (`v0.1.0`) plus a minimal standalone consumer were probed under Blood `v0.0.26` (`#9278c48e`, zero edits to real sibling repositories):

1. **Shared-Workspace `.Path` Imports (PASS):**
   - Wiring `libs/{bcore,bjson,bfile,bstdio}` via `.Path { path: "..." }` passes `blood check` cleanly (`rc=0`) for both a standalone narrow-capability consumer (`caps: [.Env, .Fs, .Stdio]`) and scratch `gantry-blood` (`v1.2.0` + `v0.0.26` `bsqlite` lock entry) with zero source modifications to `gantry-blood`.
   - Constraint: Blood `v0.0.26` requires `.Path` dependencies to belong to a common-ancestor `workspace.blood` (including `libs/btest` in `members` so `libs/bcore`'s `test_deps` edge resolves).
2. **Standalone Cross-Repo `.Git { url, rev, path }` Imports (PARTIAL -> Blocker Identified):**
   - **Leaf packages (`bcore`, `bjson`, `bseed`) PASS:** `blood pkg lock` (`2 verified dependencies`) + `blood check` (`rc=0`) succeed cleanly via `.Git { url, rev, path: "libs/bcore" }` and `.Git { url, rev, path: "libs/bjson" }` because neither package carries runtime `.Path` dependencies.
   - **Layered adapter packages (`bfile`, `bstdio`, `binput`) BLOCKED for `.Git` extraction as-is:** `blood pkg lock` fails with `external package dependencies must use locked names, not paths: bcore in bfile` because `libs/{bfile,bstdio,binput}/package.blood` reference `bcore` via `.Path { path: "../bcore" }`.
   - **Action for Phase 5:** When extracting standalone `blood-libs@v0.1.0`, either convert inter-package edges in `bfile`/`bstdio`/`binput` to locked Git/registry dependency names or wait for Blood toolchain support for intra-repo relative paths inside `.Git` packages.
3. **Sibling Repo Migration Deltas:**
   - **`gantry-blood` (`v1.2.0`):** Ready for `v0.0.26` once its `package.lock` refreshes `bsqlite` to `refs/tags/v0.0.26`; zero `std.text.*` compile errors occurred when checked alongside `libs/{bcore,bjson,bfile,bstdio}` (`ok: check`).
   - **`agy-blood` (`v0.1.0`):** Currently pinned in `package.lock` to pre-`v0.0.26` commit `427981f` (`ui`, `ui.app`, `md`) and uses `provide { std.sys.Host }` at `main.blood:408`. Requires `blood pkg update` to `v0.0.26` plus explicit `caps` / narrow layers. Note semantic difference before replacing `agy_blood.truncate_utf8(s, max_bytes)` (`data.blood:89`): it appends `"..."` after `floor_char_boundary(max_bytes)` (allowing up to `max_bytes + 3` bytes), whereas `bcore.cap_utf8(s, max_bytes)` strictly bounds output to `<= max_bytes` bytes.

### ADR-05: 100% Pure-Blood `bxml` (`--opt 3 --lto off`) Over C23 FFI
- **Decision:** Ship 100% pure-Blood `tools/bxml` compiled with `--opt 3 --lto off` (`411 KiB`), removing the C23 `native/bxml` alternative so all 16 binaries are memory-safe, zero-FFI, cross-platform (`blood build` without `clang`), and compile-time capability-confined (`caps: [.Env, .Fs, .Stdio, .Random]`).
- **Empirical Evidence:** Compiling `tools/bxml` with `--opt 3 --lto off` avoids the ThinLTO codegen slowdown (`16.1 ms -> 6.6-6.8 ms` on 9.6 MiB XML stats, `1,392 MiB/s`, `4.5 MiB` RSS), beating `xmllint` (`libxml2` in C: `75.6 ms`, `112.1 MiB` RSS) by **11x** speed and **25x** memory while matching 100% byte-for-byte parity on all 248 differential fixtures.
- **Rejected Alternatives:** Maintaining a parallel 3,400-line C23 parser outside Blood's memory safety and capability sandbox.
- **Trade-offs Accepted:** ~2 ms difference on 9.6 MiB stats vs hand-tuned x86-64-v3 C23 (and `0.2 ms` on typical 200 KiB XML files) in exchange for a 100% pure Blood codebase, cross-platform builds without a C compiler, and uniform capability confinement across all 16 tools.
- **Revisit Trigger:** Verified multi-gigabyte XML workloads where 330-1,392 MiB/s pure-Blood throughput becomes a bottleneck.

### ADR-06: Stateless One-Shot Execution Over Daemons or Indexes
- **Decision:** Keep all tools stateless one-shot executables operating over direct `mmap`/streaming reads with explicit scan-completeness reporting.
- **Rejected Alternatives:** Background file-watcher daemon, persistent symbol SQLite index, or always-on MCP server.
- **Trade-offs Accepted:** Re-scanning on each invocation (typically `< 2 ms` for source outlines) in exchange for zero stale-cache bugs, zero background RAM, and zero prompt schema overhead.
- **Revisit Trigger:** Verified multi-million-line workloads where stateless latency exceeds 200 ms p95 and amortized daemon gains outweigh lifecycle risk.

### ADR-07: Ban Production Cryptography, TLS, and Network Access
- **Decision:** Prohibit `.Net`, `pkg/tls`, `pkg/http`, `pkg/jwt`, and production cryptographic CLIs across `blood-agent-tools`. Use `std.crypto.SipKey` exclusively for non-cryptographic HashDoS defense in `std.SecureMap`.
- **Rejected Alternatives:** Building Blood HTTP/TLS/JWT inspection utilities on pre-alpha libraries.
- **Trade-offs Accepted:** Network and web workflows stay delegated to dedicated audited host tooling.
- **Revisit Trigger:** Upstream Blood completes independent cryptographic and TLS audits post-1.0.

### ADR-08: Explicit Capability Ceilings, Fail-Closed Entropy, and `btest` Isolation
- **Decision:** Require explicit `caps: [...]` on every `libs/*` and `tools/*` manifest and every `Dep` edge; replace `provide { std.sys.Host }` in all roots with narrow service layers; make `bseed.random_sip_key()` fail closed with `std.os.Errno`; isolate `test_sip_key()`, deterministic `SecureMap` constructors, and mock layers (`FailingRandom`) exclusively in `libs/btest` (`test_deps` only).
- **Rejected Alternatives:** Leaving `caps` omitted (unrestricted host access); retaining silent `test_sip_key()` fallback when `std.sys.Random` fails; exposing deterministic hash seeds in production `bcore`.
- **Trade-offs Accepted:** Explicit `Errno` propagation in `blog`, `byq`, `bxml`, and `bsql` and explicit narrow layer wiring in `main.blood`, in exchange for compiler-enforced authority confinement and zero silent HashDoS downgrades.
- **Revisit Trigger:** None for fail-closed entropy or explicit `caps`; layer names update only if Blood stdlib renames host service layers.
