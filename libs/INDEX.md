# Shared Blood Libraries Index (`libs/`)

Canonical catalog of the 5 pure-Blood (`v0.0.26`), zero-FFI, capability-confined shared libraries maintained in `blood-agent-tools` / `busyblood`.

## Catalog

| Library | `caps` | Key Exports | Local `.Path` Import | Public `.Git` Ready? | When to Use |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **`bcore`** (`libs/bcore`) | `[]` | `ArgCursor`, `ArgItem`, `split_flag_eq`, `strip_flag_prefix`, `strip_short_attached`, `take_flag_value`, `parse_u64_flag`, `parse_bool_flag`, `reject_flag_value`, `prescan_json`, `OutputBudget`, `apply_text_budget`, `UsageError`, `FlagError`, `CliError`, `TtyInputError`, `StreamLimitError`, `DEFAULT_PSEUDO_FILE_CAP`, `close_read_map_quiet`, `ScanStatus`, `io_error_code`, `format_io_kind`, `format_io_error`, `with_fallback_path`, `format_io_error_with_path`, `cap_utf8`, `fmt_fixed2`, `fmt_bytes_human`, `fmt_duration_ms`, `push_hex`, `hex_encode`, `TOOLKIT_VERSION`, `BLOOD_TOOLCHAIN_VERSION`, `format_version_text`, `format_version_json`, `format_version_output`, `scan_version_flag` (`v0.2.1+`: pure `cpu_arch_name(Option<std.os.CpuArch>)` + `arch: str` param, zero ambient host probes) | `Dep { name: "bcore", source: .Path { path: "../../libs/bcore" }, caps: [] }` | **Yes** (`v0.2.1+`: zero `deps`, zero FFI, zero ambient host probes) | Every Blood CLI or library needing pull-based arg parsing, `--version [--json]`, output budgets, UTF-8 capping, `ScanStatus`, or `IoError` formatting without granting host capabilities. |
| **`bjson`** (`libs/bjson`) | `[]` | `PrettyJson`, `push_json_indent`, `push_json_bytes_lossy`, `push_json_str_lossy`, `quote_bytes_lossy`, `ErrorJson`, `encode_error`, `encode_error_at`, `CliErrorJson`, `encode_cli_error`, `encode_cli_error_full` | `Dep { name: "bjson", source: .Path { path: "../../libs/bjson" }, caps: [] }` | **Yes** (leaf, zero `deps`, zero FFI) | Any Blood tool emitting streaming compact/pretty JSON, arbitrary/lossy-UTF-8 bytes in JSON strings, or uniform `{"ok":false,"code":...}` / `{"ok":false,"error":...}` payloads. |
| **`bseed`** (`libs/bseed`) | `[.Random]` | `random_sip_key`, `secure_map<K, V>`, `secure_map_with_capacity<K, V>`, `format_random_error` | `Dep { name: "bseed", source: .Path { path: "../../libs/bseed" }, caps: [.Random] }` | **Yes** (leaf, zero `deps`, zero FFI) | Production code constructing `std.crypto.SipKey` or `std.SecureMap` with fail-closed OS entropy (HashDoS protection; never falls back to a fixed key). |
| **`bio`** (`libs/bio`) | `[.Fs, .Stdio]` | `read_fd_bounded`, `map_opened_fd_bounded`, `open_ro_map_bounded`, `open_ro_map`, `open_ro_map_or_stream`, `read_file_text_bounded`, `write_stdout_bytes`, `write_stdout`, `fail_usage`, `emit_cli_error`, `emit_cli_error_full`, `stdin_is_tty`, `read_stdin_bounded`, `open_input_map` | `Dep { name: "bio", source: .Path { path: "../../libs/bio" }, caps: [.Fs, .Stdio] }` | **Yes at `v0.2.1+`** (bare `Dep { name: "bcore", caps: [] }` / `Dep { name: "bjson", caps: [] }` without `.Path`; `v0.2.0` was `.Path`-only) | CLIs needing bounded mmap/stream reads (with 0-byte `/proc/*` pseudo-file probing), broken-pipe-safe stdout, unified `--json` / text CLI error output, or non-TTY stdin guards. |
| **`btest`** (`libs/btest`) | `[]` | `test_sip_key`, `secure_map_deterministic<K, V>`, `secure_map_deterministic_with_capacity<K, V>`, `FailingRandom`, `TtyStdio`, `CliOutcome`, `is_help_ok`, `is_usage_error`, `is_runtime_error` | `test_deps: [ Dep { name: "btest", source: .Path { path: "../../libs/btest" }, caps: [] } ]` | **Yes** (leaf, zero `deps`; strictly `test_deps` only) | Unit tests verifying fail-closed `std.sys.Random` handling, interactive TTY stdin rejection, deterministic `SecureMap` keys, or CLI exit-code contracts (0 bytes in release binaries). |

### Import Constraints (`.Path` Local vs `.Git` Public)

- **Inside this workspace (`tools/*`):** use relative `.Path` imports (`../../libs/<pkg>` from `tools/<tool>/package.blood`) with explicit narrow `caps` matching the table above.
- **External repos via `.Git` (`v0.2.1+`):** ALL 5 libraries (`bcore`, `bjson`, `bseed`, `bio`, `btest`) are 100% `.Git`-importable at `v0.2.1+` using `source: .Git { url: "https://github.com/trykA123/busyblood.git", tag: "v0.2.1", path: "libs/<pkg>" }` (or `rev: "<commit-sha>"`). Importing `bio` automatically resolves its transitive workspace siblings `bcore` and `bjson` at the same commit. External local repos on the same host can also use `.Path` (relative path or checkout pointed to by `$BLOOD_LIBS`).
- **Blood `v0.0.26` `.Git` Library Authoring Rules (MANDATORY for `libs/*`):**
  1. **No ambient machine probes in `libs/*`:** Blood `v0.0.26` rejects ambient `std.os.host_arch_raw()` / `host_cpu` calls at `service_wiring` inside `.Git` dependencies. Pass host-probed values in explicitly (for example, pure `cpu_arch_name(Option<std.os.CpuArch>)` + `arch: str` parameter in `bcore/version.blood`) so pure libs stay 100% `caps: []`.
  2. **Bare sibling `Dep` declarations in `libs/*/package.blood`:** never use relative `source: .Path { path: "../..." }` inside `libs/*/package.blood` (`deps` or `test_deps`), because `blood pkg lock` rejects relative `.Path` deps inside external `.Git` packages (`external package dependencies must use locked names, not paths`). Use bare `Dep { name: "bcore", caps: [] }` so both local workspaces and external `.Git` consumers lock cleanly.
- **Never attach `btest` to production `deps`:** always declare `btest` under `test_deps` only so test mocks (`FailingRandom`, `TtyStdio`, `test_sip_key`) never ship in release binaries.

## Reuse-First Checklist

Before writing any utility function or CLI helper in a Blood tool, check in strict order:

1. **`std.*` (Blood standard library):** prefer `std.json.Writer`, `std.num.parse_u64`, `std.enc.hex_str`, `std.sys.Fs.mmap_ro_fd`, `std.sys.Stdio.write_out_or_broken_pipe`, `std.SecureMap`, and `std.simd.*`.
2. **`pkg/*` (locked official `.Blood` packages):** prefer `toml`, `yaml`, `md`, `diff`, `walk`, `git`, `bsqlite`, `regex`, `image`, `pty`, `watch`, `http`, `ui`.
3. **`libs/*` (this catalog):** reuse `bcore`, `bjson`, `bseed`, `bio`, and `btest` instead of hand-rolling:
   - `format_io_error` / `format_io_kind` / `io_error_code` -> use `bcore`
   - `push_json_bytes` / `push_json_str` / `quote_bytes_lossy` / `PrettyJson` -> use `bjson`
   - `CliErrorJson` / `ErrorJson` -> use `bjson` (and `bio.emit_cli_error`)
   - `--version` / `-V` / `--version --json` version structs (`"blood":"0.0.26"`) -> use `bcore.format_version_output` + `bcore.scan_version_flag`
   - OS-seeded SipHash keys / `SecureMap` wrappers (`os_sip_key`, `secure_map_seeded`) -> use `bseed`
   - `ArgCursor`, `OutputBudget`, `cap_utf8`, `ScanStatus` -> use `bcore`
   - bounded mmap / 0-byte `/proc/*` probing / broken-pipe-safe stdout / non-TTY stdin -> use `bio`
4. **Keep domain logic local:** do NOT move tool-specific parsers, domain schemas, or single-tool formatters into `libs/*`. Shared libs must remain zero-domain, zero-FFI, and minimal-capability.

## Continuous Extraction & Update Protocol

**Trigger:** promote a helper or contract primitive into `libs/*` whenever either:
- It is reused (or needed) across `>= 2` Blood tools or repos, OR
- It establishes a new Blood `v0.0.26` safety or CLI contract primitive (for example: uniform `--version --json`, `CliErrorJson`, `OutputBudget`, fail-closed OS entropy, or bounded `/proc/*` probing).

**Extraction steps:**
1. Add the primitive to the narrowest matching library under `libs/<pkg>/`, preserving zero FFI and minimal `caps` (`[]` for `bcore`/`bjson`/`btest`, `[.Random]` for `bseed`, `[.Fs, .Stdio]` for `bio`).
2. Add focused unit tests in `libs/<pkg>/<pkg>_tests.blood` (using `btest` layers such as `FailingRandom` or `TtyStdio` for fail-closed paths).
3. Switch all duplicate consumers to depend on `libs/<pkg>` and delete the hand-rolled copies.
4. Run workspace verification:
   ```sh
   blood --frozen check && blood lint && blood test && sh scripts/verify-caps.sh && sh scripts/test-git-libs.sh
   gantry ci hygiene --no-em-dash --no-en-dash --no-unicode-dashes .
   ```
5. Update this `libs/INDEX.md` (catalog table and exports) and append the change to project `NOTES.md`.
6. When ready to publish to the `busyblood` mirror, run `sh scripts/sync-public.sh --dry-run --verify` first (and `--commit --branch <name>` for explicit owner review/push).

## Closed-Loop `rsi-agents` Verification

Keep shared-library reuse measurable and self-enforcing with `rsi`:

1. **Harvest duplication signals across Blood repos (strictly read-only):**
   ```sh
   rsi init-scratch "$PWD/.rsi-scratch" --json
   rsi harvest --blood-root <blood-repo-1> --blood-root <blood-repo-2> \
     --out "$PWD/.rsi-scratch/signals.jsonl" --json
   ```
   Recurring signals (`blood_lib_duplication` under skill `blood-libs`) feed directly into `rsi synth` and prioritize the next extraction pass.
2. **Gate the `blood-libs` S2EBench tasks (`s2e-33..35`):**
   - `s2e-33-blood-libs-reuse` (discriminative: wire `bcore`/`bjson` instead of duplicating `format_io_error` and `push_json_str`)
   - `s2e-34-blood-libs-extract` (discriminative: extract a helper duplicated across 2 tools into `libs/bcore` + `bcore_tests.blood` + `libs/INDEX.md`)
   - `s2e-35-blood-libs-canary` (canary: keep single-tool domain logic local without polluting `libs/*`)
   ```sh
   rsi freeze-tests <task_dir> --receipt-dir "$PWD/.rsi-scratch/receipts" \
     --controller-key "$PWD/.rsi-scratch/controller.key" --json
   rsi gate-task <task_dir> --receipt-dir "$PWD/.rsi-scratch/receipts" \
     --controller-key "$PWD/.rsi-scratch/controller.key" \
     --scratch-root "$PWD/.rsi-scratch/scratch" --explain --json
   ```
3. **Promote durable lessons from `NOTES.md` to an L2 skill (approval-gated, zero L0+L1 growth):**
   ```sh
   rsi notes-promote --notes <NOTES.md> --skill <SKILL.md> --json
   ```
4. **Verify uplift and zero canary regressions via matched firewalled A/B + 4-gate promotion:**
   ```sh
   rsi ab --skill <SKILL.md> --task 's2e-3[345]-blood-libs-*' \
     --tasks-root <tasks_root> --runner '<cmd>' \
     --budget-mode full-promote --trials 3 \
     --out "$PWD/.rsi-scratch/ab_promote.json" --json
   rsi promote --input <candidate_report.json> \
     --receipt-dir "$PWD/.rsi-scratch/receipts" \
     --controller-key "$PWD/.rsi-scratch/controller.key" \
     --out "$PWD/.rsi-scratch/promote_report.json" --explain --json
   ```
