# Compatibility

## Target device

- Oppo Pad 3 / OnePlus OPD2408, ARM64, Android 15 (API 35), Mali-G615 MC6.
- Minimum APK SDK is currently 26; target SDK is currently 28. Production
  release should raise target SDK and re-test permission/storage behavior.

## What works on-device

- Rust cdylib builds for `aarch64-linux-android26`.
- NativeActivity APK installs and runs with hardware GPU rendering (OpenGL ES).
- Termux 0.117-style userspace provides Bionic-compatible ARM64 binaries.
- Neovim 0.12.6 headless TCP server.
- LazyVim offline bundle, Snacks, Noice, WhichKey, Catppuccin-family themes.
- Clang 21, CMake, Ninja, Python 3.14, Node 24, Bun 1.4, Git 2.56.
- OpenCode 2.3.2 CLI, TUI, session management, local `serve`/`api`, ACP and MCP.

## Toolchain matrix

| Tool | Status | Notes |
|---|---|---|
| C/C++ clang + clangd | Working | Target `aarch64-unknown-linux-android24` |
| CMake + Ninja | Working | Native Android binaries |
| Python | Working | Python 3.14, pip/venv support in Termux |
| Node.js / npm | Working | Node 24 |
| Bun | Working | Bun 1.4 |
| Git | Working | SSH available |
| Rust toolchain | Working for builds | `rust-analyzer` not installed |
| LLDB / GDB | Missing | Need Termux package or alternative debug strategy |
| Go | Missing | Install on demand if required |
| Kotlin/Javac | javac present, Kotlin missing | Android Java tooling not yet integrated |

## Android-specific constraints

- APK cannot simply copy a full Linux userspace into `assets/` and execute it.
  Android W^X and per-app exec rules make Termux the correct runtime provider.
- Binaries must target Bionic (`aarch64-linux-android`), not glibc.
- `assets/nvim` contains Android-compatible Neovim shared libraries; do not
  replace them with glibc builds from a desktop distro.
- Execution from app-private directories is restricted; native libraries in
  `lib/arm64-v8a` are loaded with `dlopen`, not executed as general binaries.
- Android foreground-service restrictions affect long-running processes;
  current supervisor relies on Termux `RUN_COMMAND` and needs lifecycle hardening.
- `127.0.0.1` is loopback only. It is not LAN-exposed, but it is not a security
  boundary against other local apps.

## Rendering

- Current renderer path: Skia over OpenGL ES 3.
- Vulkan/Mali wrapper experiments exist elsewhere in the home directory but are
  not part of this APK.
- Decision rule: benchmark GLES and Vulkan on the target Mali-G615 before
  changing the renderer. Do not assume Vulkan is faster or lower power.

## Input

- Touch is mapped to mouse clicks; long-press drag produces Visual selection;
  quick swipe sends wheel events to the real Neovim grid id.
- Hardware keyboard is supported without remapping arrow keys.
- Skia virtual keyboard is rendered in-process; no Android IME/EditText bridge.

## Storage separation

- APK: GUI binary, fonts, Neovim runtime, offline LazyVim config.
- Termux home: user config, installed packages, projects, OpenCode state.
- Shared Download: address file and diagnostic logs.
- Temporary build artifacts: app-private cache, never bundled in release APK.

## Known incompatibilities / limitations

- Desktop glibc binaries will not run.
- Some language servers require node/python wrappers and must be installed from
  Termux packages, not copied from desktop distributions.
- Full desktop debugger parity is not available; LLDB/GDB support is a roadmap item.
- Multi-window/split-screen is declared via manifest review but not yet fully
  validated on OxygenOS.
