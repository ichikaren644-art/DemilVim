#!/data/data/com.termux/files/usr/bin/bash
# Collect nvim + its transitive shared library closure into assets/nvim/.
set -euo pipefail
source "$(dirname "$0")/env.sh"

OUT="$PROJECT_ROOT/assets/nvim"
rm -rf "$OUT"
mkdir -p "$OUT"

NVIM="$PREFIX/libexec/nvim/nvim"
cp "$NVIM" "$OUT/nvim"

python3 - "$PREFIX" "$OUT" "$NVIM" <<'PY'
import os, re, shutil, subprocess, sys
prefix, out, nvim = sys.argv[1], sys.argv[2], sys.argv[3]
seen = set()
queue = [nvim]

def needed(path):
    data = subprocess.check_output(['readelf', '-d', path], text=True, errors='replace')
    return re.findall(r'NEEDED\)\s+Shared library: \[([^\]]+)\]', data)

while queue:
    candidate = queue.pop(0)
    if os.path.basename(candidate) in seen:
        continue
    seen.add(os.path.basename(candidate))
    for lib in needed(candidate):
        src = os.path.join(prefix, 'lib', lib)
        if not os.path.exists(src):
            continue
        dst = os.path.join(out, lib)
        if not os.path.exists(dst):
            shutil.copy2(src, dst)
        queue.append(src)

# Termux's nvim shim preloads this to expose LuaJIT symbols to plugin modules.
for lib in ('libluajit.so', 'libluajit-5.1.so'):
    src = os.path.join(prefix, 'lib', lib)
    if os.path.exists(src) and not os.path.exists(os.path.join(out, lib)):
        shutil.copy2(src, os.path.join(out, lib))

print('\n'.join(sorted(seen)))
PY

cat > "$OUT/nvim-wrapper" <<'EOF'
#!/system/bin/sh
DIR="$(dirname "$0")"
export LD_LIBRARY_PATH="$DIR:$LD_LIBRARY_PATH"
export LD_PRELOAD="$DIR/libluajit.so${LD_PRELOAD:+:$LD_PRELOAD}"
exec "$DIR/nvim" "$@"
EOF
chmod +x "$OUT/nvim-wrapper"

# Bundle the Termux LazyVim config, installed plugins and the Neovim runtime so
# the APK is self-contained. Git histories are dropped to keep the APK small.
CONFIG_OUT="$PROJECT_ROOT/assets/config"
DATA_OUT="$PROJECT_ROOT/assets/data/nvim"
RUNTIME_OUT="$PROJECT_ROOT/assets/runtime"
FONT_OUT="$PROJECT_ROOT/assets/fonts"
rm -rf "$CONFIG_OUT" "$PROJECT_ROOT/assets/data" "$RUNTIME_OUT" "$FONT_OUT"
mkdir -p "$CONFIG_OUT" "$DATA_OUT" "$RUNTIME_OUT" "$FONT_OUT"

cp -a "$HOME/.config/nvim" "$CONFIG_OUT/nvim"

# Nerd Font v3 for Android. Android's FontMgr cannot see APK assets, so the
# Rust side loads these extracted files directly.
cp "$PREFIX/share/fonts/TTF/JetBrainsMonoNerdFont-Regular.ttf" "$FONT_OUT/"
cp "$PREFIX/share/fonts/TTF/JetBrainsMonoNerdFont-Bold.ttf" "$FONT_OUT/"
cp "$PREFIX/share/fonts/TTF/JetBrainsMonoNerdFont-Italic.ttf" "$FONT_OUT/"
cp "$PREFIX/share/fonts/TTF/JetBrainsMonoNerdFont-BoldItalic.ttf" "$FONT_OUT/"
(
  cd "$HOME/.local/share/nvim"
  # Only skip the top-level Mason binary store; never skip the `mason`
  # Lua module inside mason.nvim.
  tar cf - --exclude=.git --exclude='./mason' lazy site
) | (cd "$DATA_OUT" && tar xf -)

cp -a "$PREFIX/share/nvim/runtime/." "$RUNTIME_OUT/"

# Android's AssetManager directory enumeration is unreliable for nested assets,
# so ship an explicit manifest of every file to extract on first launch.
(
  cd "$PROJECT_ROOT/assets"
  # Python assets are collected by collect-python.sh; keep them in the single
  # extraction manifest so re-running this script cannot silently drop them.
  find config data runtime fonts python -type f | sort > manifest.txt
)

echo "total assets: $(du -sh "$PROJECT_ROOT/assets" | cut -f1)"
ls "$OUT" | wc -l
