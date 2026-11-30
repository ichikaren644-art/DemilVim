# Termux server lifecycle and reconnect

DemilVim is only the GUI. Termux is a separate, user-installed app that owns the
supervised headless Neovim server at `127.0.0.1:7777`. The APK deliberately does
not contain a bundled Neovim fallback or a hidden Termux prefix.

## Cold start

On `android_main()` DemilVim:

1. Checks `127.0.0.1:7777` and the published address files.
2. If no server answers, tries Termux `RUN_COMMAND` using the fixed script path.
3. If that permission is unavailable, opens `com.termux.app.TermuxActivity`;
   the interactive shell's `.bashrc` starts `start-termux-neovide.sh`.
4. Waits for the listener, brings DemilVim back to the foreground, and attaches.

## Server dies while the GUI is attached

A live reconnect path handles this case without a native crash:

1. Neovim sends the explicit `neovide.detach_intent` RPC notification for `:q`,
   `:qa` and `<leader>qq` immediately before closing the UI channel.
2. Neovim RPC reaches EOF and sends `UserEvent::NeovimExited`.
3. DemilVim consumes the explicit detach flag. Only that flag closes the GUI;
   a bare EOF never does. A supervisor restart can make the listener reachable
   again before the exit event arrives, so reachability alone is not evidence
   of an intentional detach.
4. With no detach flag, DemilVim wakes Termux exactly as on cold start, waits
   up to 20 seconds, returns to the foreground, and queues a
   `SessionTransition::Connect` for the same route.
5. Reconnect is guarded by a single-flight atomic; a burst of exit events cannot
   start several servers.

Diagnostic lines in `/sdcard/Download/neovide-debug.log`:

```text
android: intentional detach requested; closing editor
android: Termux server lost; waking Termux for reconnect
android: queued Termux server reconnect to 127.0.0.1:7777 for route ...
```

If you see the old line
`android: Termux server still reachable; treating RPC exit as intentional detach`,
the installed APK predates this fix and can close during a server restart.

If wake fails, the existing exit path closes the GUI. There is no app-private
nvim fallback: a failed connect never launches a bundled binary behind the
user's back.

## Unsaved work

A reconnect can restore the UI connection, but it cannot recreate a server that
was killed. If Termux dies with modified buffers, the newly started Neovim may
offer swap recovery, but that is Neovim's recovery prompt, not a DemilVim
guarantee. Do not kill Termux during active editing.

## Verification

```sh
tools/verify-apk.sh /sdcard/Download/DemilVim-final.apk
sha256sum /sdcard/Download/DemilVim-final.apk
```

The shell installer cannot install FUSE-backed APK paths on the target device;
install by tapping the APK in Files. After installation, kill Termux from
Recents while DemilVim is attached and confirm the reconnect markers above.
