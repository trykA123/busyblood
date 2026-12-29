# Project Goals

## Top-Level Project Goal

Reduce total AI agent and developer task cost (context tokens, tool-call turns, and wall-clock latency) while enforcing strict least-privilege capability confinement, fail-closed correctness, and bounded binary/memory budgets.

## Pinned Baseline Identity

All goals and thresholds below are anchored to the audited `main` baseline commit before Wave 1 refactoring:

| Artifact | Pinned Identity |
| :--- | :--- |
| **Git HEAD** | `2c2b80f6ea6373ea45962874a88d0e53239e07c4` |
| **Compiler** | Blood `0.0.26` (`#9278c48e`, store vintage `#33f2e756`) |
| **`package.lock` SHA-256** | `493a35d2e437b12cc9f9d5d248715b69f75c7e55ff7361d28581f3f1a82e961f` |
| **Entry-point manifest (`tools/*/main.blood`) SHA-256** | `83ad45c6fe549d4fe95c640ef1faebb372f81069e85e4b3b9be2d7b545fe9678` |
| **12-binary manifest (`bin/*`) SHA-256** | `e0cde37179c1640c0b8d20307d52ad0b8c002786c1953f9740fd83d9e4f9dff2` |
| **Iter 4 benchmark receipt SHA-256** | `1874eb3994e96e598d52173cb2b3a2b4bc0d21ebbb43fad17fcdaf48ca3cf71d` |
| **Production Blood LOC** | `19,015` physical LOC (`4,176` entry-point LOC; `583` `bcore` LOC) |
| **Duplication Baseline (8-line threshold)** | `657` entry-point duplicate LOC (`17.1%` of `3,849` substantive LOC); `1,137` all-tool duplicate LOC |
| **Binary Footprint Baseline** | `14,242,024 B` across 12 installed binaries (`14,161,768 B` across 11 Blood bins + `80,256 B` native C23 `bxml`) |
| **Test Suite & Capability Baseline** | `134` tests; `0 / 13` manifests with explicit `caps: [...]`; `12 / 12` tools using `provide { std.sys.Host }` |

## Subsystem 1: Library Ecosystem & Capability Architecture (`libs/*`)

| Metric | Direction | Baseline (`2c2b80f`) | Target Threshold | Anti-Gaming Guard | Rollback Trigger |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `explicit_caps_manifest_pct` (%) | `higher_is_better` | `0%` (`0 / 13` manifests) | `100%` of `libs/*` and `tools/*` manifests + explicit `Dep.caps`; `0` prod `std.sys.Host` | `scripts/verify-caps.sh` negative compilation tests proving unauthorized `.Fs` in `caps: []` and `.Net` in `[.Env, .Fs, .Stdio]` fail `blood check` | Any manifest omits `caps` or negative capability test compiles cleanly |
| `prod_deterministic_sip_fallback_count` (count) | `bounded` (`== 0`) | `1` silent fallback in `bcore` + `1` deterministic map in `bsql` + test wrappers in prod files | `0` production calls to deterministic `SipKey`/`SecureMap` | `btest` restricted to `test_deps`; unit tests inject `btest.FailingRandom` across `blog`, `byq`, `bxml`, `bsql` and assert nonzero failure | Any consumer succeeds or falls back silently under `btest.FailingRandom` |
| `duplicate_entrypoint_loc` (lines) | `lower_is_better` | `657` LOC (8-line normalized clone scan) | `<= 395` LOC (`>= 40%` reduction) | Same 8-line scan run across all production files including `libs/*` to catch relocation without deduplication | Reduction `< 20%` after Wave 1 migration |
| `duplicate_prod_tool_loc` (lines) | `lower_is_better` | `1,137` LOC | `<= 800` LOC | Scan all `tools/*` and `libs/*` production files jointly | Duplicate blocks merely moved across files |
| `net_prod_loc_delta` (lines) | `lower_is_better` | `19,015` physical LOC | `<= -300` LOC removed on extraction-only phase (excluding new tools/tests) | Count production `.blood` files only (`*_tests.blood` excluded) | Net production growth without verified boundary gain |
| `per_binary_extraction_overhead` (% and bytes) | `bounded` (`<= cap`) | Individual `main` `bin/*` byte sizes at `2c2b80f` | `<= +1.0%` AND `<= +8,192 B` per binary; `<= +0.5%` (`<= +70.8 KiB`) across 11 Blood binaries | Identical `--opt 3 --lto thin` flags and compiler version `#9278c48e` | Any single binary exceeds `+1.0%` or `+8 KiB` from library extraction |
| `pure_lib_domain_dep_count` (count) | `bounded` (`== 0`) | `0` external deps in `bcore` | `0` domain packages and `0` FFI in all `libs/*` | `blood pkg why` and `package.lock` inspection + manifest audit | Any domain package or `allow_ffi` added to `libs/*` |
| `clean_and_incremental_compile_delta_pct` (%) | `bounded` (`<= +5%`) | Pinned clean/incremental build times on `2c2b80f` | Median clean `<= +5%`; p95 single-file incremental `<= +5%` | Fresh isolated `BLOOD_DB` per clean build; leaf edit must not rebuild unrelated tools | Confirmed `> +10%` compile-time regression |

## Subsystem 2: Existing 12-Tool CLI Suite Correctness & Performance (`tools/*`)

| Metric | Direction | Baseline (`2c2b80f`) | Target Threshold | Anti-Gaming Guard | Rollback Trigger |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `cli_flag_contract_pass_rate` (%) | `higher_is_better` | Failing on `bgguf -- --help`, `bparq -- --help`, `bmap --json=false` | `100%` pass across all 12 tools (plus C23 `bxml` parity): `--` terminates options, uniform boolean `--flag=true\|false` or uniform rejection, `rc=2` on bad flags, `bimg resize -h <height>` preserved | Automated CLI contract matrix tests in `*_tests.blood` and live binary smoke tests | Any `-- --help` prints help (`rc=0`) or `--json=false` enables JSON |
| `scan_completeness_honesty_rate` (%) | `higher_is_better` | `bmap --max-files 0 --json` omits truncation state; `bsql info` masks WAL stat errors as `0` | `100%`: `bmap --json` emits `complete`, `truncated`, `searched_files`, `skipped_files` (keeping existing keys); `bsql info` distinguishes `NotFound` (`wal_bytes: 0`) from stat errors (`wal_stat_error` / `complete: false` or fail closed) | Adversarial fixtures (`--max-files 0`, unreadable WAL / dir-at-wal-path) in unit tests | Any truncated or errored scan indistinguishable from valid empty result |
| `lossy_json_byte_encoder_parity` (%) | `higher_is_better` | Duplicate 1,267-char encoders in `bdiff` and `bsql` | `100%` valid JSON and identical escaping across all 256 1-byte, all 65,536 2-byte, and seeded multi-byte/invalid UTF-8 inputs via `bjson.quote_bytes_lossy` | Exhaustive 1-byte + 2-byte + seeded fuzz tests parsed with `std.json.Cursor` | Any invalid JSON output or silent escaping divergence |
| `existing_workload_latency_delta_pct` (%) | `lower_is_better` | Iter 0 & Iter 4 25-workload baselines | `>= 1.0x` geomean vs `iter0`, `<= +10%` single-workload mean regression gate in `rsi-gate.sh`, exact `p95_ms` recorded per workload in `run-bench.sh` | Interleaved `hyperfine 2.0.0` runs on canonical corpus (`corpus-hash.sh`) with SHA-bound receipts (`git_head`, `blood_version`, `corpus_sha256`, 16x `binary_sha256`) | Confirmed `> +10%` single-workload mean regression or geomean `< 1.0x` |
| `binary_size_ratchet_pass_rate` (%) | `higher_is_better` | `25 / 25` ratchet checks PASS at `2c2b80f` | `100%` PASS on `sh scripts/bench/ratchet-check.sh bin` | Checked in CI (`gantry.toml` `ratchet` step) against frozen ceilings | Any binary exceeds its ratchet ceiling or crashes on empty/garbage input |
| `bxml_pure_blood_performance` | `higher_is_better` | `47.77 ms` (`bxml_stats_large` at `iter0`) | Pure-Blood `bxml` (`--opt 3 --lto off`) `<= 10 ms` stats (`>= 5x` vs `iter0`, beating `libxml2`) with `caps: [.Env, .Fs, .Stdio, .Random]` | Verified via `run-bench.sh` against independent oracle binary SHA-256 | Regression above `10 ms` or capability widening |

## Subsystem 3: Agent Workflow Efficiency & New Tooling Gates

| Metric | Direction | Baseline (`2c2b80f`) | Target Threshold | Anti-Gaming Guard | Rollback Trigger |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `paired_task_context_tokens` (approx BPE `o200k` heuristic + raw bytes) | `lower_is_better` | Frozen B0 strongest valid shell/host workflow | `>= 25%` aggregate reduction vs strong pipelines (`>= 75%` vs raw defaults; `>= 90%` heavy-payload median vs raw), explicitly reporting paired medians and undefined ratios | Verify `0` lost ground-truth facts; publish exact raw byte counts alongside `approx_bpe_tokens` and paired medians | `< 10%` aggregate improvement or any dropped required fact |
| `paired_task_tool_turns` (turns) | `lower_is_better` | Frozen B0 agent trajectories | `>= 20%` reduction (or `>= 1` fewer median turn) | Include retries and shell pipelines as actual calls | Increased turn count without compensating correctness gain |
| `always_on_prompt_tax_delta` (`L0+L1` tokens) | `bounded` (`<= 0`) | Current CLI skill/rule footprint (`0` MCP schemas) | `<= 0` net token increase | Automated token diff before editing global rules/skills | Any persistent prompt tax increase |
| `new_standalone_tool_size_bytes` (bytes) | `bounded` (`<= cap`) | N/A (new Tier 1B binaries) | `<= 750 KiB` (`bbin`, `benv`, `barc` at `--opt 3 --lto thin`), `<= 700 KiB` (`bdoc` at `--opt s --lto thin`), `<= 4,750,000 B` (`bsql` at `--opt s --lto thin`) | Identical release build flags in `scripts/build-all.sh` and `scripts/bench/ratchet-check.sh` | Exceeds per-tool size cap without owner waiver |
| `secret_canary_leak_count` (hits, `benv`) | `bounded` (`== 0`) | N/A | `0` canary matches across stdout, stderr, JSON, and error messages | 20-case torture corpus with planted canary + sabotage proof | Any `> 0` secret byte emitted |

## Local Verification & Release Gate Anchoring

Every release candidate must pass all local mechanical gates cleanly before merge:

1. **Hygiene & Static Analysis:**
   - `gantry ci hygiene --no-em-dash` (zero em/en dashes, zero hardcoded user/mount paths)
   - `blood check` and `blood lint` across all workspace members (`libs/*`, `tools/*`)
2. **Unit, Contract, and Capability Gates:**
   - `blood test` (all unit, property, differential, and `FailingRandom` fail-closed tests)
   - `sh scripts/verify-caps.sh` (100% explicit `caps:` manifest audit + negative `blood check` compilation proofs)
3. **Release Build and Size/DoS Ratchets:**
   - `sh scripts/build-all.sh`
   - `sh scripts/bench/ratchet-check.sh bin`
4. **Falsifiable Invariants & Receipt Integrity:**
   - `evalkit run . --release --json` (defined in `eval.toml`) requiring verdict `GO` with `100%` `sabotage_verified == true`.
   - `scripts/bench/rsi-gate.sh` enforces fail-closed SHA-256 binding (`git_head`, `corpus_sha256`, and all 16 `binary_sha256` hashes) against `results-iter0.json` and rejects missing/stale/tampered receipts with `exit 1`.

## Verified Achievement Summary (100% Pure Blood, Code Commit `18b61a22`, Receipt `results-iter7.json`)

| Subsystem Goal | Target | Verified Measurement (Pure Blood) | Status |
| :--- | :--- | :--- | :---: |
| Explicit `caps` manifests + narrow layers | `100%` manifests, `0` prod `std.sys.Host` | `23 / 23` manifests (`7` `libs/*` + `16` `tools/*`), `0` prod `std.sys.Host` across all non-test `.blood` files, `134/134` `verify-caps.sh` PASS (exact single-field `Package.caps` + `Dep.caps` subset ceilings + exact Blood `service_wiring` `.Fs`/`.Net` proofs) | PASS |
| Fail-closed `bseed.random_sip_key()` | `0` prod deterministic SipKey | `0` prod calls; `btest.FailingRandom` tests PASS in `blog`, `byq`, `bxml`, `bsql`, `barc` | PASS |
| Wave 1 extraction deduplication & binary overhead | `<= 395` dup entry LOC (`>= 40%` drop), `<= +1%` / `<= +8 KiB` per bin | `-88.9%` entry-point dup LOC (`664 -> 74`), `-711` net prod LOC, `12/12` Wave 1 bins within budget (`-67,944 B` total) | PASS |
| CLI contract & scan completeness honesty | `100%` across all tools | `16/16` tools enforce `--`, `--json=true\|false\|xyz`, and `bmap`/`bsql`/`blog`/`barc`/`bbin` report explicit `complete`/`truncated` | PASS |
| Binary size caps (`16` Pure-Blood binaries) | `<= 18,225,800 B` combined (`bxml <= 460 KB`, `bsql <= 4.75 MB`) | `bxml` `411,704 B`, `bbin` `532,304 B`, `benv` `760,904 B`, `bdoc` `656,832 B` (`--opt s`), `barc` `747,744 B`, `bsql` `4,346,584 B` (`--opt s`, `-22.6%` vs `5.62 MB`); total 16 bins `16,517,544 B <= 18,225,800 B` (`-9.4%`) | PASS |
| Zero secret canary leaks (`benv` & `byq services`) | `0` hits across all modes | `0` canary leaks across non-reflecting CLI/IO/TOML `benv` tests, ratchet checks, and 21-workflow scorecard | PASS |
| 4-Axis Head-to-Head Scorecard (`scripts/bench/scorecard.ts`) | `>= 25%` aggregate vs strong (`>= 75%` vs raw), `0` dropped facts | **99.63%** aggregate approx-BPE reduction vs raw (**59.98%** aggregate vs strong, **97.38%** paired median vs raw, **99.94%** heavy-payload median vs raw), **53.90x** speedup vs raw (**33.37x** vs strong), **100%** recall, **100%** precision across **21/21** workflows | PASS |
| Permanent ratchet, `iter7` benchmarks, & `evalkit --release` | `100%` PASS, verdict `GO`, `sabotage_verified == true` | `150/150` ratchet PASS (`156 ms`), `37/37` `iter7` PASS (`1.855x` geomean vs `iter0`, `bxml_stats_large` `6.84 ms` = `11x` faster than `libxml2`), `204/204` Blood tests PASS, `evalkit --release` **GO** (`6/6` checks, `8/8` sabotage pairs) | PASS |
