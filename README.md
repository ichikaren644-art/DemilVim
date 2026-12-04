<p align="center">
  <img src="docs/images/demilvim-icon.png" alt="DemilVim APK icon" width="150">
</p>

<h1 align="center">DemilVim Android IDE GUI for NeoVim</h1>

<p align="center">
  <img src="docs/images/demilvim-banner.png" alt="DemilVim Android IDE banner" width="900">
</p>

A working, on-device-built Android port of Neovide with a Termux-hosted
development runtime, offline LazyVim, and an OpenCode terminal agent.

Repository: `https://github.com/ichikaren644-art/DemilVim`

Latest release: `https://github.com/ichikaren644-art/DemilVim/releases/latest`

Download `DemilVim-v0.2.4-arm64.apk` (with its matching `SHA256SUMS` file)
from the release page and tap it in Files to install. The shell installer cannot
read FUSE-backed APK paths on device.

## Preview

<p align="center">
  <a href="https://youtu.be/i1_DW7cj7dY?si=80ooQFCIczkVKM7H">
    <img src="docs/media/demilvim-preview-loop.webp" width="900" alt="Animated DemilVim preview — watch on YouTube">
  </a>
</p>

[Watch the full DemilVim preview on YouTube](https://youtu.be/i1_DW7cj7dY?si=80ooQFCIczkVKM7H)


## Highlights

- Native Android Neovide GUI targeting ARM64 Android 15 / API 35.
- Termux-hosted headless Neovim server at `127.0.0.1:7777`, with live wake and
  reconnect after an unexpected server exit.
- Touch-first editor controls, virtual keyboard and physical keyboard hotplug.
- Bundled JetBrainsMono Nerd Font (regular, bold, italic, bold-italic) so icons
  and box drawing render correctly without system fonts.
- Offline LazyVim bundle with Catppuccin Mocha default and persisted Android
  appearance settings.
- Authenticated local IPC control plane for future approval-gated automation.

## Runtime and distro links

- Termux app: https://github.com/termux/termux-app — the separate Android
  runtime that owns the headless Neovim server.
- DemilVim Lua config: https://github.com/ichikaren644-art/DemilVim/tree/main/assets/config/nvim
  — the LazyVim-based config that turns a stock Neovim into DemilVim. The
  matching offline plugin bundle is in `assets/data/nvim/lazy`.

### Credits / upstream

DemilVim is an Android derivative of [Neovide](https://github.com/neovide/neovide),
the GUI for [Neovim](https://github.com/neovim/neovim), based on Neovide 0.17.4.
It is not a fork of the Neovim core. See [CONTRIBUTORS.md](CONTRIBUTORS.md) for
upstream credits and the DemilVim-specific work.

### Install the config in Termux

The APK already bundles this config. To make a plain Termux Neovim behave like
DemilVim, clone the repo once and run the installer:

```sh
pkg install -y git neovim
git clone https://github.com/ichikaren644-art/DemilVim.git ~/DemilVim
bash ~/DemilVim/tools/install-demilvim-config.sh
nvim
```

The default is add-only and will not overwrite existing files. Use
`bash ~/DemilVim/tools/install-demilvim-config.sh --force` to replace them;
it creates timestamped backups first. No network is needed after the clone.

### Keep the server on and auto-start it

Paste this once in Termux. It clones the repo if needed, then installs
everything. The installer itself is pure Bash; it installs `python3` and `clang`
once for the supervised server:

```sh
curl -fsSL https://raw.githubusercontent.com/ichikaren644-art/DemilVim/main/tools/enable-demilvim-autostart.sh | bash
```

If GitHub raw serves an older cached copy, use the pinned installer instead:

```sh
curl -fsSL https://raw.githubusercontent.com/ichikaren644-art/DemilVim/f7b3f67dbd4242e74f90e1b057a06c6d00ffb179/tools/enable-demilvim-autostart.sh | bash
```

If you already cloned the repo, this also works:

```sh
bash ~/DemilVim/tools/enable-demilvim-autostart.sh
```

It starts the supervised server immediately, installs an idempotent block in
`~/.bashrc` and `~/.profile`, adds a `demilvim-server` command to your PATH,
installs JetBrainsMono Nerd Font for the Termux terminal, and prints the live
status. If the Nerd Font package is unavailable in your Termux repo, the font
bundled in this repo is installed instead. If you already had a custom
`~/.termux/font.ttf`, it is backed up with a timestamp before the Nerd Font
symlink is installed. Runtime logs/status move to `~/.demilvim` automatically
when Android denies Termux write access to `/sdcard/Download`. The server stays
up after Termux or DemilVim exits. The
next Termux launch wakes it only if it is not already running, so opening
Termux never starts a duplicate. No package installation happens during app
startup anymore.

For completely silent startup, enable **Allow external apps to send commands**
in Termux preferences. Then DemilVim uses Termux `RUN_COMMAND` in the background
and never brings Termux forward. If that setting is off, DemilVim has to open
Termux once to start the server; the UI no longer shows startup toasts. After a
full Android reboot, open Termux once (or use Termux:Boot if you have it) so the
autostart block can bring the server back.

Check it anytime with:

```sh
demilvim-server --status
```

If the status says `"state":"stalled"`, the server process is alive but Neovim
is not answering RPC. Recover safely with:

```sh
demilvim-server --recover
```

This refuses to restart while any buffer has unsaved changes. If RPC is too
stalled to check buffers, save your work in Termux first, then run:

```sh
DEMILVIM_FORCE_RECOVER=1 demilvim-server --recover
```

Equivalent manual copy-paste:

```sh
mkdir -p ~/.config/nvim ~/.local/share/nvim/lazy
cp -a ~/DemilVim/assets/config/nvim/. ~/.config/nvim/
cp -a ~/DemilVim/assets/data/nvim/lazy/. ~/.local/share/nvim/lazy/
```

### Edit Lua configs safely

You can freely edit any Lua file, including dashboard ASCII art. DemilVim
disables `lazy.nvim` change detection, so a half-written file cannot hot-reload
plugins, stall the Termux server, or close the Android GUI. Android renders box
characters from the bundled Nerd Font instead of Neovide's native line
synthesis, so new `█ ╔ ╗ ╚ ╝ ═` art follows the same safe path as ordinary text.
Changes apply on the next deliberate server restart. Run `:DemilConfigCheck` to
validate all config files; syntax errors are reported without killing the server.

To customize the dashboard header without touching plugin code, set
`vim.g.demilvim_header` to any string in `~/.config/nvim/init.lua`:

```lua
vim.g.demilvim_header = "DEMIL VIM"
```

This repository is in active Phase 1→11 development. Read the docs before
changing build or runtime behavior:

- `ARCHITECTURE.md` — current system and target design
- `ROADMAP.md` — phase status
- `BUILDING.md` — exact on-device build/install commands
- `SECURITY.md` — trust boundaries and rules
- `COMPATIBILITY.md` — device/toolchain support
- `CONTRIBUTORS.md` — upstream credits and DemilVim-specific work
- `docs/AUDIT.md` — repository audit
- `docs/IPC.md` — planned authenticated IPC contract
- `docs/TERMUX_RECONNECT.md` — Termux wake, intentional detach and live reconnect
- `docs/OPENCODE_API.md` — OpenCode v2 API probe results
- `docs/BENCHMARKS.md` — measurement protocol (no fabricated results)

## Current release

```sh
sha256sum /sdcard/Download/DemilVim-final.apk
tools/verify-apk.sh /sdcard/Download/DemilVim-final.apk
```

The current verified build is:

`727a8e34e878f2e28e575194b82168e9518adc49211ac474eadf04d648da4c67`

Its native library hash is `2a396c134f9e0484e1da934eede23e06976f48a906d4f7efb03abfe61b47da08`.

This build restores the `DemilVim` launcher label and adds live Termux reconnect:
if the supervised server dies while the GUI is attached, DemilVim wakes Termux
and reattaches the same route instead of exiting. An intentional `:q`, `:qa` or
`<leader>qq` detach leaves the server running and still closes the GUI. It has
no bundled nvim fallback. Installation requires a user tap because the shell
installer cannot read FUSE-backed APK paths on this device.

## Terminal fastfetch

`~/.local/bin/fastfetch` wraps Termux's binary because its default desktop
layout wraps badly in a 60-column Neovide terminal. A bare `fastfetch` now
selects a width-safe layout from `stty size` (full layout at >=120 columns,
compact at >=80, no-logo at >=56, micro otherwise). Explicit flags still pass
through unchanged.

## Authenticated IPC

The supervisor starts `tools/demilvim_ipc.py`, an abstract AF_UNIX control
endpoint with `SO_PEERCRED` UID checks and one-time tokens. The Android client
is in `neovide/src/ipc/secure.rs`. Run the end-to-end protocol test with:

```sh
python3 tools/ipc_client_test.py
```

Editor traffic still uses the supervised Neovim TCP channel; the IPC endpoint is
the control plane for future approval-gated OpenCode operations.

## Environment reports

Capture a redacted toolchain/device snapshot before benchmarking or reporting a
bug:

```sh
python3 tools/toolchain_report.py
python3 tools/toolchain_report.py --out /sdcard/Download/demilvim-toolchain.json
```

See `docs/TOOLCHAINS.md` and `docs/BENCHMARKS.md` for the full protocol.

## Important design decision

The APK does not copy a full Linux userspace and does not run a hidden Termux
runtime. Termux and DemilVim are separate apps: the user installs and configures
Termux, and DemilVim attaches to its supervised headless Neovim server at
`127.0.0.1:7777`. For convenience, DemilVim may open Termux briefly when that
server is absent, then return to the IDE. Do not bundle a Termux prefix into the
APK or start an app-private nvim server; that experiment caused blank-screen
starts and was rolled back.

## OpenCode (optional)

OpenCode's binary is built for regular Linux (glibc), but Termux uses Android's
libc (bionic), so running it directly fails with `not found`. The `grun` tool
from `glibc-runner` runs glibc programs inside Termux, with no proot-distro
needed.

```sh
# 1. Install the glibc tools
pkg update
pkg install -y glibc-repo
pkg install -y glibc-runner curl

# 2. Run the installer (installs to ~/.opencode/bin/)
curl -fsSL https://opencode.ai/install | bash

# 3. Run the real binary through glibc
grun ~/.opencode/bin/opencode.bin

# 4. Make it permanent
echo "alias opencode='grun ~/.opencode/bin/opencode.bin'" >> ~/.bashrc
source ~/.bashrc
opencode
```

If you are in `sh`, run `bash` first, because `sh` does not read `~/.bashrc`.

### OpenCode troubleshooting

| Error | Cause | Fix |
|---|---|---|
| `opencode: not found` | Install dir not on PATH, or a glibc binary running in bare Termux | Use the `grun` steps above |
| `invalid ELF header` | `grun` was pointed at the wrapper script, not the binary | Use `opencode.bin` |
| `unrecognized option '--workdir'` | The wrapper calls `proot-distro` with a flag newer versions do not accept | Skip the wrapper and use the alias |
| `Database is not empty and has no session table` | Leftover database from a failed first run | `mv ~/.local/share/opencode ~/.local/share/opencode.bak`, then relaunch |

The last fix only resets OpenCode's own history, not your projects.

## Screen scale for phones

To fit the editor viewport on smaller phone screens, DemilVim now supports a
screen scale setting that adjusts the `neovide_scale_factor`. Three options are
available:

```sh
:DemilConfigCheck   "validates syntax without killing the server"
```

- **compact** (0.85) — more content fits on the vertical screen
- **normal** (1.0) — default, unchanged UI size
- **full** (1.25) — larger UI elements, less content visible

The setting is stored in `~/.local/share/nvim/demilvim/appearance.json` and
survives server restarts. Change it interactively with:

```lua
appearance.set_screen_scale("compact")   -- or "normal" / "full"
```

Or via the `:DemilConfigCheck` command which reports any config errors.

The default for new installs is **normal** (1.0). If you previously installed
without this option, your `appearance.json` will default to "normal" on the next
server recover.
