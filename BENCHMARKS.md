# Benchmarks & Engineering Verification

- **Toolchain:** 100% pure Blood `v0.0.26` (`#9278c48e`, store vintage `#33f2e756`): 13 binaries at `--opt 3 --lto thin` (`ld.lld`), `bdoc` and `bsql` at `--opt s --lto thin`, and `bxml` at `--opt 3 --lto off` (2.4x faster on streaming XML stats than `--lto thin`). Zero C files, zero FFI.
- **Hardware:** Intel Core Ultra 5 245K (14 threads, AVX2/BMI2/VNNI, 30 GiB RAM, NVMe)
- **Hardware Roofline Ceilings:** C `memcpy` = `25.17 GiB/s`; cached sequential `read()` = `10.2 GB/s`
- **Immutable Verified Receipts (Code Commit `18b61a2241e7e72d620def8393eb311eb3feee04`):**
  - Suite receipt: `results-iter7.json` (`receipt_sha256 = adaf1cee6846486b65bedfe1f1d1dd4618a180f9a8a07310115c0c1ac7bcd780`, `corpus_sha256 = 3290f3e97f9db20387566e937878d2bb4afe08c977835fd40d047eb45dda9ba4`, `total = 37`, `failed = 0`, `parity_failed = 0`, `geomean = 1.855x` vs pinned `iter0`).
  - Scorecard receipt: `scorecard-v030.json` (`receipt_sha256 = 8c33aa3e8c102201abb5934c190de44ac7cce267dc5f33b109d1a4527ddd7605`, `token_count_method = approx_bpe_heuristic_o200k_pretoken`).
  - Release gate receipt: `eval_report.json` (`verdict = GO`, `passed = 6/6`, `sabotage_verified = true`, `8/8` sabotage pairs verified).
- **Fail-Closed Verification Gates:**
  - `scripts/verify-caps.sh`: **134/134** checks across all **23** workspace manifests (exact single top-level `Package.caps`, `Dep.caps` subset ceilings against target packages, full production `.blood` `std.sys.Host` ban, and exact Blood `service_wiring` `.Fs`/`.Net` negative compilation proofs).
  - `scripts/bench/ratchet-check.sh`: **150/150** checks in **~156 ms** across all 16 binaries (size caps, `--`/`--json` CLI contract, `byq` merge-bomb, `bxml` 513-depth, `bsql` read-only + `snap` + `diff`, `benv` zero-canary-leak + schema, `barc` Zip-Slip + ZIP64/data-descriptor validation, `bimg` SVG fail-closed, `byq services` secret omission, 0-byte & random garbage fuzz).
  - `scripts/bench/run-bench.sh`: fail-closed oracle parity (rejects identical resolved candidate/oracle binaries, records `oracle_sha256`, enforces `node:util` `isDeepStrictEqual`, separate-path byte-exact file parity, semantic `self_check` validators, and measured `hyperfine 2.0.0` `p95_ms`).

---

## 1. 4-Axis Head-to-Head Scorecard (16 Pure-Blood Tools, 21 Workflows)

Reproducible via `bun scripts/bench/scorecard.ts bin` (5 measured runs + 1 warmup per command). Token counts use the offline `approx_bpe_heuristic_o200k_pretoken` estimator (heuristic pre-tokenization approximation; exact raw byte totals are also recorded in JSON):

- **Axis 1 (Speed):** aggregate median **41.86 ms** vs raw classic/Rust **2,256.40 ms** (**53.90x** speedup) and strong shell pipelines **1,396.81 ms** (**33.37x** speedup)
- **Axis 2 (Aggregate & Paired Tokens):**
  - Aggregate approx BPE: **34,287** vs raw **9,293,729** (**99.63%** reduction) and strong shell pipelines **85,666** (**59.98%** reduction)
  - Paired median approx-BPE reduction vs raw: **97.38%** (20 defined workflows; `bimg_svg` undefined because image rasterization outputs binary PNG rather than stdout text); heavy-payload (`raw >= 64 KiB`, 6 workflows) median vs raw **99.94%**
  - Paired median approx-BPE reduction vs strong shell pipelines: **-147.49%** (20 defined, 14 negative) because compact structured `--json` schemas intentionally include keys/types/completeness metadata compared to 1-line scalar shell pipelines (e.g., `wc -l`, `awk` printing `"50"`, or raw `file:line`), while aggregate token savings on real multi-kilobyte/megabyte workloads reach **59.98%** vs strong and **99.63%** vs raw
- **Axis 3 (Accuracy / Recall):** **100.0%** mean ground-truth recall across all 21 workflows
- **Axis 4 (Precision / Zero-Leak):** **100.0%** mean precision & zero-leak verification (`0/0` canary leaks in `benv` & `byq services`, exact multibyte UTF-8 cell truncation in `bsql`, `0` false positives on clean 500-file archive in `barc audit`, fail-closed `rc=1` on unsupported SVG tags in `bimg`)

| Workflow | Tool | Blood Med/p95 (ms) | RSS (KiB) | Speed vs Raw | Speed vs Strong | Blood Approx BPE | Approx BPE vs Raw | Approx BPE vs Strong | Recall | Precision / Zero-Leak |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | :--- |
| `blog_triage` | `blog` | 3.99 / 4.13 | 18,648 | 2.96x | 25.24x | 2,549 | 99.91% | -390.19% | 100% | 100% (0 ANSI escape leaks in JSON groups) |
| `blog_diagnostics` | `blog` | 3.20 / 3.44 | 4,460 | 0.36x | 2.69x | 1,659 | 98.88% | -213.02% | 100% | 100% (0 distinct-span collapses + fail-closed malformed NDJSON) |
| `bmap_stats` | `bmap` | 1.57 / 1.68 | 4,596 | 1.19x | 2.11x | 145 | 98.17% | 99.19% | 100% | 100% (0 gitignored files leaked) |
| `bmap_focus` | `bmap` | 1.49 / 1.62 | 4,500 | 2.37x | 3.24x | 1,360 | -132.48% | -132.48% | 100% | 100% (Honest truncation on `--max-matches 2`) |
| `byq_check` | `byq` | 5.16 / 5.54 | 10,172 | 84.29x | 79.18x | 21 | 100.00% | -162.50% | 100% | 100% (Merge-bomb rejected cleanly) |
| `byq_services` | `byq` | 1.22 / 1.48 | 4,496 | 0.79x | 28.77x | 16,364 | 27.77% | 3.21% | 100% | 100% (0/0 secret env values leaked) |
| `bxml_stats` | `bxml` | 7.22 / 7.61 | 4,648 | 14.02x | 79.79x | 68 | 100.00% | -2166.67% | 100% | 100% (513-depth XML rejected cleanly) |
| `bgit_snap` | `bgit` | 1.68 / 1.75 | 4,616 | 2.39x | 2.13x | 522 | 8.10% | -198.29% | 100% | 100% (0 false dirty flags on clean worktree) |
| `bpdf_grep` | `bpdf` | 1.38 / 1.45 | 4,544 | 37.60x | 37.72x | 57 | 99.97% | -90.00% | 100% | 100% (0 false matches on absent token) |
| `bgguf_info` | `bgguf` | 1.00 / 1.14 | 4,520 | 1.59x | 1.40x | 308 | 98.12% | 69.11% | 100% | 100% (Malformed GGUF rejected cleanly) |
| `bparq_info` | `bparq` | 0.96 / 1.04 | 4,524 | 1.61x | 1.38x | 363 | 97.49% | -505.00% | 100% | 100% (Malformed Parquet rejected cleanly) |
| `bmermaid_extract` | `bmermaid` | 1.26 / 1.27 | 4,492 | 0.76x | 1.11x | 2,086 | 28.27% | -104200.00% | 100% | 100% (Invalid Mermaid syntax rejected) |
| `bimg_info` | `bimg` | 0.99 / 1.11 | 4,436 | 1,613.40x | 124.59x | 333 | 92.23% | -825.00% | 100% | 100% (Corrupt image rejected cleanly) |
| `bimg_svg` | `bimg` | 1.93 / 2.01 | 4,968 | 10.99x | 27.18x | 94 | - | - | 100% | 100% (Fail-closed `rc=1` + 0 output written on `<text>`) |
| `bdiff_stat` | `bdiff` | 1.87 / 2.21 | 11,756 | 4.73x | 6.86x | 80 | 99.78% | 99.81% | 100% | 100% (0 false hunks on identical file) |
| `bsql_query` | `bsql` | 1.19 / 1.20 | 6,412 | 1.14x | 1.08x | 424 | -6.00% | -112.00% | 100% | 100% (Read-only guard rejects `DROP TABLE`) |
| `bsql_snap` | `bsql` | 1.69 / 1.83 | 8,112 | 2.44x | 1.54x | 349 | -252.53% | -501.72% | 100% | 100% (Multibyte UTF-8 cell truncation exact (`--max-cell 7`)) |
| `bbin_inspect` | `bbin` | 0.94 / 1.00 | 4,528 | 3.32x | 2.80x | 152 | 98.41% | 90.64% | 100% | 100% (0 false home-path leaks on clean release binary) |
| `benv_check` | `benv` | 0.99 / 1.15 | 4,464 | 0.89x | 1.38x | 6,628 | -258.46% | -653.18% | 100% | 100% (0/0 canary leaks + exact drift precision) |
| `bdoc_slice` | `bdoc` | 1.06 / 1.16 | 4,468 | 0.87x | 1.63x | 272 | 96.03% | 84.96% | 100% | 100% (0 false headings inside code fences) |
| `barc_inspect` | `barc` | 1.07 / 1.13 | 4,480 | 2.94x | 1.50x | 453 | 97.27% | -81.20% | 100% | 100% (0 false positives on clean 500-file archive) |

---

## 2. Full 37-Workload Suite (`iter7`, 100% Pure Blood) & Binary Footprint

**Historical 25-Workload Progression (`iter0` -> `iter7` Pure Blood):** **1.855x geomean speedup**, **37/37** total workloads (`25` historical + `12` extended) `ok = true` and `parity = PASS`.

### 2a. Pure-Blood `bxml` (`--opt 3 --lto off`) vs System Comparators (`9.6 MiB` XML)

| Comparator | Language | `stats` Mean (ms) | Throughput | Peak RSS |
| :--- | :--- | ---: | ---: | ---: |
| **`bxml` (`--opt 3 --lto off`)** | **Pure Blood** | **6.84 ms** | **1,391.8 MiB/s** | **4.5 MiB** |
| `xmllint --noout` (`libxml2 2.15.4`) | C | 75.60 ms | 125.8 MiB/s | 112.1 MiB |
| `python3` (`xml.etree.ElementTree`) | Python + C expat | 141.90 ms | 67.0 MiB/s | 83.5 MiB |

Pure-Blood `bxml` runs **11.0x faster** than `xmllint` (`libxml2`) while using **25x less memory** and enforcing compile-time capability confinement (`caps: [.Env, .Fs, .Stdio, .Random]`).

### 2b. Extended & New Tool Workloads (`iter7`, 12 Benchmarks via `hyperfine 2.0.0`)

| Benchmark | Tool | Mean (ms) | p95 (ms) | Stddev (ms) | Input (MiB) | Throughput (MiB/s) | Max RSS (KiB) | Parity |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | :---: |
| `bdiff_stat` | `bdiff` | **1.22** | 1.42 | 0.13 | 3.95 | 3,247.2 | 11,684 | PASS (`exact`) |
| `bsql_info` | `bsql` | **0.91** | 1.00 | 0.04 | 1.24 | 1,365.2 | 7,988 | PASS (`json_superset`) |
| `bsql_query` | `bsql` | **0.60** | 0.66 | 0.03 | 1.24 | 2,059.1 | 6,432 | PASS (`json_superset`) |
| `bsql_snap` | `bsql` | **1.03** | 1.11 | 0.06 | 1.24 | 1,207.4 | 7,824 | PASS (`self_check`) |
| `blog_diagnostics` | `blog` | **2.59** | 3.00 | 0.15 | 0.48 | 184.3 | 4,404 | PASS (`self_check`) |
| `bmap_focus` | `bmap` | **0.95** | 1.18 | 0.11 | - | - | 4,468 | PASS (`self_check`) |
| `bimg_svg_convert` | `bimg` | **1.33** | 1.41 | 0.05 | 0.004 | 3.3 | 5,096 | PASS (`self_check`) |
| `byq_services` | `byq` | **0.52** | 0.56 | 0.03 | 0.05 | 103.1 | 4,572 | PASS (`self_check`) |
| `bbin_inspect` | `bbin` | **0.33** | 0.36 | 0.02 | 0.34 | 1,015.1 | 4,460 | PASS (`self_check`) |
| `benv_check` | `benv` | **0.41** | 0.43 | 0.02 | 0.005 | 12.4 | 4,480 | PASS (`self_check`) |
| `bdoc_toc` | `bdoc` | **0.47** | 0.51 | 0.03 | 0.02 | 35.7 | 4,520 | PASS (`self_check`) |
| `barc_inspect` | `barc` | **0.48** | 0.52 | 0.03 | 0.007 | 14.4 | 4,584 | PASS (`self_check`) |

### 2c. 16-Tool Pure-Blood Binary Footprint vs Permanent Ratchet Ceilings

| Tool | Build Flags | Size (B) | Ratchet Cap (B) | Headroom |
| :--- | :--- | ---: | ---: | ---: |
| `bdiff` | Blood `--opt 3 --lto thin` | 355,552 | 435,000 | -18.3% |
| `bgguf` | Blood `--opt 3 --lto thin` | 405,992 | 475,000 | -14.5% |
| `bxml` | Blood `--opt 3 --lto off` | 411,704 | 460,000 | -10.5% |
| `bbin` | Blood `--opt 3 --lto thin` | 532,304 | 768,000 | -30.7% |
| `bpdf` | Blood `--opt 3 --lto thin` | 580,416 | 690,000 | -15.9% |
| `byq` | Blood `--opt 3 --lto thin` | 610,008 | 630,000 | -3.2% |
| `bdoc` | Blood `--opt s --lto thin` | 656,832 | 716,800 | -8.4% |
| `barc` | Blood `--opt 3 --lto thin` | 747,744 | 768,000 | -2.6% |
| `benv` | Blood `--opt 3 --lto thin` | 760,904 | 768,000 | -0.9% |
| `bparq` | Blood `--opt 3 --lto thin` | 827,248 | 955,000 | -13.4% |
| `blog` | Blood `--opt 3 --lto thin` | 867,776 | 870,000 | -0.3% |
| `bmap` | Blood `--opt 3 --lto thin` | 999,504 | 1,090,000 | -8.3% |
| `bgit` | Blood `--opt 3 --lto thin` | 1,039,624 | 1,200,000 | -13.4% |
| `bmermaid` | Blood `--opt 3 --lto thin` | 1,434,960 | 1,670,000 | -14.1% |
| `bimg` | Blood `--opt 3 --lto thin` | 1,940,392 | 1,980,000 | -2.0% |
| `bsql` | Blood `--opt s --lto thin` | 4,346,584 | 4,750,000 | -8.5% |
| **Total (16 bins)** | **100% Pure Blood** | **16,517,544** | **18,225,800** | **-9.4%** |

### 2d. Empirical `bsql` Opt-Level Spike (Pure Blood Zero-FFI, `bench.db` 50k Rows)

| Flag Set | Binary Size (B) | Delta vs `--opt 3` | `info` med / p95 (ms) | `query` 20 rows med / p95 (ms) | `GROUP BY` 50k rows med / p95 (ms) | Decision |
| :--- | ---: | ---: | ---: | ---: | ---: | :--- |
| `--opt 3 --lto thin` | 5,617,432 | baseline | 1.10 / 1.37 | 0.68 / 0.78 | 2.81 / 4.44 | baseline |
| `--opt s --lto thin` | **4,198,744** | **-25.3% (-1.42 MB)** | 1.30 / 1.59 | **0.64 / 0.77** | 3.14 / **4.19** | **Adopted** (post-upgrade `bsql` with `snap`+`diff`+header fast-path: `4,346,584 B`, `info` `0.91 ms`, `query` `0.60 ms`, `snap` `1.03 ms`) |
| `--opt z --lto thin` | 3,626,224 | -35.4% (-1.99 MB) | 1.12 / 1.29 | 0.64 / 0.89 | 3.58 / 4.21 | Rejected (+27.4% slower median on 50k-row scan) |

---

## 3. Historical Progression (`iter0` `v0.0.25` -> `iter7` Pure Blood)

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

*\*Effective file-size metadata throughput (`total_file_bytes / elapsed_s`): `bgguf` inspects header/KV/tensor tables via mmap without reading tensor weights, and `bparq` `info`/`stats` inspect exact Parquet footer metadata (`is_min_value_exact = true`, `is_max_value_exact = true`) without decompressing data pages.*
