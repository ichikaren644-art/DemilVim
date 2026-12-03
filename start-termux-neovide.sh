#!/data/data/com.termux/files/usr/bin/bash
# Start Neovim in Termux and let the Neovide APK attach to it over localhost.
#
# This uses the real Termux environment, so clang/clang++, python3, npm and
# your normal Termux config are all available inside Neovide. The server is
# supervised: if nvim exits, it is restarted automatically, so closing the GUI
# never makes the next launch fail.
set -euo pipefail
# Timed-out RPC probes print shell job notices ("Killed") on some Termux
# setups. They are diagnostic noise, not server failures.
set +m

SCRIPT_DIR=$(cd -- "$(dirname -- "$0")" && pwd)
SERVER=${SERVER:-127.0.0.1:7777}
NEOVIDE_DIR=${NEOVIDE_DIR:-$HOME}

# The clone may be called DemilVim, neovide-android or neovide. Find its config
# instead of assuming one checkout name.
ASSET_CONFIG=${NEOVIDE_CONFIG_SOURCE:-}
if [ -z "$ASSET_CONFIG" ] || [ ! -d "$ASSET_CONFIG" ]; then
  ASSET_CONFIG=""
  for candidate in \
    "$SCRIPT_DIR/assets/config/nvim" \
    "$HOME/neovide-android/assets/config/nvim" \
    "$HOME/DemilVim/assets/config/nvim" \
    "$HOME/neovide/assets/config/nvim"; do
    if [ -d "$candidate" ]; then
      ASSET_CONFIG=$candidate
      break
    fi
  done
fi
TERMUX_CONFIG=${NEOVIDE_TERMUX_CONFIG:-$HOME/.config/nvim}

# Android may deny Termux write access to /sdcard/Download. Probe once and keep
# all runtime files in a Termux-private directory when shared storage is not
# writable. The GUI always tries the fixed 127.0.0.1:7777 address first, so it
# does not depend on the server file.
STATE_DIR=${NEOVIDE_STATE_DIR:-}
if [ -z "$STATE_DIR" ]; then
  if mkdir -p /sdcard/Download 2>/dev/null \
    && touch /sdcard/Download/.demilvim-write-test 2>/dev/null; then
    rm -f /sdcard/Download/.demilvim-write-test
    STATE_DIR=/sdcard/Download
  else
    STATE_DIR=$HOME/.demilvim
  fi
fi
mkdir -p "$STATE_DIR"
SERVER_FILE=${SERVER_FILE:-$STATE_DIR/neovide-server.txt}
STATUS_FILE=${STATUS_FILE:-$STATE_DIR/neovide-runtime.json}
LOCK_FILE=${LOCK_FILE:-$HOME/.neovide-server.lock}
LOG_FILE=${LOG_FILE:-$STATE_DIR/termux-nvim-server.log}
IPC_SCRIPT=${IPC_SCRIPT:-$SCRIPT_DIR/tools/demilvim_ipc.py}
IPC_TOKEN_FILE=${IPC_TOKEN_FILE:-$STATE_DIR/demilvim-ipc.json}
IPC_SOCKET_NAME=${IPC_SOCKET_NAME:-demilvim.ipc}
STARTED_AT=$(date -u +%Y-%m-%dT%H:%M:%SZ)
RESTARTS=0
BACKOFF=1
LAST_START=0

server_pid() {
  # Anchor to the actual nvim argv. A plain `pgrep -f` also matches any shell
  # whose command line merely mentions this pattern (for example a manual
  # `bash start-termux-neovide.sh` wrapper), which made the script believe a
  # stalled server existed and refuse to start a real one. Allow trailing file
  # arguments after the listen address.
  pgrep -f "^[^ ]*/nvim --headless --listen $SERVER( |$)" | head -1 || true
}

supervisor_pid() {
  # The supervisor itself has an unambiguous PID. External callers must not
  # guess from command lines: a shell that merely mentions this script matches.
  if [ "${NEOVIDE_SUPERVISOR:-0}" = 1 ]; then
    echo "$$"
    return 0
  fi
  local candidate=""
  if [ -f "$STATUS_FILE" ]; then
    candidate=$(sed -n 's/.*"supervisor_pid":\([0-9][0-9]*\).*/\1/p' "$STATUS_FILE" | head -1)
  fi
  if [ -n "$candidate" ] && kill -0 "$candidate" 2>/dev/null \
    && tr '\0' '\n' < "/proc/$candidate/environ" 2>/dev/null | grep -qx 'NEOVIDE_SUPERVISOR=1'; then
    echo "$candidate"
  else
    echo ""
  fi
}

# Authenticated local control channel. The Python server owns an abstract
# AF_UNIX socket and rotates a per-attach token in shared storage; the Android
# GUI is the only external UID allowed to connect.
start_ipc() {
  [ -f "$IPC_SCRIPT" ] || return 0
  local gui_uid allowed
  gui_uid=$(pm list packages -U dev.neovide.mvp 2>/dev/null \
    | sed -n 's/.*uid:\([0-9][0-9]*\).*/\1/p' | head -1 || true)
  allowed="$(id -u)"
  if [ -n "$gui_uid" ]; then
    allowed="$allowed,$gui_uid"
  fi
  DEMILVIM_ALLOWED_UIDS="$allowed" \
  DEMILVIM_TOKEN_FILE="$IPC_TOKEN_FILE" \
  DEMILVIM_SOCKET_NAME="$IPC_SOCKET_NAME" \
  DEMILVIM_NVIM_SERVER="$SERVER" \
    python3 "$IPC_SCRIPT" >>"$LOG_FILE" 2>&1 </dev/null &
  IPC_PID=$!
  echo "Started authenticated IPC at @$IPC_SOCKET_NAME (pid $IPC_PID)"
}

stop_ipc() {
  if [ -n "${IPC_PID:-}" ] && kill -0 "$IPC_PID" 2>/dev/null; then
    kill "$IPC_PID" 2>/dev/null || true
    wait "$IPC_PID" 2>/dev/null || true
  fi
  IPC_PID=""
  rm -f "$IPC_TOKEN_FILE" "${IPC_TOKEN_FILE}.tmp"
}

# The Termux Neovim build's `--remote-expr` client hangs forever waiting for a
# reply even when the server is perfectly healthy. Raw msgpack and
# `--remote-send` both work instantly, so probe by asking the running nvim to
# write a file: only a live main loop executes the command. This never trusts a
# mere open TCP socket or a one-way send.
RPC_PROBE_TIMEOUT=${RPC_PROBE_TIMEOUT:-2}

rpc_probe_file() {
  local marker=$1
  local seconds=${2:-$RPC_PROBE_TIMEOUT}
  local i
  rm -f "$marker"
  # `<Cmd>` keeps the command out of command-line history and is not affected
  # by the user's current mode; the path is single-quoted for Vimscript.
  timeout -k 1 "$seconds" nvim --clean -u NONE --server "$SERVER" \
    --remote-send "<Cmd>call writefile(['ok'], '$marker')<CR>" \
    >/dev/null 2>&1 || true
  for ((i = 0; i < seconds * 20; i++)); do
    if [ -s "$marker" ]; then
      rm -f "$marker"
      return 0
    fi
    sleep 0.05
  done
  rm -f "$marker"
  return 1
}

rpc_alive() {
  rpc_probe_file "$STATE_DIR/.demilvim-rpc-$$-$RANDOM"
}

# Count unsaved buffers through the same in-nvim heartbeat. Returns 1 when the
# count cannot be obtained (server truly busy/hung) and prints nothing.
rpc_changed_count() {
  local marker="$STATE_DIR/.demilvim-changed-$$-$RANDOM"
  local i
  rm -f "$marker"
  timeout -k 1 4 nvim --clean -u NONE --server "$SERVER" \
    --remote-send "<Cmd>lua vim.fn.writefile({tostring(#vim.tbl_filter(function(b) return b.changed == 1 end, vim.fn.getbufinfo()))}, '$marker')<CR>" \
    >/dev/null 2>&1 || true
  for ((i = 0; i < 80; i++)); do
    if [ -s "$marker" ]; then
      head -1 "$marker"
      rm -f "$marker"
      return 0
    fi
    sleep 0.05
  done
  rm -f "$marker"
  return 1
}

write_status() {
  local state=$1
  local pid=${2:-}
  local sup=${3:-$$}
  local rpc=${4:-false}
  local ipc=false
  local now
  if [ -n "${IPC_PID:-}" ] && kill -0 "$IPC_PID" 2>/dev/null; then
    ipc=true
  fi
  now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  printf '{"state":"%s","server":"%s","pid":%s,"supervisor_pid":%s,"rpc":%s,"ipc":%s,"restarts":%s,"started_at":"%s","updated_at":"%s"}\n' \
    "$state" "$SERVER" "${pid:-null}" "${sup:-null}" "$rpc" "$ipc" "$RESTARTS" "$STARTED_AT" "$now" \
    > "$STATUS_FILE"
}

report_live_server() {
  local pid
  pid=$(server_pid)
  if rpc_alive; then
    write_status running "$pid" "$(supervisor_pid)" true
    echo "Termux nvim server already running at $SERVER"
  else
    write_status stalled "$pid" "$(supervisor_pid)" false
    echo "Termux nvim process exists at $SERVER but RPC is not responding"
    echo "It may be waiting on an interactive prompt; leaving it untouched"
  fi
}

if [[ ${1:-} == --status ]]; then
  if [ -f "$STATUS_FILE" ]; then
    cat "$STATUS_FILE"
  else
    echo '{"state":"unknown","server":"'"$SERVER"'"}'
  fi
  exit 0
fi

# Safe recovery from a stalled RPC. Refuse to kill nvim while any buffer has
# unsaved changes. If RPC is too stalled to count buffers, require an explicit
# DEMILVIM_FORCE_RECOVER=1 after the user has saved their work.
if [[ ${1:-} == --recover ]]; then
  if rpc_alive; then
    report_live_server
    exit 0
  fi

  local_pid=$(server_pid)
  if [ -z "$local_pid" ]; then
    echo "No nvim server process is running at $SERVER" >&2
    exit 1
  fi

  # Ask the live nvim main loop for the count; a hung loop simply never writes
  # the file, which is the safe "cannot verify" result.
  changed=$(rpc_changed_count || true)
  if [ -z "$changed" ]; then
    if [ "${DEMILVIM_FORCE_RECOVER:-0}" != 1 ]; then
      echo "RPC is stalled; unsaved buffers cannot be verified safely" >&2
      echo "Save any work in Termux, then run:" >&2
      echo "  DEMILVIM_FORCE_RECOVER=1 demilvim-server --recover" >&2
      exit 2
    fi
    changed=0
  fi
  if [ "$changed" -gt 0 ]; then
    echo "Refusing to restart: $changed modified buffer(s) need saving" >&2
    exit 3
  fi

  echo "No modified buffers; restarting stalled nvim at $SERVER"
  kill "$local_pid" 2>/dev/null || true
  if [ -z "$(supervisor_pid)" ]; then
    setsid nohup env NEOVIDE_SUPERVISOR=1 bash "$0" \
      >>"$LOG_FILE" 2>&1 </dev/null &
  fi
  for _ in $(seq 1 120); do
    if rpc_alive; then
      write_status running "$(server_pid)" "$(supervisor_pid)" true
      echo "DemilVim server recovered at $SERVER"
      exit 0
    fi
    sleep 0.25
  done
  echo "Recovery timed out; check $LOG_FILE" >&2
  exit 4
fi

# Default: add missing managed files but never overwrite user edits. An explicit
# NEOVIDE_SYNC_CONFIG=force creates a timestamped backup before overwriting.
sync_config() {
  [ -d "$ASSET_CONFIG" ] || return 0
  mkdir -p "$TERMUX_CONFIG"
  if [ "${NEOVIDE_SYNC_CONFIG:-add}" = force ]; then
    local stamp
    stamp=$(date +%Y%m%d%H%M%S)
    if [ -d "$TERMUX_CONFIG" ]; then
      cp -a "$TERMUX_CONFIG" "$HOME/.config/nvim.neovide-backup.$stamp"
    fi
    cp -a "$ASSET_CONFIG/." "$TERMUX_CONFIG/"
    echo "Forced DemilVim config sync; backup at ~/.config/nvim.neovide-backup.$stamp"
  else
    cp -an "$ASSET_CONFIG/." "$TERMUX_CONFIG/" 2>/dev/null || true
  fi
}

sync_config

if [ -n "$(server_pid)" ]; then
  report_live_server
  exit 0
fi

# The first invocation (from Neovide's RUN_COMMAND or Termux's .bashrc) starts
# one detached supervisor and returns immediately. That way Android cannot kill
# the server just because the RUN_COMMAND service finished.
if [[ ${NEOVIDE_SUPERVISOR:-0} != 1 ]]; then
  mkdir -p "$(dirname "$LOCK_FILE")"
  exec 9>"$LOCK_FILE"
  if flock -n 9; then
    setsid nohup env NEOVIDE_SUPERVISOR=1 bash "$0" "$@" \
      >>"$LOG_FILE" 2>&1 </dev/null 9>&- &
    echo "Started detached Termux nvim supervisor for $SERVER"
  else
    echo "Termux nvim supervisor already active for $SERVER"
  fi
  exit 0
fi

# Supervisor process: hold the lock for its whole lifetime so repeated launches
# never create a second nvim on the same port.
exec 9>"$LOCK_FILE"
if ! flock -n 9; then
  echo "Another Termux nvim supervisor already owns $LOCK_FILE"
  exit 0
fi

mkdir -p "$NEOVIDE_DIR"
cd "$NEOVIDE_DIR"

# Dependencies are installed once by enable-demilvim-autostart.sh. Never run
# pkg here: a cold app launch must attach immediately, not wait on the network.
CHILD_PID=""
IPC_PID=""
cleanup() {
  stop_ipc
  if [ -n "$CHILD_PID" ] && kill -0 "$CHILD_PID" 2>/dev/null; then
    kill "$CHILD_PID" 2>/dev/null || true
  fi
  CHILD_PID=""
  write_status stopped ""
  rm -f "$SERVER_FILE"
}

on_signal() {
  # A TERM/INT trap must exit explicitly; otherwise the supervisor restarts nvim.
  trap - EXIT INT TERM
  cleanup
  exit 0
}

trap cleanup EXIT
trap on_signal INT TERM

mkdir -p "$(dirname "$SERVER_FILE")" "$(dirname "$STATUS_FILE")" \
  "$(dirname "$LOG_FILE")" "$(dirname "$IPC_TOKEN_FILE")"
printf '%s\n' "$SERVER" > "$SERVER_FILE"
write_status starting ""
start_ipc
echo "Neovide will attach to Termux nvim at $SERVER"
echo "Working directory: $NEOVIDE_DIR"

while true; do
  # Start nvim in the background: a foreground nvim blocks the whole monitoring
  # loop, which previously left the status file stuck at "starting".
  write_status starting ""
  echo "Starting Termux nvim at $SERVER"
  LAST_START=$(date +%s)
  nvim --headless --listen "$SERVER" "$@" &
  CHILD_PID=$!

  rpc_failures=0
  while kill -0 "$CHILD_PID" 2>/dev/null; do
    if [ -f "$IPC_SCRIPT" ] && { [ -z "$IPC_PID" ] || ! kill -0 "$IPC_PID" 2>/dev/null; }; then
      start_ipc
    fi
    # Probe first, then publish: writing "stalled" before probing made the
    # status flap every 5s, and the app could read that transient value during
    # its own startup check and give up on a healthy server.
    if rpc_alive; then
      rpc_failures=0
      write_status running "$CHILD_PID" "$$" true
      if [ $(( $(date +%s) - LAST_START )) -ge 30 ]; then
        BACKOFF=1
      fi
    else
      rpc_failures=$((rpc_failures + 1))
      write_status stalled "$CHILD_PID" "$$" false
      if [ "$rpc_failures" -ge 2 ]; then
        changed=$(rpc_changed_count || true)
        if [ "$changed" = "0" ]; then
          echo "Watchdog: RPC stalled with no modified buffers; restarting nvim at $SERVER"
          kill "$CHILD_PID" 2>/dev/null || true
          sleep 1
          kill -9 "$CHILD_PID" 2>/dev/null || true
          break
        fi
        echo "Watchdog: RPC stalled but unsaved buffers cannot be safely discarded"
      fi
    fi
    sleep 5
  done

  wait "$CHILD_PID" 2>/dev/null || true
  CHILD_PID=""
  RESTARTS=$((RESTARTS + 1))
  write_status restarting ""
  echo "Termux nvim exited; restarting in ${BACKOFF}s"
  sleep "$BACKOFF"
  if [ "$BACKOFF" -lt 30 ]; then
    BACKOFF=$((BACKOFF * 2))
  fi
done
