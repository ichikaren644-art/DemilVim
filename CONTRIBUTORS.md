# Contributors and upstream projects

DemilVim is an Android-focused derivative of **Neovide**, the cross-platform GUI
for **Neovim**. It is not a fork of the Neovim core: Neovim remains the editor
engine, running as a supervised headless server inside Termux, and DemilVim is
the native Android GUI that attaches to it.

## Upstream projects

- [Neovim](https://github.com/neovim/neovim) — the editor engine and RPC UI
  protocol used by DemilVim.
- [Neovide](https://github.com/neovide/neovide) — the upstream GUI source this
  project is based on. The imported base is Neovide 0.17.4 (upstream commit
  `4b197d0`, "bump neovide 0.17.4 (#3652)").
- [LazyVim](https://github.com/LazyVim/LazyVim) — the Neovim distribution that
  the DemilVim Lua config is built on.
- [Termux](https://github.com/termux/termux-app) — the separate Android runtime
  that provides the real shell, PATH, toolchain and Neovim server.

## DemilVim-specific work

- Android native activity integration, touch input and virtual keyboard.
- Termux server supervisor, authenticated control IPC and live reconnect.
- Offline LazyVim plugin bundle and add-only config sync.
- Android appearance persistence and system-bar theming.
- On-device ARM64 build and packaging scripts.

Maintained by `ichikaren644-art`.
