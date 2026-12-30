# Shared Frontend/UI Blood Libraries Index (`libs-ui/`)

Companion pure-Blood (`v0.0.28`) shared library workspace for Blood GUI (`pkg/ui` / `wgpu`), TUI (`pkg/terminal`), motion (`pkg/motion`), and syntax (`pkg/syntax`) applications.

This workspace (`libs-ui/workspace.blood`) is intentionally separate from the root `workspace.blood` so headless CLI tools (`busyblood` and `tools/*`) retain zero GPU, windowing, or UI package dependencies.

Cross-links:
- Backend/core shared libraries: [`../libs/INDEX.md`](../libs/INDEX.md)
- Blood `0.0.28` polyfill graduation registry: [`../libs/POLYFILLS.md`](../libs/POLYFILLS.md)

## Catalog

| Library | `caps` | GPU / FFI Dep | Key Exports | Local `.Path` Import | When to Use |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **`bui_tokens`** (`libs-ui/bui_tokens`) | `[]` | None (pure `std` math) | `Rgb8`, `RgbaLinear`, `TokenColor`, `ThemeMode`, `TypeStyle`, `TypeScale`, `SpacingScale`, `RadiusScale`, `Palette`, `AnsiPalette`, `hex_to_rgb8`, `srgb_channel_to_linear`, `linear_channel_to_srgb`, `srgb_hex_to_linear`, `contrast_ratio`, `nested_radius`, `DURATION_*_MS`, `PRESS_SCALE`, `SPRING_SETTLE_POS_PX`, `SPRING_SETTLE_VEL_PX_S`, `SpringSpec`, `SpringState`, `cubic_bezier_eval`, `ease_house_tween`, `ease_theme_reveal`, `FrameClock` | `Dep { name: "bui_tokens", source: .Path { path: "<repo>/libs-ui/bui_tokens" }, caps: [] }` | Any Blood GUI (`pkg/ui`) or TUI (`pkg/terminal`) app needing House design-system Night/Day color tokens, opaque linear-light dividers, WCAG contrast ratios, spacing/radius/type scales, interruptible springs, or zero-frames-at-rest `Runner.next` animation clocks. |

## Authoring Laws

Guidelines for adding, updating, and extending reusable frontend/UI primitives under `libs-ui/` (e.g., future `bui_widgets`, `bui_terminal`, `bui_syntax` once a helper is proven across `>= 2` UI apps), subject to these mandatory laws:

1. **Workspace isolation:** keep `libs-ui/workspace.blood` separate from the root CLI workspace (`grants: []`, zero GPU deps in headless CLIs).
2. **Minimal capabilities & zero FFI in pure layers:** pure token, layout-math, and clock libraries MUST keep `caps: []` and zero FFI so both GUI (`pkg/ui`) and TUI (`pkg/terminal`) apps can import them freely.
3. **Blood `v0.0.28` `.Git` publishability:**
   - Zero ambient OS probes (`std.os.host_arch_raw()`, `std.os.host_cpu()`) anywhere inside `libs-ui/*`.
   - Use bare sibling `Dep` names (`Dep { name: "bui_tokens", caps: [] }`) rather than `../` `.Path` deps inside `libs-ui/*/package.blood`.
4. **Structural & Blood `0.0.28` UI invariants:**
   - Every `.blood` file strictly `<= 450` NBNC LOC; zero em/en dashes.
   - `@derive(Copy)` ONLY on small all-Copy structs `<= 64` bytes; omit `@derive(Copy)` on larger structs (`Palette`, `AnsiPalette`, `TypeScale`) to satisfy `large_copy_struct`. Never write `@derive(Clone)` (auto-derived).
   - Structural dividers use explicit opaque linear-light tokens (`alpha = 1.0`, e.g. `Palette.link` and `Palette.rim`) rather than low-alpha white hairlines.
   - Zero frames at rest: `FrameClock.next_wake_ns()` returns `.None` at rest so `ui.app.Runner.next` schedules `sh.at(...)` ONLY while `is_animating()` is true.
   - Always advance `FrameClock.advance(ev.time_ns)` BEFORE stamping animation or toast deadlines.
   - Tag every Blood `0.0.28` workaround with `// blood-polyfill(0.0.28): <gap> -> retire when <upstream feature> lands` and register it in `../libs/POLYFILLS.md`.

## Verification Gate

Run inside `libs-ui/` before committing any change:

```sh
cd libs-ui
blood --frozen check && blood lint && blood test
```
