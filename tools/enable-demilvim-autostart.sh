#!/data/data/com.termux/files/usr/bin/bash
# One-shot installer for the Termux-hosted DemilVim server.
#
# Running this script:
#   1. finds (or clones) the DemilVim repo,
#   2. starts the supervised server immediately,
#   3. installs an idempotent block in ~/.bashrc and ~/.profile,
#   4. installs a PATH-stable `demilvim-server` wrapper,
#   5. prints the live runtime status.
#
# The supervisor detaches with setsid/nohup and restarts nvim automatically.
# Opening Termux again only triggers it; it never starts a duplicate server.
set -euo pipefail

PREFIX=${PREFIX:-/data/data/com.termux/files/usr}
BASHRC=${BASHRC:-$HOME/.bashrc}
PROFILE=${PROFILE:-$HOME/.profile}
SERVER=${NEOVIDE_SERVER:-127.0.0.1:7777}
REPO_URL=${REPO_URL:-https://github.com/ichikaren644-art/DemilVim.git}

ROOT=${NEOVIDE_ROOT:-$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)}
if [ ! -f "$ROOT/start-termux-neovide.sh" ]; then
  ROOT=""
  for candidate in "$HOME/DemilVim" "$HOME/neovide-android" "$HOME/neovide"; do
    if [ -f "$candidate/start-termux-neovide.sh" ]; then
      ROOT=$candidate
      break
    fi
  done
fi

if [ -z "$ROOT" ]; then
  echo "DemilVim repo not found; cloning to ~/DemilVim"
  if ! command -v git >/dev/null 2>&1; then
    pkg install -y git >/dev/null
  fi
  target="$HOME/DemilVim"
  if [ -e "$target" ] && [ ! -f "$target/start-termux-neovide.sh" ]; then
    target="$HOME/DemilVim-$(date +%s)"
  fi
  git clone "$REPO_URL" "$target"
  ROOT=$target
fi

if [ ! -f "$ROOT/start-termux-neovide.sh" ]; then
  echo "Cannot find $ROOT/start-termux-neovide.sh" >&2
  exit 1
fi

python3 - "$BASHRC" "$PROFILE" "$ROOT" "$SERVER" <<'PY'
import pathlib
import sys

bashrc, profile, root, server = sys.argv[1:5]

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
    local server="${NEOVIDE_SERVER:-__SERVER__}"
    local script=""
    if [ -n "${NEOVIDE_ROOT:-}" ] && [ -r "$NEOVIDE_ROOT/start-termux-neovide.sh" ]; then
        script="$NEOVIDE_ROOT/start-termux-neovide.sh"
    else
        for d in "__ROOT__" "$HOME/DemilVim" "$HOME/neovide-android" "$HOME/neovide"; do
            if [ -r "$d/start-termux-neovide.sh" ]; then
                script="$d/start-termux-neovide.sh"
                break
            fi
        done
    fi
    [[ -n "$script" ]] || return 0
    timeout -k 1 2 nvim --server "$server" --remote-expr '1' >/dev/null 2>&1 && return 0
    nohup bash "$script" >/dev/null 2>&1 </dev/null &
    disown 2>/dev/null || true
}
_demilvim_autostart
unset -f _demilvim_autostart
# <<< demilvim-autostart <<<
""".replace("__ROOT__", root).replace("__SERVER__", server)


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

mkdir -p "$PREFIX/bin"
cat > "$PREFIX/bin/demilvim-server" <<EOF
#!/data/data/com.termux/files/usr/bin/bash
# Stable entry point created by enable-demilvim-autostart.sh.
exec bash "$ROOT/start-termux-neovide.sh" "\$@"
EOF
chmod +x "$PREFIX/bin/demilvim-server"

echo "Installed DemilVim autostart in $BASHRC and $PROFILE"
echo "Installed command: $PREFIX/bin/demilvim-server"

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
