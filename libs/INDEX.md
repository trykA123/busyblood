# Shared Blood Libraries Index (`libs/`)

Canonical catalog of the 8 pure-Blood (`v0.0.26`), zero-FFI, capability-confined backend/core shared libraries maintained in `busyblood`.

Companion catalogs:
- Frontend/UI shared libraries (separate zero-GPU-leak workspace for `pkg/ui`, `pkg/terminal`, `pkg/motion`, `pkg/syntax`): [`../libs-ui/INDEX.md`](../libs-ui/INDEX.md)
- Blood `0.0.26` build-ahead & polyfill graduation registry: [`POLYFILLS.md`](POLYFILLS.md)

## Catalog

| Library | `caps` | Key Exports | Local `.Path` Import | Public `.Git` Ready? | When to Use |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **`bcore`** (`libs/bcore`) | `[]` | `ArgCursor`, `ArgItem`, `split_flag_eq`, `strip_flag_prefix`, `strip_short_attached`, `take_flag_value`, `parse_u64_flag`, `parse_bool_flag`, `reject_flag_value`, `prescan_json`, `OutputBudget`, `apply_text_budget`, `UsageError`, `FlagError`, `CliError`, `TtyInputError`, `StreamLimitError`, `DEFAULT_PSEUDO_FILE_CAP`, `close_read_map_quiet`, `ScanStatus`, `io_error_code`, `format_io_kind`, `format_io_error`, `with_fallback_path`, `format_io_error_with_path`, `cap_utf8`, `fmt_fixed2`, `fmt_bytes_human`, `fmt_duration_ms`, `push_hex`, `hex_encode`, `TOOLKIT_VERSION`, `BLOOD_TOOLCHAIN_VERSION`, `format_version_text`, `format_version_json`, `format_version_output`, `scan_version_flag` (`v0.2.1+`: pure `cpu_arch_name(Option<std.os.CpuArch>)` + `arch: str` param, zero ambient host probes) | `Dep { name: "bcore", source: .Path { path: "../../libs/bcore" }, caps: [] }` | **Yes** (`v0.2.1+`: zero `deps`, zero FFI, zero ambient host probes) | Every Blood CLI or library needing pull-based arg parsing, `--version [--json]`, output budgets, UTF-8 capping, `ScanStatus`, or `IoError` formatting without granting host capabilities. |
| **`bjson`** (`libs/bjson`) | `[]` | `PrettyJson`, `push_json_indent`, `push_json_bytes_lossy`, `push_json_str_lossy`, `quote_bytes_lossy`, `ErrorJson`, `encode_error`, `encode_error_at`, `CliErrorJson`, `encode_cli_error`, `encode_cli_error_full` | `Dep { name: "bjson", source: .Path { path: "../../libs/bjson" }, caps: [] }` | **Yes** (leaf, zero `deps`, zero FFI) | Any Blood tool emitting streaming compact/pretty JSON, arbitrary/lossy-UTF-8 bytes in JSON strings, or uniform `{"ok":false,"code":...}` / `{"ok":false,"error":...}` payloads. |
| **`bsched`** (`libs/bsched`) | `[]` | `ParseError`, `PsiSample`, `MemSample`, `parse_psi_memory`, `parse_psi_cpu`, `parse_meminfo`, `parse_cpu_online`, `parse_cpuinfo_count`, `fmt_bp_pct`, `Bucket`, `default_ram_mb`, `classify_command`, `PolicyConfig`, `WaitReason`, `AdmitDecision`, `BudgetState`, `med_slot_limit`, `default_max_ram_mb`, `recommend_jobs`, `recommend_jobs_with_cpu`, `recommend_cgroup_memory_high_mb` | `Dep { name: "bsched", source: .Path { path: "../../libs/bsched" }, caps: [] }` | **Yes** (bare `Dep { name: "bcore", caps: [] }`, zero FFI, zero ambient host probes) | Schedulers, build wrappers (`bslot`), and CI tools needing fail-closed Linux PSI/meminfo parsing, bucket classification, 2D CPU+RAM admission control, or adaptive concurrency scaling. |
| **`bseed`** (`libs/bseed`) | `[.Random]` | `random_sip_key`, `secure_map<K, V>`, `secure_map_with_capacity<K, V>`, `format_random_error` | `Dep { name: "bseed", source: .Path { path: "../../libs/bseed" }, caps: [.Random] }` | **Yes** (leaf, zero `deps`, zero FFI) | Production code constructing `std.crypto.SipKey` or `std.SecureMap` with fail-closed OS entropy (HashDoS protection; never falls back to a fixed key). |
| **`bio`** (`libs/bio`) | `[.Fs, .Stdio]` | `read_fd_bounded`, `map_opened_fd_bounded`, `open_ro_map_bounded`, `open_ro_map`, `open_ro_map_or_stream`, `read_file_text_bounded`, `write_stdout_bytes`, `write_stdout`, `fail_usage`, `emit_cli_error`, `emit_cli_error_full`, `stdin_is_tty`, `read_stdin_bounded`, `open_input_map` | `Dep { name: "bio", source: .Path { path: "../../libs/bio" }, caps: [.Fs, .Stdio] }` | **Yes at `v0.2.1+`** (bare `Dep { name: "bcore", caps: [] }` / `Dep { name: "bjson", caps: [] }` without `.Path`; `v0.2.0` was `.Path`-only) | CLIs needing bounded mmap/stream reads (with 0-byte `/proc/*` pseudo-file probing), broken-pipe-safe stdout, unified `--json` / text CLI error output, or non-TTY stdin guards. |
| **`blex`** (`libs/blex`) | `[]` | `is_ident_b`, `ascii_lower`, `strip_source`, `strip_comments_bytes`, `blank_strings_and_comments_bytes`, `strip_comments`, `blank_strings_and_comments`, `strip_comments_and_strings`, `strip_rust_cfg_test_bytes`, `strip_rust_cfg_test`, `count_nbnc_lines`, `count_nbnc`, `count_rust_prod_nbnc` | `Dep { name: "blex", source: .Path { path: "../../libs/blex" }, caps: [] }` | **Yes** (leaf, zero `deps`, zero FFI, zero ambient host probes) | Static analyzers, LOC counters, and code scanners needing polyglot comment/string state-machine lexing (Python, Rust, Blood, JS/TS, Go, C/C++, Java, Kotlin, Shell, SQL), scoped Rust `#[cfg(test)]` exclusion, and exact NBNC line counting. |
| **`bwalk`** (`libs/bwalk`) | `[.Fs]` | `SKIP_DIRS`, `TEST_DIRS`, `TEST_SUFFIXES`, `str_in_slice`, `ascii_lower`, `is_default_skip_dir`, `language_for_path`, `is_test_path`, `fnmatch_bytes`, `glob_match`, `is_ignored_relpath`, `matches_any_glob`, `normalize_posix`, `rel_display`, `is_under_root`, `commonpath_parent`, `WalkError`, `WalkOptions`, `path_exists_safe`, `resolve_confined`, `infer_root_by_markers`, `walk_dir_sorted`, `walk_repo`, `walk_repo_rel`, `expand_cli_paths`, `read_file_bounded`, `read_file_text_bounded_lossy` | `Dep { name: "bwalk", source: .Path { path: "../../libs/bwalk" }, caps: [.Fs] }` | **Yes** (leaf, zero `deps`, zero FFI, zero ambient host probes) | Repo walkers, static gates, and tools needing deterministic sorted symlink-safe directory traversal, root-confined path resolution, linear-time fnmatch ignore globs, language/test classification, and `O_NOFOLLOW` bounded file reads. |
| **`btest`** (`libs/btest`) | `[]` | `test_sip_key`, `secure_map_deterministic<K, V>`, `secure_map_deterministic_with_capacity<K, V>`, `FailingRandom`, `TtyStdio`, `CliOutcome`, `is_help_ok`, `is_usage_error`, `is_runtime_error` | `test_deps: [ Dep { name: "btest", source: .Path { path: "../../libs/btest" }, caps: [] } ]` | **Yes** (leaf, zero `deps`; strictly `test_deps` only) | Unit tests verifying fail-closed `std.sys.Random` handling, interactive TTY stdin rejection, deterministic `SecureMap` keys, or CLI exit-code contracts (0 bytes in release binaries). |

### Import Constraints (`.Path` Local vs `.Git` Public)

- **Inside this workspace (`tools/*`):** use relative `.Path` imports (`../../libs/<pkg>` from `tools/<tool>/package.blood`) with explicit narrow `caps` matching the table above.
- **External repos via `.Git` (`v0.2.1+`):** ALL 8 libraries (`bcore`, `bjson`, `bsched`, `bseed`, `bio`, `blex`, `bwalk`, `btest`) are 100% `.Git`-importable using `source: .Git { url: "https://github.com/trykA123/busyblood.git", tag: "v0.2.2", path: "libs/<pkg>" }` (or `rev: "<commit-sha>"`). Importing `bio` or `bsched` automatically resolves transitive workspace siblings (`bcore`, `bjson`) at the same commit. External local repos on the same host can also use `.Path` (relative path or checkout pointed to by `$BLOOD_LIBS`).
- **Blood `v0.0.26` `.Git` Library Authoring Rules (MANDATORY for `libs/*`):**
  1. **No ambient machine probes in `libs/*`:** Blood `v0.0.26` rejects ambient `std.os.host_arch_raw()` / `host_cpu` calls at `service_wiring` inside `.Git` dependencies. Pass host-probed values in explicitly (for example, pure `cpu_arch_name(Option<std.os.CpuArch>)` + `arch: str` parameter in `bcore/version.blood`) so pure libs stay 100% `caps: []`.
  2. **Bare sibling `Dep` declarations in `libs/*/package.blood`:** never use relative `source: .Path { path: "../..." }` inside `libs/*/package.blood` (`deps` or `test_deps`), because `blood pkg lock` rejects relative `.Path` deps inside external `.Git` packages (`external package dependencies must use locked names, not paths`). Use bare `Dep { name: "bcore", caps: [] }` so both local workspaces and external `.Git` consumers lock cleanly.
- **Never attach `btest` to production `deps`:** always declare `btest` under `test_deps` only so test mocks (`FailingRandom`, `TtyStdio`, `test_sip_key`) never ship in release binaries.

## Reuse-First Checklist

Before writing any utility function or CLI helper in a Blood tool, check in strict order:

1. **`std.*` (Blood standard library):** prefer `std.json.Writer`, `std.num.parse_u64`, `std.enc.hex_str`, `std.sys.Fs.mmap_ro_fd`, `std.sys.Stdio.write_out_or_broken_pipe`, `std.SecureMap`, and `std.simd.*`.
2. **`pkg/*` (locked official `.Blood` packages):** prefer `toml`, `yaml`, `md`, `diff`, `walk`, `git`, `bsqlite`, `regex`, `image`, `pty`, `watch`, `http`, `ui`.
3. **`libs/*` (this catalog):** reuse `bcore`, `bjson`, `bsched`, `bseed`, `bio`, `blex`, `bwalk`, and `btest` instead of hand-rolling:
   - `format_io_error` / `format_io_kind` / `io_error_code` -> use `bcore`
   - `push_json_bytes` / `push_json_str` / `quote_bytes_lossy` / `PrettyJson` -> use `bjson`
   - `CliErrorJson` / `ErrorJson` -> use `bjson` (and `bio.emit_cli_error`)
   - `--version` / `-V` / `--version --json` version structs (`"blood":"0.0.26"`) -> use `bcore.format_version_output` + `bcore.scan_version_flag`
   - OS-seeded SipHash keys / `SecureMap` wrappers (`os_sip_key`, `secure_map_seeded`) -> use `bseed`
   - `ArgCursor`, `OutputBudget`, `cap_utf8`, `ScanStatus` -> use `bcore`
   - bounded mmap / 0-byte `/proc/*` probing / broken-pipe-safe stdout / non-TTY stdin -> use `bio`
   - polyglot comment/string stripping, scoped Rust `#[cfg(test)]` exclusion, NBNC LOC counting -> use `blex`
   - symlink-safe sorted repo walking, `resolve_confined`, fnmatch globs, `language_for_path`, `is_test_path` -> use `bwalk`
4. **Keep domain logic local:** do NOT move tool-specific parsers, domain schemas, or single-tool formatters into `libs/*`. Shared libs must remain zero-domain, zero-FFI, and minimal-capability.

## Continuous Extraction & Update Protocol

**Trigger:** promote a helper or contract primitive into `libs/*` whenever either:
- It is reused (or needed) across `>= 2` Blood tools or repos, OR
- It establishes a new Blood `v0.0.26` safety or CLI contract primitive (for example: uniform `--version --json`, `CliErrorJson`, `OutputBudget`, fail-closed OS entropy, or bounded `/proc/*` probing).

**Extraction steps:**
1. Add the primitive to the narrowest matching library under `libs/<pkg>/`, preserving zero FFI and minimal `caps` (`[]` for `bcore`/`bjson`/`bsched`/`blex`/`btest`, `[.Random]` for `bseed`, `[.Fs]` for `bwalk`, `[.Fs, .Stdio]` for `bio`).
2. Add focused unit tests in `libs/<pkg>/<pkg>_tests.blood` (using `btest` layers such as `FailingRandom` or `TtyStdio` for fail-closed paths).
3. Switch all duplicate consumers to depend on `libs/<pkg>` and delete the hand-rolled copies.
4. Run workspace verification:
   ```sh
   blood --frozen check && blood lint && blood test && sh scripts/verify-caps.sh && sh scripts/test-git-libs.sh
   ```
5. Update this `libs/INDEX.md` (catalog table and exports) and append the change to project `NOTES.md`.
6. When ready to publish to the `busyblood` mirror, run `sh scripts/sync-public.sh --dry-run --verify` first (and `--commit --branch <name>` for explicit owner review/push).

