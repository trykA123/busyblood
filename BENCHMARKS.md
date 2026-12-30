# Benchmarks & Engineering Verification

- **Toolchain:** 100% pure Blood `v0.0.28` (`#de7e0ab5`, store vintage `#b6a0044a`): 21 binaries at `--opt 3 --lto thin` (`ld.lld`), `bdoc` and `bsql` at `--opt s --lto thin`, and `bxml` at `--opt 3 --lto off` (faster on streaming XML stats than `--lto thin`). Combined stripped footprint: **30.1 MiB** (`31,585,200 B`, `31.6 MB`) across all **24** binaries. Zero C files, zero FFI in workspace libraries.
- **Hardware & Pinned Methodology:** Intel Core Ultra 5 245K (14 threads, AVX2/BMI2/VNNI, 30 GiB RAM, NVMe), pinned to **P-core 0 (`taskset -c 0`)** for all `v0.4.0` suite (`hyperfine 2.0.0`, 2 warmups, 5-10 measured runs) and scorecard (`scorecard.ts`, 5 measured runs + 1 warmup) benchmarks to eliminate P-core vs E-core migration noise and keep `v0.4.0` (`Blood 0.0.28`) vs `v0.3.0` (`Blood 0.0.26`) and Blood vs raw/pipeline comparisons strictly apples-to-apples. Single-core pinning serializes worker threads on parallel tools such as `blog` and `bmap`, so absolute wall times on multi-threaded workloads reflect single-core throughput rather than unpinned 14-thread wall clock.
- **Hardware Roofline Ceilings:** C `memcpy` = `25.17 GiB/s`; cached sequential `read()` = `10.2 GB/s`
- **Immutable Verified Receipts (`v0.4.0`, Blood `v0.0.28`, P-core 0 `taskset -c 0`):**
  - Candidate suite receipt (`v0.4.0`, Blood `0.0.28`): `results-v040-blood0028-pcore.json` (`receipt_sha256 = b3d398b51745e1b8ef5fa04982a515599543c757d428f7c218cac1a2dce4c1ed`, `corpus_sha256 = 65f1f28c5292492b7726ed9649ec068d0b0ccccbcf500aebfb74822f97c9ab5e`, `candidate_toolkit_version = "0.4.0"`, `candidate_blood_version = "0.0.28"`, `oracle_toolkit_version = "0.3.0"`, `oracle_blood_version = "0.0.28"`, `total = 37`, `failed = 0`, `parity_failed = 0`).
  - Performance baseline receipt (`v0.3.0`, Blood `0.0.26`): `results-v030-blood0026-pcore.json` (`receipt_sha256 = 47e4c6e5acc2f830d306c7245ece506870597e58d4abeee4e35d4efa37625170`, `corpus_sha256 = 65f1f28c5292492b7726ed9649ec068d0b0ccccbcf500aebfb74822f97c9ab5e`, `candidate_toolkit_version = "0.3.0"`, `candidate_blood_version = "0.0.26"`, `total = 37`, `failed = 0`).
  - Compiler upgrade delta (`v0.4.0` Blood `0.0.28` vs `v0.3.0` Blood `0.0.26`, 37-workload geomean on P-core 0): **`1.0157x`** (`+1.57%`, performance parity/slight gain across all 37 workloads; fastest gain `bsql_snap` `1.181x`, slowest `benv_check` `0.928x` and `bmermaid_extract50` `0.936x`). Because upstream `pkg/mermaid` layout updates in Blood `0.0.28` refine SVG geometry relative to `0.0.26`, byte-exact parity uses `v0.3.0` compiled with Blood `0.0.28` as the oracle while performance comparison uses `v0.3.0` compiled with Blood `0.0.26`.
  - Scorecard receipt (`v0.4.0`, Blood `0.0.28`): `scorecard-v040.json` (`receipt_sha256 = c29a03ec2a8b69612045a08ebb0c47e618e3a5656112c5883c05c3a717138de3`, `schema = busyblood.scorecard.v1`, `token_count_method = approx_bpe_heuristic_o200k_pretoken`, `total = 25`, `failed = 0`, `mean_recall_pct = 100%`, `mean_precision_pct = 100%`).
- **Fail-Closed Verification Gates (`v0.4.0`):**
  - Root & UI tests: `blood --frozen check && blood lint && blood test` (**385/385** passed, `0` lint findings) + `(cd libs-ui && blood check && blood lint && blood test)` (**7/7** passed, `0` lint findings).
  - `scripts/verify-caps.sh`: **249/249** checks across all **40** root workspace manifests (exact single top-level `Package.caps`, `Dep.caps` subset ceilings against target packages, zero `.Net`, `.Process` strictly confined to `bpty` and `bslot`, full production `.blood` `std.sys.Host` ban, and exact Blood `service_wiring` `.Fs`/`.Net`/`.Process` negative compilation proofs).
  - `scripts/test-git-libs.sh`: **16/16** backend `.Git` workspace libraries lock, check, lint (`0`), and test standalone.
  - `scripts/bench/ratchet-check.sh`: **248/248** checks across all **24** binaries (size caps totaling `34,379,800 B`, uniform `--version --json` / `--` / `--json` CLI contract, `byq` merge-bomb, `bxml` 513-depth, `bsql` read-only + `snap` + `diff`, `benv` zero-canary-leak + schema, `barc` Zip-Slip + ZIP64/data-descriptor validation, `bimg` SVG fail-closed, `byq services` secret omission, `bpty` timeout/reaper, `bwatch` overflow/timeout, `bslot` admission/reaper, `bmcp` confined root, 0-byte & random garbage fuzz).
  - `scripts/conformance-check.sh`: **281/281** checks across all **24** binaries.
  - `scripts/bench/run-bench.sh`: fail-closed oracle parity (probes candidate & oracle `--version --json` for `candidate_toolkit_version`/`candidate_blood_version`, rejects identical resolved candidate/oracle binaries, binds `bmap-repo/.git` in `corpus_sha256`, records `oracle_sha256`, enforces `node:util` `isDeepStrictEqual`, separate-path byte-exact file parity, semantic `self_check` validators, and measured `hyperfine 2.0.0` `p95_ms`).

---

## 1. 4-Axis Head-to-Head Scorecard (`v0.4.0`, Blood `v0.0.28`, P-core 0, 25 Workflows)

Reproducible via `taskset -c 0 bun scripts/bench/scorecard.ts --bin-dir ./bin` (5 measured runs + 1 warmup per command). Token counts use the offline `approx_bpe_heuristic_o200k_pretoken` estimator (heuristic pre-tokenization approximation; exact raw byte totals are also recorded in `scorecard-v040.json`):

- **Axis 1 (Speed):** aggregate median **159.30 ms** vs raw classic/Rust **4,047.45 ms** (**25.41x** speedup) and strong shell pipelines **2,420.31 ms** (**15.19x** speedup)
- **Axis 2 (Aggregate & Paired Tokens):**
  - Aggregate approx BPE: **14,755** vs raw **9,305,919** (**99.84%** reduction) and strong shell pipelines **90,316** (**83.66%** reduction); raw byte totals: **41,633 B** vs raw **23,234,923 B** and strong **244,798 B**
  - Paired median approx-BPE reduction vs raw: **96.63%** (24 defined workflows; `bimg_svg` undefined because image rasterization outputs binary PNG rather than stdout text); heavy-payload (`raw >= 64 KiB`, 6 workflows) median vs raw **99.94%**
  - Paired median approx-BPE reduction vs strong shell pipelines: **-180.44%** (24 defined, 17 negative) because compact structured `--json` schemas intentionally include keys/types/completeness metadata compared to 1-line scalar shell pipelines (e.g., `wc -l`, `awk` printing `"50"`, or raw `file:line`), while aggregate token savings on real multi-kilobyte/megabyte workloads reach **83.66%** vs strong and **99.84%** vs raw
- **Axis 3 (Accuracy / Recall):** **100.0%** mean ground-truth recall across all 25 workflows (`bmap_stats` exact `200` files, `13` languages, `510` symbols with `.gitignore` honored)
- **Axis 4 (Precision / Zero-Leak):** **100.0%** mean precision & zero-leak verification (`0/0` canary leaks in `benv` & `byq services`, exact multibyte UTF-8 cell truncation in `bsql`, `0` false positives on clean 500-file archive in `barc audit`, fail-closed `rc=1` on unsupported SVG tags in `bimg`, `bpty` timeout `rc=124` + child PID `ESRCH` verified with 0 orphans, `bwatch` missing path `rc=2` + idle timeout `rc=124`)

| Workflow | Tool | Blood Med/p95 (ms) | RSS (KiB) | Speed vs Raw | Speed vs Strong | Blood Approx BPE | Approx BPE vs Raw | Approx BPE vs Strong | Recall | Precision / Zero-Leak |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | :--- |
| `blog_triage` | `blog` | 32.01 / 32.34 | 17,516 | 0.59x | 5.84x | 2,555 | 99.91% | -391.35% | 100% | 100% (0 ANSI escape leaks in JSON groups) |
| `blog_diagnostics` | `blog` | 5.20 / 5.27 | 4,480 | 0.36x | 3.03x | 1,659 | 98.88% | -213.02% | 100% | 100% (0 distinct-span collapses + fail-closed malformed NDJSON) |
| `bmap_stats` | `bmap` | 2.65 / 2.70 | 4,416 | 1.03x | 2.00x | 145 | 98.17% | 99.25% | 100% | 100% (0 gitignored files leaked) |
| `bmap_focus` | `bmap` | 2.37 / 2.82 | 4,476 | 1.39x | 1.74x | 1,420 | -120.16% | -120.16% | 100% | 100% (Honest truncation on `--max-matches 2`) |
| `byq_check` | `byq` | 8.09 / 8.41 | 10,268 | 89.63x | 85.80x | 21 | 100.00% | -162.50% | 100% | 100% (Merge-bomb rejected cleanly) |
| `byq_services` | `byq` | 1.75 / 1.78 | 4,600 | 0.87x | 32.81x | 1,635 | 92.78% | 90.33% | 100% | 100% (0/0 secret env values leaked) |
| `bxml_stats` | `bxml` | 11.92 / 12.27 | 4,496 | 13.16x | 76.68x | 68 | 100.00% | -2166.67% | 100% | 100% (513-depth XML rejected cleanly) |
| `bgit_snap` | `bgit` | 2.74 / 3.03 | 4,472 | 2.28x | 2.16x | 555 | 5.61% | -198.39% | 100% | 100% (0 false dirty flags on clean worktree) |
| `bpdf_grep` | `bpdf` | 2.11 / 2.16 | 4,464 | 41.45x | 42.25x | 61 | 99.97% | -103.33% | 100% | 100% (0 false matches on absent token) |
| `bgguf_info` | `bgguf` | 1.56 / 1.75 | 4,560 | 1.89x | 2.04x | 312 | 98.09% | 68.71% | 100% | 100% (Malformed GGUF rejected cleanly) |
| `bparq_info` | `bparq` | 1.55 / 1.60 | 4,520 | 1.91x | 2.08x | 367 | 97.47% | -511.67% | 100% | 100% (Malformed Parquet rejected cleanly) |
| `bmermaid_extract` | `bmermaid` | 2.08 / 2.77 | 4,444 | 0.69x | 1.03x | 2,090 | 28.13% | -104400.00% | 100% | 100% (Invalid Mermaid syntax rejected) |
| `bimg_info` | `bimg` | 1.53 / 1.55 | 4,588 | 1,900.07x | 130.70x | 355 | 91.75% | -886.11% | 100% | 100% (Corrupt image rejected cleanly) |
| `bimg_svg` | `bimg` | 3.09 / 4.73 | 5,300 | 10.61x | 27.17x | 102 | - | - | 100% | 100% (Fail-closed `rc=1` + 0 output written on `<text>`) |
| `bdiff_stat` | `bdiff` | 2.81 / 3.01 | 9,932 | 4.70x | 14.46x | 88 | 99.74% | 99.81% | 100% | 100% (0 false hunks on identical file) |
| `bsql_query` | `bsql` | 1.88 / 1.97 | 6,508 | 1.18x | 1.16x | 424 | -6.00% | -112.00% | 100% | 100% (Read-only guard rejects `DROP TABLE`) |
| `bsql_snap` | `bsql` | 2.51 / 2.59 | 8,100 | 2.59x | 1.60x | 353 | -256.57% | -508.62% | 100% | 100% (Multibyte UTF-8 cell truncation exact (`--max-cell 7`, snap + query)) |
| `bbin_inspect` | `bbin` | 1.51 / 1.61 | 4,620 | 3.21x | 2.88x | 154 | 98.44% | 90.80% | 100% | 100% (0 false home-path leaks on clean release binary) |
| `benv_check` | `benv` | 1.65 / 1.71 | 4,476 | 0.91x | 1.39x | 786 | 57.49% | 10.68% | 100% | 100% (0/0 canary leaks + exact drift precision) |
| `bdoc_slice` | `bdoc` | 1.77 / 1.86 | 4,372 | 0.87x | 1.69x | 272 | 96.03% | 84.96% | 100% | 100% (0 false headings inside code fences) |
| `barc_inspect` | `barc` | 1.77 / 1.86 | 4,500 | 2.95x | 1.92x | 457 | 97.24% | -82.80% | 100% | 100% (0 false positives on clean 500-file archive) |
| `bjsonl_audit` | `bjsonl` | 2.05 / 2.11 | 4,640 | 0.74x | 2.51x | 182 | 98.52% | -658.33% | 100% | 100% (`--strict` rejects malformed line 2 cleanly) |
| `bpty_run` | `bpty` | 2.85 / 2.90 | 4,604 | 0.87x | 7.71x | 91 | -405.56% | -1720.00% | 100% | 100% (Timeout exits 124 and kills child (`ESRCH` verified, 0 orphans)) |
| `bdeps_why` | `bdeps` | 1.63 / 1.67 | 4,480 | 1.36x | 13.53x | 535 | 71.30% | -324.60% | 100% | 100% (Malformed `Cargo.lock` rejected with `parse_error`) |
| `bwatch_once` | `bwatch` | 60.22 / 62.09 | 4,888 | 0.92x | 0.76x | 68 | 37.04% | -1033.33% | 100% | 100% (Missing path `rc=2` + idle timeout `rc=124` verified) |

---

## 2. Full 37-Workload Suite (`v0.4.0` Blood `0.0.28` vs `v0.3.0` Blood `0.0.26`, P-core 0) & 24-Binary Footprint

**Compiler & Release Comparison (37 Workloads, `taskset -c 0`):** **1.0157x geomean** (`+1.57%`) for `v0.4.0` (Blood `0.0.28`) vs `v0.3.0` (Blood `0.0.26`), with **37/37** workloads `ok = true` and **37/37** `parity = PASS` (**28** oracle comparisons (`exact` / `json_superset`) against the Blood `0.0.28` `v0.3.0` oracle + **9** semantic `self_check` validators, `parity_failed = 0`).

### 2a. All 37 Suite Benchmarks (`hyperfine 2.0.0`, P-core 0 `taskset -c 0`)

| Benchmark | Tool | `v0.3.0` `0.0.26` Mean (ms) | `v0.4.0` `0.0.28` Mean (ms) | `0.0.28` p95 (ms) | `0.0.28` Stddev (ms) | Ratio (`0.26/0.28`) | Input (MiB) | Throughput (MiB/s) | Max RSS (KiB) | Parity |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | :---: |
| `blog_triage_mixed` | `blog` | 31.21 | **31.11** | 31.48 | 0.17 | 1.003x | 13.88 | 446.3 | 17,392 | PASS (`json_superset`) |
| `blog_strip_ansi` | `blog` | 7.39 | **7.51** | 7.60 | 0.09 | 0.983x | 12.00 | 1,597.0 | 15,428 | PASS (`exact`) |
| `blog_triage_hashdos` | `blog` | 16.29 | **16.46** | 17.40 | 0.35 | 0.990x | 5.18 | 314.7 | 21,300 | PASS (`json_superset`) |
| `bmap_stats_repo` | `bmap` | 1.80 | **1.81** | 1.86 | 0.04 | 0.994x | - | - | 4,504 | PASS (`json_superset`) |
| `byq_check_large` | `byq` | 7.10 | **7.33** | 7.50 | 0.15 | 0.969x | 1.91 | 260.3 | 10,288 | PASS (`exact`) |
| `byq_json_large` | `byq` | 9.02 | **9.08** | 9.19 | 0.08 | 0.994x | 1.91 | 210.1 | 10,264 | PASS (`exact`) |
| `bxml_stats_large` | `bxml` | 10.75 | **10.97** | 11.08 | 0.06 | 0.980x | 9.51 | 867.5 | 4,492 | PASS (`exact`) |
| `bxml_json_large` | `bxml` | 48.70 | **49.87** | 57.76 | 2.85 | 0.976x | 9.51 | 190.8 | 24,812 | PASS (`exact`) |
| `bimg_info_4` | `bimg` | 0.60 | **0.61** | 0.80 | 0.08 | 0.984x | - | - | 4,368 | PASS (`json_superset`) |
| `bimg_resize_png` | `bimg` | 97.88 | **96.55** | 96.84 | 0.23 | 1.014x | 20.58 | 213.1 | 70,196 | PASS (`exact`) |
| `bimg_convert_qoi` | `bimg` | 101.56 | **100.25** | 103.51 | 1.35 | 1.013x | 20.58 | 205.3 | 70,356 | PASS (`exact`) |
| `bpdf_info_200p` | `bpdf` | 0.89 | **0.80** | 0.85 | 0.03 | 1.113x | 0.84 | 1,047.5 | 4,636 | PASS (`exact`) |
| `bpdf_text_200p` | `bpdf` | 1.66 | **1.50** | 1.64 | 0.07 | 1.109x | 0.84 | 558.1 | 5,420 | PASS (`exact`) |
| `bpdf_grep_200p` | `bpdf` | 1.21 | **1.16** | 1.23 | 0.03 | 1.038x | 0.84 | 720.7 | 4,492 | PASS (`exact`) |
| `bgguf_info` | `bgguf` | 0.63 | **0.64** | 0.68 | 0.03 | 0.977x | 32.34 | 50,186.3* | 4,432 | PASS (`exact`) |
| `bgguf_kv` | `bgguf` | 0.70 | **0.69** | 0.77 | 0.04 | 1.004x | 32.34 | 46,674.9* | 4,468 | PASS (`json_superset`) |
| `bgguf_tensors` | `bgguf` | 0.70 | **0.71** | 0.83 | 0.04 | 0.992x | 32.34 | 45,565.0* | 4,632 | PASS (`json_superset`) |
| `bparq_info` | `bparq` | 0.61 | **0.60** | 0.76 | 0.06 | 1.010x | 2.75 | 4,569.4* | 4,444 | PASS (`exact`) |
| `bparq_stats_amount` | `bparq` | 0.58 | **0.60** | 0.67 | 0.04 | 0.968x | 2.75 | 4,561.4* | 4,460 | PASS (`exact`) |
| `bparq_sum_where` | `bparq` | 0.78 | **0.75** | 0.79 | 0.03 | 1.037x | 2.75 | 3,642.8* | 4,640 | PASS (`exact`) |
| `bgit_snap` | `bgit` | 1.80 | **1.76** | 1.86 | 0.04 | 1.024x | - | - | 4,544 | PASS (`json_superset`) |
| `bgit_status` | `bgit` | 1.83 | **1.69** | 1.77 | 0.05 | 1.082x | - | - | 4,556 | PASS (`json_superset`) |
| `bgit_log_50` | `bgit` | 0.88 | **0.86** | 0.92 | 0.03 | 1.028x | - | - | 4,592 | PASS (`exact`) |
| `bmermaid_extract50` | `bmermaid` | 1.08 | **1.15** | 1.36 | 0.08 | 0.936x | 0.007 | 5.9 | 4,524 | PASS (`exact`) |
| `bmermaid_render60` | `bmermaid` | 0.96 | **0.95** | 1.02 | 0.03 | 1.018x | 0.002 | 2.1 | 4,464 | PASS (`exact`) |
| `bdiff_stat` | `bdiff` | 1.72 | **1.54** | 1.67 | 0.06 | 1.115x | 3.07 | 1,997.0 | 9,948 | PASS (`exact`) |
| `bsql_info` | `bsql` | 1.37 | **1.32** | 1.42 | 0.04 | 1.034x | 1.24 | 940.4 | 7,952 | PASS (`json_superset`) |
| `bsql_query` | `bsql` | 0.90 | **0.86** | 0.91 | 0.02 | 1.047x | 1.24 | 1,447.1 | 6,472 | PASS (`json_superset`) |
| `bsql_snap` | `bsql` | 1.74 | **1.47** | 1.64 | 0.09 | 1.181x | 1.24 | 844.0 | 8,076 | PASS (`self_check`) |
| `blog_diagnostics` | `blog` | 4.25 | **4.24** | 4.36 | 0.06 | 1.003x | 0.48 | 112.7 | 4,520 | PASS (`self_check`) |
| `bmap_focus` | `bmap` | 1.39 | **1.38** | 1.46 | 0.03 | 1.008x | - | - | 4,448 | PASS (`self_check`) |
| `bimg_svg_convert` | `bimg` | 2.12 | **2.09** | 2.14 | 0.04 | 1.014x | 0.004 | 2.1 | 5,392 | PASS (`self_check`) |
| `byq_services` | `byq` | 0.86 | **0.83** | 0.87 | 0.03 | 1.035x | 0.05 | 65.0 | 4,500 | PASS (`self_check`) |
| `bbin_inspect` | `bbin` | 0.55 | **0.55** | 0.56 | 0.01 | 1.000x | 0.39 | 710.4 | 4,464 | PASS (`self_check`) |
| `benv_check` | `benv` | 0.63 | **0.68** | 0.98 | 0.11 | 0.928x | 0.005 | 7.4 | 4,552 | PASS (`self_check`) |
| `bdoc_toc` | `bdoc` | 0.81 | **0.82** | 0.87 | 0.03 | 0.989x | 0.02 | 20.6 | 4,496 | PASS (`self_check`) |
| `barc_inspect` | `barc` | 0.77 | **0.75** | 0.80 | 0.02 | 1.032x | 0.007 | 9.3 | 4,436 | PASS (`self_check`) |

*\*Effective file-size metadata throughput (`total_file_bytes / elapsed_s`): `bgguf` inspects header/KV/tensor tables via mmap without reading tensor weights, and `bparq` `info`/`stats` inspect exact Parquet footer metadata (`is_min_value_exact = true`, `is_max_value_exact = true`) without decompressing data pages.*

### 2b. 24-Tool Pure-Blood Binary Footprint vs Permanent Ratchet Ceilings (`v0.4.0`, Blood `v0.0.28`)

| Tool | Build Flags | Size (B) | Ratchet Cap (B) | Headroom |
| :--- | :--- | ---: | ---: | ---: |
| `busyblood` | Blood `--opt 3 --lto thin` | 294,360 | 350,000 | -15.9% |
| `bdiff` | Blood `--opt 3 --lto thin` | 406,328 | 435,000 | -6.6% |
| `bxml` | Blood `--opt 3 --lto off` | 419,904 | 460,000 | -8.7% |
| `bgguf` | Blood `--opt 3 --lto thin` | 433,216 | 475,000 | -8.8% |
| `bbin` | Blood `--opt 3 --lto thin` | 556,840 | 768,000 | -27.5% |
| `bpdf` | Blood `--opt 3 --lto thin` | 620,184 | 690,000 | -10.1% |
| `byq` | Blood `--opt 3 --lto thin` | 650,976 | 670,000 | -2.8% |
| `bjsonl` | Blood `--opt 3 --lto thin` | 651,896 | 685,000 | -4.8% |
| `bwatch` | Blood `--opt 3 --lto thin` | 652,120 | 780,000 | -16.4% |
| `bdoc` | Blood `--opt s --lto thin` | 701,960 | 716,800 | -2.1% |
| `barc` | Blood `--opt 3 --lto thin` | 827,832 | 850,000 | -2.6% |
| `benv` | Blood `--opt 3 --lto thin` | 843,392 | 885,000 | -4.7% |
| `bparq` | Blood `--opt 3 --lto thin` | 870,536 | 955,000 | -8.8% |
| `blog` | Blood `--opt 3 --lto thin` | 886,680 | 900,000 | -1.5% |
| `bslot` | Blood `--opt 3 --lto thin` | 934,928 | 1,100,000 | -15.0% |
| `bdeps` | Blood `--opt 3 --lto thin` | 997,128 | 1,200,000 | -16.9% |
| `bmap` | Blood `--opt 3 --lto thin` | 1,076,224 | 1,090,000 | -1.3% |
| `bpoly` | Blood `--opt 3 --lto thin` | 1,159,920 | 1,350,000 | -14.1% |
| `bgit` | Blood `--opt 3 --lto thin` | 1,358,080 | 1,400,000 | -3.0% |
| `bpty` | Blood `--opt 3 --lto thin` | 1,435,720 | 1,700,000 | -15.5% |
| `bmermaid` | Blood `--opt 3 --lto thin` | 1,586,216 | 1,670,000 | -5.0% |
| `bimg` | Blood `--opt 3 --lto thin` | 2,237,824 | 2,300,000 | -2.7% |
| `bsql` | Blood `--opt s --lto thin` | 4,410,896 | 4,750,000 | -7.1% |
| `bmcp` | Blood `--opt 3 --lto thin` | 7,572,040 | 8,200,000 | -7.7% |
| **Total (24 bins)** | **100% Pure Blood** | **31,585,200** | **34,379,800** | **-8.1%** |

---

## 3. Historical Optimization Archive (Blood `v0.0.25` -> `v0.0.26`, Unpinned 14-Thread)

The tables below preserve the historical unpinned optimization progression (`iter0` on Blood `v0.0.25` -> `iter7` on Blood `v0.0.26`, `results-iter7.json`, `receipt_sha256 = adaf1cee6846486b65bedfe1f1d1dd4618a180f9a8a07310115c0c1ac7bcd780`, `geomean = 1.855x`) and the empirical build-flag spikes that established the `--opt s --lto thin` (`bsql`/`bdoc`) and `--opt 3 --lto off` (`bxml`) build policy. Because those runs were unpinned across all 14 hardware threads on an earlier compiler and corpus, they are kept separate from the P-core 0 Blood `v0.0.28` (`v0.4.0`) measurements above.

### 3a. Historical Pure-Blood `bxml` (`--opt 3 --lto off`) vs System Comparators (`9.6 MiB` XML, Blood `v0.0.26` Unpinned)

| Comparator | Language | `stats` Mean (ms) | Throughput | Peak RSS |
| :--- | :--- | ---: | ---: | ---: |
| **`bxml` (`--opt 3 --lto off`)** | **Pure Blood** | **6.84 ms** | **1,391.8 MiB/s** | **4.5 MiB** |
| `xmllint --noout` (`libxml2 2.15.4`) | C | 75.60 ms | 125.8 MiB/s | 112.1 MiB |
| `python3` (`xml.etree.ElementTree`) | Python + C expat | 141.90 ms | 67.0 MiB/s | 83.5 MiB |

### 3b. Historical Empirical `bsql` Opt-Level Spike (Pure Blood Zero-FFI, `bench.db` 50k Rows, Blood `v0.0.26` Unpinned)

| Flag Set | Binary Size (B) | Delta vs `--opt 3` | `info` med / p95 (ms) | `query` 20 rows med / p95 (ms) | `GROUP BY` 50k rows med / p95 (ms) | Decision |
| :--- | ---: | ---: | ---: | ---: | ---: | :--- |
| `--opt 3 --lto thin` | 5,617,432 | baseline | 1.10 / 1.37 | 0.68 / 0.78 | 2.81 / 4.44 | baseline |
| `--opt s --lto thin` | **4,198,744** | **-25.3% (-1.42 MB)** | 1.30 / 1.59 | **0.64 / 0.77** | 3.14 / **4.19** | **Adopted** (current `v0.4.0` Blood `0.0.28` `bsql`: `4,410,896 B`) |
| `--opt z --lto thin` | 3,626,224 | -35.4% (-1.99 MB) | 1.12 / 1.29 | 0.64 / 0.89 | 3.58 / 4.21 | Rejected (+27.4% slower median on 50k-row scan) |

### 3c. Historical 25-Workload Progression (`iter0` `v0.0.25` -> `iter7` `v0.0.26`, Unpinned 14-Thread)

| Benchmark | Tool | `iter0` (ms) | `iter7` Mean (ms) | `iter7` p95 (ms) | Speedup | Throughput (`iter7`) | RSS (KiB) | Parity |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | :---: |
| `blog_triage_mixed` | `blog` | 136.73 | **3.62** | 4.85 | **37.77x** | 3,831.5 MiB/s | 18,540 | PASS (`exact`) |
| `blog_strip_ansi` | `blog` | 7.35 | **5.02** | 5.24 | **1.46x** | 2,388.7 MiB/s | 15,368 | PASS (`exact`) |
| `blog_triage_hashdos` | `blog` | 42.05 | **8.40** | 8.85 | **5.01x** | 440.1 MiB/s | 20,300 | PASS (`exact`) |
| `bmap_stats_repo` | `bmap` | 1.31 | **1.13** | 1.31 | **1.16x** | - | 4,536 | PASS (`json_superset`) |
| `byq_check_large` | `byq` | 4.54 | **4.74** | 5.41 | 0.96x | 402.5 MiB/s | 10,136 | PASS (`exact`) |
| `byq_json_large` | `byq` | 8.83 | **5.68** | 6.66 | **1.55x** | 336.0 MiB/s | 10,196 | PASS (`exact`) |
| `bxml_stats_large` | `bxml` | 47.77 | **6.84** | 8.92 | **6.98x** | 1,391.9 MiB/s | 4,568 | PASS (`exact`) |
| `bxml_json_large` | `bxml` | 54.61 | **28.57** | 29.01 | **1.91x** | 333.1 MiB/s | 24,608 | PASS (`exact`) |
| `bimg_info_4` | `bimg` | 7.31 | **0.38** | 0.44 | **19.24x** | - | 4,420 | PASS (`exact`) |
| `bimg_resize_png` | `bimg` | 68.92 | **61.49** | 82.60 | **1.12x** | 335.5 MiB/s | 70,224 | PASS (`exact`) |
| `bimg_convert_qoi` | `bimg` | 70.04 | **62.64** | 63.97 | **1.12x** | 329.3 MiB/s | 70,096 | PASS (`exact`) |
| `bpdf_info_200p` | `bpdf` | 0.64 | **0.52** | 0.65 | **1.23x** | 1,625.0 MiB/s | 4,548 | PASS (`exact`) |
| `bpdf_text_200p` | `bpdf` | 1.02 | **0.96** | 1.02 | **1.06x** | 875.2 MiB/s | 5,488 | PASS (`exact`) |
| `bpdf_grep_200p` | `bpdf` | 1.21 | **0.80** | 1.08 | **1.51x** | 1,048.6 MiB/s | 4,476 | PASS (`exact`) |
| `bgguf_info` | `bgguf` | 0.80 | **0.39** | 0.42 | **2.05x** | 83,888.5 MiB/s* | 4,496 | PASS (`exact`) |
| `bgguf_kv` | `bgguf` | 0.75 | **0.42** | 0.48 | **1.79x** | 76,642.0 MiB/s* | 4,480 | PASS (`exact`) |
| `bgguf_tensors` | `bgguf` | 0.79 | **0.45** | 0.53 | **1.76x** | 72,517.8 MiB/s* | 4,648 | PASS (`exact`) |
| `bparq_info` | `bparq` | 0.43 | **0.41** | 0.55 | **1.05x** | 6,651.6 MiB/s* | 4,472 | PASS (`exact`) |
| `bparq_stats_amount` | `bparq` | 0.50 | **0.35** | 0.40 | **1.43x** | 7,805.9 MiB/s* | 4,324 | PASS (`exact`) |
| `bparq_sum_where` | `bparq` | 0.54 | **0.49** | 0.56 | **1.10x** | 5,648.7 MiB/s* | 4,480 | PASS (`exact`) |
| `bgit_snap` | `bgit` | 1.21 | **1.12** | 1.20 | **1.08x** | - | 4,560 | PASS (`exact`) |
| `bgit_status` | `bgit` | 1.18 | **1.06** | 1.13 | **1.11x** | - | 4,492 | PASS (`exact`) |
| `bgit_log_50` | `bgit` | 0.59 | **0.54** | 0.62 | **1.09x** | - | 4,524 | PASS (`exact`) |
| `bmermaid_extract50` | `bmermaid` | 0.71 | **0.65** | 0.69 | **1.09x** | 10.3 MiB/s | 4,524 | PASS (`exact`) |
| `bmermaid_render60` | `bmermaid` | 0.61 | **0.58** | 0.62 | **1.05x** | 3.4 MiB/s | 4,508 | PASS (`exact`) |
