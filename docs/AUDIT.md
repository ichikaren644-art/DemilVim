# Repository audit — Phase 1

Date: 2026-11-30. Scope: `~/neovide-android`.

## 1. What the project actually is

A single-APK, on-device-built fork of Neovide 0.17.4 (`neovide/`, upstream commit
`4b197d0`) with extensive uncommitted Android adaptations. The APK packages a
Rust `cdylib` as `libneovide.so` for `android.app.NativeActivity`, plus an
offline Neovim runtime, LazyVim plugins, fonts and a bundled Python runtime.

Neovim does **not** run inside the APK as the primary server. The APK wakes
Termux via `com.termux.RUN_COMMAND`; Termux starts a supervised headless Neovim
on `127.0.0.1:7777`. This is the correct foundation: it preserves Termux's
Bionic-compatible package environment and avoids copying a full Linux userspace
into the APK.

## 2. Build system

- `env.sh`: constructs a fake NDK sysroot from Termux include/lib.
- `bin/clang-android` / `bin/clangpp-android`: tuned Python wrappers mapping
  `-lc++_static` → `-lc++_shared` and dropping `-lc++abi`.
- `neovide/.cargo/config.toml`: Android target/linker configuration.
- `cargo build --release --target aarch64-linux-android --lib`: the only valid
  build command; the binary target fails on `ALooper_pollAll`.
- `package-apk.sh`: `aapt2` link → zip injection → 16 KiB `.so` alignment →
  apksigner v2/v3 with `debug.jks`.
- `run-on-device.sh`: install/launch/logs helper. Default APK path now fixed to
  `/sdcard/Download/neovide-install.apk`.
- `collect-nvim.sh` / `collect-python.sh`: asset collectors. `collect-nvim.sh`
  now includes Python in the extraction manifest.

## 3. Runtime inventory

| Asset | Size/count | Purpose |
|---|---|---|
| `assets/nvim` | ~9.4 MB, 14 files | Neovim 0.12.6 + shared libs, probe only |
| `assets/runtime` | 2,099 files | Neovim runtime |
| `assets/data/nvim/lazy` | 46 plugin dirs | Offline LazyVim bundle pinned by `lazy-lock.json` |
| `assets/data/nvim/site/parser` | 30 parsers | Tree-sitter |
| `assets/config/nvim` | 19 files | DemilVim/LazyVim config |
| `assets/fonts` | 4 TTFs | JetBrainsMono Nerd Font |
| `assets/python` | 670 files, ~32 MB | Python 3.14 runtime (no site-packages) |
| `assets/manifest.txt` | 9,874 files | Explicit extraction list for Android AssetManager |

## 4. Rust/Android integration detail

- `android_main()` in `neovide/src/main.rs` runs `bootstrap_android()` before
  entering the winit loop. Termux wake/retry can block up to 60 s (ANR risk).
- `configure_termux_nvim_server()` forces `NEOVIDE_SERVER=127.0.0.1:7777`,
  publishes the address file and wakes Termux through `RUN_COMMAND`.
- JNI bridges: `android_clipboard.rs` (CharSequence.toString avoids crashes),
  `android_window.rs` (system bar colors, `Window.setLayout` resize),
  `android_server.rs` (Termux wake and exception diagnostics).
- Rendering: Skia GL via glutin/EGL; `resume()` recreates the EGLSurface after
  native-window recreation. No Vulkan implementation exists.
- Vendored winit adds ACTION_SCROLL → mouse wheel and Android modifier-state
  fixes in `vendor/winit/src/platform_impl/android/`.
- Touch/keyboard state lives in `window/wrapper/mod.rs` and `mouse_manager.rs`;
  all overlay state is global/thread-local and broadcast to all routes.
- The Skia keyboard is intentional: there is no Android IME, and RPC cannot
  show it; `KEY` is the only reveal path.

## 5. What works

- NativeActivity APK installs and runs with GLES rendering.
- Touch → mouse, long-press drag → Visual selection, swipe → wheel on real grid.
- Rust/Skia coding keyboard with symbols, modifiers, key repeat and settings.
- Clipboard, resize, Termux wake and theme JNI bridges.
- Supervised Termux Neovim with detach-safe quit semantics.
- Offline LazyVim, Noice command popup, Catppuccin-derived Android rice.
- OpenCode TUI with prompt sending, scrolling, paste and session commands.
- Dashboard window stacking guard.
- Runtime health status at `/sdcard/Download/neovide-runtime.json` via
  `start-termux-neovide.sh --status`.

## 5. Technical debt

1. No authenticated IPC. Neovim RPC is loopback TCP only.
2. No OpenCode API bridge; integration is terminal keystrokes.
3. No foreground service; Termux `RUN_COMMAND` lifecycle is weak.
4. No automated benchmark suite.
5. Hardcoded absolute paths reduce portability.
6. Debug manifest: `debuggable=true`, targetSdk 28, legacy storage permissions.
7. Config sync used to overwrite user edits; now defaults to add-only with
   `NEOVIDE_SYNC_CONFIG=force` backup behavior.
8. Several legacy APKs/backups are preserved; release cleanup needs approval.
9. Missing debuggers/LSPs: `rust-analyzer`, LLDB, GDB, Go.
10. OpenCode bridge assumes fixed job readiness delays and has no touch-native
    approval UI.

## 6. Preserve

Do not delete: `backup-java-bridge-v1`, `backup-pre-java-bridge`, legacy APKs,
`debug.jks`, collector scripts, `assets/`, `.bashrc` autostart, or the
Termux-hosted server design. They are working history and rollback material.

## 7. Verified OpenCode CLI capabilities

`opencode v2.3.2` exposes: TUI, `run`, `session list/export/import`, `serve`
(v2 API with password auth), `api`, `acp`, `mcp`, `auth`, `models`, `pair`, and
`service start/stop/status`. CLI `api` expects `OPENCODE_PASSWORD` for a
standalone `serve` instance; the generated password is printed at startup.
This is the basis for the API bridge in Phase 7.
