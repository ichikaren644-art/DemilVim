#!/data/data/com.termux/files/usr/bin/bash
# Install, launch and collect logs for the Neovide Android APK.
set -euo pipefail
source "$(dirname "$0")/env.sh"

PKG=dev.neovide.mvp
ACTIVITY=$PKG/android.app.NativeActivity
LOGDIR=/sdcard/Download
APK=${APK:-$LOGDIR/neovide-install.apk}

case "${1:-all}" in
  install)
    # Termux runs as an app UID, so system_server cannot read APKs from its
    # private files. Hand the file to the package installer through Termux's
    # content provider and confirm the install dialog on screen.
    if [ "$APK" != "$LOGDIR/neovide-install.apk" ]; then
      cp "$APK" "$LOGDIR/neovide-install.apk"
    fi
    termux-open --view --content-type application/vnd.android.package-archive \
      "$LOGDIR/neovide-install.apk"
    ;;
  launch)
    # Make sure the Termux nvim server exists so every GUI launch lands in the
    # real Termux home instead of Neovide's bundled fallback.
    SERVER=${SERVER:-127.0.0.1:7777}
    SERVER_LOG=$LOGDIR/termux-nvim-server.log
    # `nvim --server --remote-expr` can hang on this build even when the server
    # is healthy; make the server itself write a marker and wait for it.
    server_running() {
      local marker="$LOGDIR/.demilvim-probe-$$-$RANDOM"
      rm -f "$marker"
      timeout -k 1 2 nvim --clean -u NONE --server "$SERVER" \
        --remote-send "<Cmd>call writefile(['ok'], '$marker')<CR>" \
        >/dev/null 2>&1 || true
      for _ in $(seq 1 40); do
        [ -s "$marker" ] && { rm -f "$marker"; return 0; }
        sleep 0.05
      done
      rm -f "$marker"
      return 1
    }
    if ! server_running; then
      nohup bash "$PROJECT_ROOT/start-termux-neovide.sh" >"$SERVER_LOG" 2>&1 </dev/null &
      for _ in $(seq 1 40); do
        server_running && break
        sleep 0.25
      done
    fi
    am force-stop "$PKG" 2>/dev/null || true
    am start -n "$ACTIVITY"
    ;;
  logs)
    echo "--- debug log ---"
    tail -80 "$LOGDIR/neovide-debug.log" 2>/dev/null || true
    echo "--- logcat ---"
    logcat -d -t 400 2>/dev/null \
      | grep -iE 'neovide|AndroidInput|NeovideActivity|AndroidRuntime|FATAL|ClassNotFound|UnsatisfiedLink|ImeTracker' \
      | tail -100 || true
    ;;
  all)
    "$0" install
    echo "Confirm the install dialog, then run: $0 launch"
    ;;
  *)
    echo "Usage: $0 {install|launch|logs|all}" >&2
    exit 2
    ;;
esac
