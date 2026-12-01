#!/data/data/com.termux/files/usr/bin/bash
# One-shot installer for the Termux-hosted DemilVim server.
#
# Running this script:
#   1. starts the supervised server immediately,
#   2. installs an idempotent block in ~/.bashrc and ~/.profile so the next
#      Termux shell starts it again if Android killed Termux,
#   3. prints the live runtime status.
#
# The supervisor detaches with setsid/nohup and restarts nvim automatically.
# Opening Termux again only triggers it; it never starts a duplicate server.
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "$0")/.." && pwd)
BASHRC=${BASHRC:-$HOME/.bashrc}
PROFILE=${PROFILE:-$HOME/.profile}
SERVER=${NEOVIDE_SERVER:-127.0.0.1:7777}

python3 - "$BASHRC" "$PROFILE" "$ROOT" "$SERVER" <<'PY'
import pathlib
import sys

bashrc, profile, root = sys.argv[1:4]

start = "# >>> demilvim-autostart >>>"
end = "# <<< demilvim-autostart <<<"
legacy_start = "# --- Neovide server autostart ---"
legacy_end = "unset -f _neovide_autostart"

block = """# >>> demilvim-autostart >>>
# Termux hosts the real nvim that DemilVim attaches to. The supervisor
# detaches and restarts nvim on its own; this shell only wakes it if Android
# killed Termux. The RPC check uses a timeout so a stalled server cannot hang
# the shell prompt.
_demilvim_autostart() {
    [[ $- == *i* ]] || return 0
    local script="__ROOT__/start-termux-neovide.sh"
    local server="__SERVER__"
    [[ -r "$script" ]] || return 0
    timeout -k 1 2 nvim --server "$server" --remote-expr '1' >/dev/null 2>&1 && return 0
    nohup bash "$script" >/dev/null 2>&1 </dev/null &
    disown 2>/dev/null || true
}
_demilvim_autostart
unset -f _demilvim_autostart
# <<< demilvim-autostart <<<
""".replace("__ROOT__", root).replace("__SERVER__", sys.argv[4] if len(sys.argv) > 4 else "127.0.0.1:7777")


def install(path: str) -> None:
    target = pathlib.Path(path)
    text = target.read_text() if target.exists() else ""

    lines = text.splitlines()
    kept = []
    i = 0
    while i < len(lines):
        stripped = lines[i].strip()
        if stripped == start:
            while i < len(lines) and lines[i].strip() != end:
                i += 1
            if i < len(lines):
                i += 1
            continue
        if stripped == legacy_start:
            while i < len(lines) and lines[i].strip() != legacy_end:
                i += 1
            if i < len(lines):
                i += 1
            continue
        kept.append(lines[i])
        i += 1

    cleaned = "\n".join(kept).rstrip()
    target.write_text((cleaned + "\n\n" if cleaned else "") + block)


install(bashrc)
install(profile)
PY

echo "Installed DemilVim autostart in $BASHRC and $PROFILE"

# The default invocation spawns one detached supervisor and returns. If a
# server is already healthy it only reports status.
bash "$ROOT/start-termux-neovide.sh" >/dev/null 2>&1 || true

STATUS="$ROOT/start-termux-neovide.sh"
for _ in $(seq 1 20); do
  STATE=$(bash "$STATUS" --status 2>/dev/null || true)
  if grep -q '"state":"running"' <<<"$STATE"; then
    break
  fi
  sleep 0.5
done

echo "DemilVim server status:"
echo "$STATE"
