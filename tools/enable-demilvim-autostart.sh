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
# Pure Bash - no python3 dependency. The supervisor detaches with setsid/nohup
# and restarts nvim automatically. Opening Termux again only triggers it.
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

START='# >>> demilvim-autostart >>>'
END='# <<< demilvim-autostart <<<'
LEGACY_START='# --- Neovide server autostart ---'
LEGACY_END='unset -f _neovide_autostart'

BLOCK_FILE=$(mktemp)
cat > "$BLOCK_FILE" <<'EOF'
# >>> demilvim-autostart >>>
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
EOF
sed -i "s|__ROOT__|$ROOT|g; s|__SERVER__|$SERVER|g" "$BLOCK_FILE"

install_block() {
  local target=$1
  local tmp="${target}.demilvim.tmp.$$"

  if [ -f "$target" ]; then
    awk -v s="$START" -v e="$END" -v ls="$LEGACY_START" -v le="$LEGACY_END" '
      BEGIN { mode = "" }
      $0 == s { mode = "new"; next }
      $0 == ls { mode = "legacy"; next }
      mode == "new" {
        if ($0 == e) mode = ""
        next
      }
      mode == "legacy" {
        if ($0 == le) mode = ""
        next
      }
      { print }
    ' "$target" > "$tmp"
  else
    : > "$tmp"
  fi

  if [ -s "$tmp" ] && [ "$(tail -c 1 "$tmp" | wc -l)" -eq 0 ]; then
    printf '\n' >> "$tmp"
  fi
  cat "$tmp" > "$target"
  printf '\n' >> "$target"
  cat "$BLOCK_FILE" >> "$target"
  rm -f "$tmp"
}

install_block "$BASHRC"
install_block "$PROFILE"
rm -f "$BLOCK_FILE"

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
