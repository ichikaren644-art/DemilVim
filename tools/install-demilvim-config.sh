#!/data/data/com.termux/files/usr/bin/bash
# Install the DemilVim Lua config and its offline plugin bundle into Termux.
# Default is add-only: existing files are never overwritten. --force replaces
# them after creating timestamped backups.
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "$0")/.." && pwd)
CONFIG_SRC="$ROOT/assets/config/nvim"
PLUGIN_SRC="$ROOT/assets/data/nvim/lazy"
CONFIG_DST=${NEOVIM_CONFIG:-$HOME/.config/nvim}
PLUGIN_DST=${NEOVIM_LAZY_DIR:-$HOME/.local/share/nvim/lazy}

usage() {
  cat <<'EOF'
Usage: install-demilvim-config.sh [add|--force]

  add      Copy missing config/plugin files only (default, safe).
  --force  Back up existing config and plugin directories, then replace them.
  --help   Show this help.

Environment overrides:
  NEOVIM_CONFIG    Destination config directory (default ~/.config/nvim)
  NEOVIM_LAZY_DIR  Destination lazy plugin directory (default ~/.local/share/nvim/lazy)
EOF
}

MODE=${1:-add}
case "$MODE" in
  add) FORCE=0 ;;
  --force|force) FORCE=1 ;;
  --help|-h) usage; exit 0 ;;
  *) echo "Unknown mode: $MODE" >&2; usage >&2; exit 2 ;;
esac

for src in "$CONFIG_SRC" "$PLUGIN_SRC"; do
  if [ ! -d "$src" ]; then
    echo "Missing source directory: $src" >&2
    exit 1
  fi
done

backup() {
  local dir=$1 stamp=$2 dest
  [ -d "$dir" ] || return 0
  dest="${dir}.demilvim-backup.${stamp}"
  cp -a -- "$dir" "$dest"
  echo "Backup: $dest"
}

copy_tree() {
  local src=$1 dst=$2
  mkdir -p -- "$dst"
  if [ "$FORCE" = 1 ]; then
    cp -a -- "$src/." "$dst/"
  else
    cp -an -- "$src/." "$dst/" 2>/dev/null || true
  fi
}

if [ "$FORCE" = 1 ]; then
  stamp=$(date +%Y%m%d%H%M%S)
  backup "$CONFIG_DST" "$stamp"
  backup "$PLUGIN_DST" "$stamp"
fi

copy_tree "$CONFIG_SRC" "$CONFIG_DST"
copy_tree "$PLUGIN_SRC" "$PLUGIN_DST"

echo "DemilVim config: $CONFIG_DST"
echo "Offline plugins: $PLUGIN_DST"
echo "Mode: $([ "$FORCE" = 1 ] && echo force || echo add-only)"
echo "Done. Start Neovim with: nvim"
