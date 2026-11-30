# Roadmap — DemilVim Android IDE

Status legend: `[ ]` not started, `[~]` in progress, `[x]` working and verified.

## Phase 1 — Repository audit `[~]`

- [x] Locate APK implementation, build scripts and Rust source.
- [x] Identify current runtime model (Termux-hosted Neovim on loopback TCP).
- [x] Inventory installed toolchains and OpenCode CLI capabilities.
- [~] Incorporate detailed Rust/asset audit results into `ARCHITECTURE.md`.
- [x] Record audit findings in `docs/AUDIT.md`.

## Phase 2 — Architecture docs `[~]`

- [x] `ARCHITECTURE.md`
- [x] `ROADMAP.md`
- [x] `BUILDING.md`
- [x] `SECURITY.md`
- [x] `COMPATIBILITY.md`
- [ ] Review and update docs after each phase.

## Phase 3 — Runtime `[~]`

- [x] Detached supervisor script with `flock` + restart.
- [x] Wake via Termux `RUN_COMMAND`, `allow-external-apps=true`.
- [x] Persistent config under Termux `~/.config/nvim`.
- [x] Add runtime health endpoint and structured status file.
- [x] Make config sync add-only by default with force/backup option.
- [x] Regenerate extraction manifest with Python and all Lua plugins.
- [x] Fix stale default APK path in `run-on-device.sh`.
- [x] Protect tuned compiler wrappers from setup-script clobbering.
- [ ] Add bootstrap/installer command with checksum verification.
- [x] Document lifecycle limitation: Termux is a separate, user-managed app;
  force-stopping it while the GUI is attached can disconnect the session.
  Bundling a hidden runtime inside the APK is rejected.
- [x] Wake Termux and reattach the live route when the supervised server dies;
  a restarted server cannot recover unsaved buffers, so killing Termux remains
  unsafe during active editing.

## Phase 4 — IPC `[~]`

- [x] Define length-prefixed JSON message schema.
- [x] Implement supervisor abstract AF_UNIX socket with peer UID check + token.
- [ ] Replace direct loopback TCP GUI connection with authenticated proxy.
- [ ] Add reconnect/session-resume protocol.
- [x] Move read-only OpenCode API operations behind the same IPC boundary.
- [ ] Add approval-gated `terminal.*`, `process.*`, `fs.*` operations.

## Phase 5 — Neovide GUI `[~]`

- [x] Skia/GLES rendering, touch state machine, virtual keyboard.
- [x] Clipboard, resize, theme sync JNI bridges.
- [x] Multi-window/split-screen declaration still needs validation.
- [ ] Benchmark GLES vs Vulkan on Mali-G615 before choosing a path.
- [ ] Add frame-time/input-latency instrumentation.
- [ ] Validate 120 Hz behavior and adaptive refresh handling.

## Phase 6 — Neovim `[~]`

- [x] LazyVim offline bundle, DemilVim branding, mapped quit behavior.
- [x] Noice command popup, Catppuccin-derived Android highlights.
- [x] Project-aware OpenCode terminal mappings.
- [ ] Add configuration import wizard for user Neovim configs.
- [ ] Add session persistence across detach/reopen.

## Phase 7 — OpenCode `[~]`

- [x] Persistent TUI with terminal-first prompt entry, scroll and paste.
- [x] `<leader>a` command family.
- [x] Probe and document OpenCode v2 API operations.
- [~] Implement API client: sessions, prompts, file context, diffs.
- [ ] Add approval UI for writes/commands.
- [ ] Add provider/model/key configuration through secure storage.

## Phase 8 — Toolchains `[~]`

- [x] Clang, CMake, Ninja, Python, Node, Bun, Git installed in Termux.
- [ ] Expose build/run/debug actions in the IDE.
- [ ] Install or document rust-analyzer, LLDB, GDB alternatives.
- [x] Add a redacted device/toolchain report script.
- [ ] Add per-project toolchain detection and diagnostics.

## Phase 9 — Keyboard and UX `[~]`

- [x] Rust coding keyboard with symbols, modifiers, repeat, settings panel.
- [x] Terminal input latency fixes and conflict-free terminal mode.
- [x] Dashboard stacking fix.
- [ ] Add configurable key rows and user layouts.
- [ ] Validate phone portrait, phone landscape and tablet split-screen layouts.

## Phase 10 — Optimization `[ ]`

- [ ] Establish baseline measurements (cold start, editor start, frame time,
      input latency, memory, CPU, battery, compile time, AI latency).
- [ ] Record hardware and test conditions with every result.
- [ ] Optimize only measured bottlenecks.

## Phase 11 — Release `[~]`

- [x] On-device build, sign and install flow exists.
- [ ] Reproducible release script with version/hash manifest.
- [ ] Clean release APK (no debug flag, audited assets).
- [ ] End-to-end definition-of-success test on device.

## Immediate next actions

1. Finish the Rust IPC client build/test and rebuild the APK.
2. With user approval, restart the supervisor so the IPC control plane starts.
3. Verify the Android app authenticates to IPC and that status updates continue.
4. Add toolchain detection/reporting and Mali-G615 GLES vs Vulkan benchmarks.
