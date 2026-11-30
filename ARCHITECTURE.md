# DemilVim Android IDE — Architecture

Status: **Phase 1 audit in progress.** This document describes the current
implementation and the target architecture. It does not claim unimplemented
features are finished.

## Device and build context

- Device: Oppo Pad 3 / OnePlus OPD2408, ARM64 (`arm64-v8a`), Android 15 (API 35), 12 GB RAM.
- GPU: Mali-G615 MC6. Rendering path must be benchmarked on this GPU; Vulkan is
  not assumed to be superior to OpenGL ES.
- On-device toolchain: Rust 1.100, Clang 21, CMake 4.5, Ninja, Python 3.14,
  Node 24, Bun 1.4, Git 2.56, Neovim 0.12.6, OpenCode 2.3.2.
- Build model: everything is built on-device in Termux; no host cross-compiler.

## Current implementation (what exists today)

### APK and native application

- Package: `dev.neovide.android`, `android.app.NativeActivity`, `hasCode=false`.
- Native library: `libneovide.so` built from `neovide/` (Rust cdylib).
- Packaging: `package-apk.sh` builds a minimal APK with `aapt2`, appends native
  libraries and `assets/`, then aligns and signs with v2/v3.
- Current packaged APK hash: see `BUILDING.md`; it changes on every release.

### Neovide GUI

- Upstream Neovide is vendored in `neovide/` (upstream commit `4b197d0`, version
  0.17.4), with substantial uncommitted Android adaptations.
- Renderer: Skia over an Android OpenGL ES surface (`src/renderer/opengl.rs`),
  with Android-specific frame pacing/vsync work.
- Touch state machine in `src/window/wrapper/mod.rs`:
  tap → mouse click, long-press drag → Visual selection, quick swipe → wheel
  toward the real Neovim grid id, border drag → window resize.
- Rust/Skia virtual keyboard: QWERTY with brackets/symbols, wide SPC, repeatable
  keys (180 ms then 28 ms), modifier toggles, settings and hide controls.
- Android JNI bridges: clipboard, window resize, Termux wake, system/navigation
  bar colors, exception diagnostics.
- Hardware keyboard first key hides the Skia keyboard and suppresses it until `KEY`.

### Neovim / runtime

- Neovim runs as a headless TCP server at `127.0.0.1:7777`, started by
  `start-termux-neovide.sh` from Termux.
- The supervisor uses `flock`, `setsid nohup`, and restarts Neovim if it exits.
- A health/status endpoint is exposed through
  `start-termux-neovide.sh --status`, writing JSON to
  `/sdcard/Download/neovide-runtime.json`.
- Config sync is add-only by default so user edits survive;
  `NEOVIDE_SYNC_CONFIG=force` creates a timestamped backup before overwriting.
- Neovide bootstraps by waiting up to 60 s for the server, retrying wake via
  Termux `RUN_COMMAND`; there is no bundled nvim fallback on Android.
- Bundled `assets/nvim` contains an ARM64 Neovim runtime and shared libraries;
  `assets/config/nvim` contains the DemilVim/LazyVim configuration.
- Quit semantics: `:q` closes the current window, last-window `:q` and leader
  `qq` detach Neovide without killing the Termux server; `:qa` family detaches.
- LazyVim is offline-vendored; startup performs no `git clone`.

### Editor experience already working

- Catppuccin-derived palette and Android rice highlights, lualine theme `auto`.
- Noice command popup for `:` with a themed `COMMAND` title.
- Touch-safe leader menus, WhichKey, Snacks picker/explorer/terminal, dashboard.
- Dashboard stacking is guarded: `<leader>;` focuses one dashboard and closes
  duplicates; dashboard actions close the float before opening files.
- OpenCode runs in a persistent Snacks terminal; terminal taps resume input,
  touch swipes send PageUp/PageDown into the TUI, terminal paste sends clipboard
  text directly to the job, `:` is literal in terminal mode, single `ESC` exits.
- OpenCode agent commands live under `<leader>a`.

## Target architecture

```text
┌──────────────────────────────────────────────────────────────┐
│ Android APK (dev.neovide.android)                            │
│  NativeActivity + libneovide.so                              │
│  Skia renderer (GLES benchmark target; Vulkan optional)      │
│  Touch/keyboard/session UI + JNI device bridges              │
└───────────────┬──────────────────────────────────────────────┘
                │ authenticated local IPC (target: Unix socket)
┌───────────────▼──────────────────────────────────────────────┐
│ Development runtime supervisor (Termux-hosted)               │
│  nvim server, OpenCode service, shells, builds, processes    │
│  session registry, log ring, reconnection, permission broker │
└───────────────┬──────────────────────────────────────────────┘
                │
      ┌─────────┼──────────┬────────────────┬─────────────┐
      │         │          │                │             │
  Neovim    OpenCode     Toolchains      Git/SSH      Projects
  LazyVim    API/TUI      clang/rust/...  credentials  user data
```

### Runtime strategy

The runtime is **Termux-hosted**, not a copied Termux app inside the APK. This
preserves Termux's package manager, Bionic-compatible binaries, exec environment
and legal boundaries. The APK owns the GUI and control plane; Termux owns the
userspace. Optional toolchains are installed through `pkg` and kept out of the
production APK.

### IPC strategy

Today: Neovim RPC over loopback TCP `127.0.0.1:7777`. This is not LAN-exposed,
but it is unauthenticated and reachable by other local apps.

Target: a supervisor-owned Unix-domain socket with peer-credential checks and a
per-session token. The GUI connects only to that socket; the supervisor proxies
to Neovim RPC and OpenCode API. No network-facing listener is enabled by default.

### OpenCode strategy

Current integration is terminal-first and tested end-to-end for chat/prompt
entry. OpenCode 2.3.2 exposes `serve` (v2 API with password authentication),
`api`, `session`, `acp`, `mcp`, `auth` and `models`. The next step is API-first
integration using those local interfaces, with the terminal retained as a
native TUI view. Diff approval, file-aware context and permission gates belong
in the supervisor, not in the GUI. Do not commit generated service passwords.

### Security boundaries

- Credentials are never bundled or hardcoded; use Android Keystore or Termux
  credential files with restrictive modes.
- Dangerous commands require explicit approval in the GUI.
- AI tool execution is mediated by an allow-list permission broker.
- IPC is loopback/Unix only; peer UID and token are checked.

## Known gaps / technical debt

- No Android foreground service yet; Termux `RUN_COMMAND` wake is pragmatic but
  lifecycle behavior under battery optimization is weak.
- No authenticated IPC yet (loopback TCP Neovim RPC).
- No OpenCode API bridge yet; current integration is TUI keystrokes.
- Toolchains are present in Termux but not yet surfaced as IDE build actions.
- No measured performance report yet.
- Several legacy APKs and backup directories exist; they are preserved, not
  deleted, until a release-cleanup pass is approved.
- `package-apk.sh` currently targets SDK 28 and does not declare
  `android:resizeableActivity`; both need review before release.
- `rust-analyzer`, LLDB, GDB and Go are not installed; documented alternatives
  are required.

### Rust/Android specific debt

- `android_main()` blocks on bootstrap for up to 60 s before entering the winit
  loop; this risks ANR/black screen on slow startup.
- Even when attaching to the Termux server, bootstrap still extracts the
  bundled nvim/LazyVim/Python trees and runs a probe; fonts are required, but
  the rest is largely redundant.
- Hardcoded developer paths exist in `.cargo/config.toml`, `env.sh`,
  `main.rs` and `android_server.rs`.
- Rendering is Skia over OpenGL ES only. There is no Vulkan path to benchmark;
  the manifest requires GLES 3.0.
- The Skia overlay keyboard is intentional (no Android IME); RPC show is a no-op
  and only the `KEY` control reveals the keyboard.
- Generic `neovide.get_clipboard`/`set_clipboard` still route through the
  non-Android clipboard handler; the toolbar buttons use the working JNI path.
- Overlay/theme/keyboard state is global/thread-local and broadcast to all
  routes, which can leak state in multi-window scenarios.
- Vendored winit is a full fork for two narrow Android input fixes.
- Debug logging to shared Download is synchronous in some render paths.

See `ROADMAP.md` for implementation order and status.
