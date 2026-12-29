# Blood `0.0.26` Polyfill Graduation Registry (`libs/POLYFILLS.md`)

Authoritative registry of pure-Blood `0.0.26` polyfills, shims, and stdlib/ecosystem workarounds maintained across our Blood repositories.

## Policy: Build Ahead, Tag Cleanly, Graduate on Upgrade

Every Blood `0.0.26` workaround carries a structured single-line marker directly above its implementation so shims can be audited and retired cleanly on Blood compiler upgrades (`0.0.27+` -> `1.0` stable):

```blood
// blood-polyfill(0.0.26): <missing feature> -> retire when <upstream std/pkg feature> lands
```

Avoid untagged `// TODO(blood 0.0.26)` or `// workaround ... 0.0.26` comments so every shim remains discoverable.

## Active `0.0.26` Polyfill Registry

| Marker Tag | Location | `0.0.26` Gap | Upstream Graduation Target | Retirement Checklist |
| :--- | :--- | :--- | :--- | :--- |
| `// blood-polyfill(0.0.26): slice_str_membership` | `libs/bwalk/classify.blood` (`str_in_slice`) | Borrowed slices `[T]` lack a built-in `.contains(x)` method (only `Vec<T>` exposes `.contains`). | `std` slice `.contains<T: Eq>([T], T) -> bool` | Replace `str_in_slice` callers with slice `.contains`, remove local shim, keep thin deprecated alias or update `bwalk` tests. |
| `// blood-polyfill(0.0.26): ascii_lower_method` | `libs/blex/scan.blood`, `libs/bwalk/classify.blood` (`ascii_lower`) | `str` lacks a method-syntax `.to_ascii_lowercase()` helper (`std.text.ascii_lower_str` exists as a free function; earlier code hand-rolled byte loops). | `str.to_ascii_lowercase()` in `std.text` | Inline `.to_ascii_lowercase()` across `blex`, `bwalk`, and downstream tools; verify ASCII boundary tests remain green. |
| `// blood-polyfill(0.0.26): linear_fnmatch_glob` | `libs/bwalk/glob.blood` (`fnmatch_bytes`, `glob_match`) | Neither `std.path` nor official `pkg/walk` provides a linear-time non-backtracking `*`/`?`/`[...]` fnmatch matcher. | `std.path.glob_match` or official `pkg/glob` | Benchmark upstream matcher for linear worst-case time on adversarial `*a*a*a*b` inputs; replace `fnmatch_bytes` if equivalent or faster. |
| `// blood-polyfill(0.0.26): confined_nofollow_walk` | `libs/bwalk/walk.blood` (`resolve_confined`, `walk_dir_sorted`) | `std.sys.Fs` lacks capability-scoped `DirHandle` / `openat2(RESOLVE_BENEATH)` for atomic symlink-escape-proof traversal. | `std.sys.DirHandle` / `openat2` confined walk API | Migrate `resolve_confined` and `walk_dir_sorted` onto native dir-fd opens; re-run dangling-symlink and traversal escape tests. |
| `// blood-polyfill(0.0.26): lossy_utf8_json_quote` | `libs/bjson/quote.blood` (`push_json_bytes_lossy`, `push_json_str_lossy`) | `std.json.push_str` requires valid UTF-8 `str`; arbitrary byte slices need manual RFC 8259 + `\ufffd` escaping. | `std.json.push_bytes_lossy(mut Bytes, [u8])` | Delegate `bjson.push_json_bytes_lossy` to `std.json` and run `bjson_tests` surrogate/invalid-UTF-8 vectors. |
| `// blood-polyfill(0.0.26): rfc8259_strict_dup_keys` | `tools/bjsonl/audit.blood` | `std.json.Cursor` / `std.json.decode` does not enforce RFC 8259 duplicate-key rejection on untrusted JSON objects. | `std.json.DecodeOptions { reject_duplicate_keys: true }` | Switch strict JSON validators to `std.json` strict mode and confirm duplicate-key negative tests still fail closed. |
| `// blood-polyfill(0.0.26): linux_proc_psi_meminfo` | `libs/bsched/proc_parse.blood`, `libs/bio/file.blood` (`open_ro_map_or_stream`) | `std.sys` exposes no host memory/PSI telemetry API, and `mmap_ro_fd` fails on 0-length Linux `/proc/*` pseudo-files without a bounded stream fallback. | `std.sys` host telemetry or unified bounded pseudo-file reader | Simplify `open_ro_map_or_stream` if `std.sys.Fs` handles 0-len pseudo-files natively; keep `bsched` pure parsers for offline testing. |
| `// blood-polyfill(0.0.26): git_dep_ambient_host_arch` | `libs/bcore/version.blood` (`cpu_arch_name`) | External `.Git` dependencies fail `service_wiring` if any function calls `std.os.host_arch_raw()` or `std.os.host_cpu()`. | Pure compile-time target arch constant usable in `.Git` deps | Re-test `scripts/test-git-libs.sh` on upgraded Blood; keep explicit `arch: str` overload for deterministic tests. |
| `// blood-polyfill(0.0.26): pure_srgb_and_frame_clock` | `libs-ui/bui_tokens/tokens.blood`, `libs-ui/bui_tokens/motion.blood` | `pkg/ui` and `pkg/color` couple UI tokens and `Runner.next` clock logic to GUI/FFI packages; headless TUI and pure tests need zero-GPU `caps: []` helpers. | Zero-GPU pure `pkg/ui.tokens` / `FrameClock` split upstream | Keep `bui_tokens` House palette wrappers, delegate sRGB transfer and clock primitives upstream once zero-GPU pure packages land. |

## Graduation Checklist on Every Blood Compiler Upgrade (`0.0.27+` -> `1.0`)

1. Bump `toolchain: "<new_ver>"` in `workspace.blood` and `libs-ui/workspace.blood` (plus consumer `package.blood` manifests).
2. Scan all `// blood-polyfill(` markers across `libs/`, `libs-ui/`, and `tools/`.
3. Inspect upstream changes with `blood guide upgrading` and `blood map --sig 'std.*'`.
4. For each flagged polyfill:
   - **Retire:** switch callers to the new `std`/`pkg` API, delete the polyfill, and remove its row here.
   - **Simplify & re-tag:** slim the wrapper and update the comment to `// blood-polyfill(<new_ver>): ...`.
   - **Retain:** verify the upstream gap still exists, update the comment version to `<new_ver>`, and note the verification date here.
5. Re-run all workspace gates (`blood --frozen check`, `blood lint`, `blood test`, `sh scripts/verify-caps.sh`, `sh scripts/test-git-libs.sh`).
