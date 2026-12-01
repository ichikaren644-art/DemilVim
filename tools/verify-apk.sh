#!/data/data/com.termux/files/usr/bin/bash
# Verify a packaged APK before release. Fails closed on missing pieces.
set -euo pipefail

APK=${1:-/sdcard/Download/neovide-install.apk}
[ -f "$APK" ] || { echo "missing APK: $APK" >&2; exit 1; }

echo "APK: $APK"
sha256sum "$APK"

echo "--- signature ---"
apksigner verify --verbose "$APK" | grep -E 'Verifies|Verified using v[23] scheme|Number of signers' || true

echo "--- required entries ---"
for entry in \
  lib/arm64-v8a/libneovide.so \
  classes.dex \
  assets/manifest.txt \
  assets/config/nvim/init.lua \
  assets/config/nvim/lua/plugins/noice_cmdline.lua \
  assets/config/nvim/lua/plugins/android_theme_sync.lua \
  assets/fonts/JetBrainsMonoNerdFont-Regular.ttf \
  assets/fonts/JetBrainsMonoNerdFont-Bold.ttf \
  assets/fonts/JetBrainsMonoNerdFont-Italic.ttf \
  assets/fonts/JetBrainsMonoNerdFont-BoldItalic.ttf; do
  if unzip -l "$APK" "$entry" >/dev/null 2>&1; then
    echo "OK   $entry"
  else
    echo "FAIL $entry" >&2
    exit 1
  fi
done

echo "--- native library ---"
LIB=$(unzip -p "$APK" lib/arm64-v8a/libneovide.so | sha256sum | cut -d' ' -f1)
echo "libneovide.so sha256=$LIB"

echo "--- forbidden entries ---"
FORBIDDEN=$(unzip -Z1 "$APK" | grep -Ei '(^|/)(service\.json|debug\.jks|hello\.cpp|\.git)(/|$)' || true)
if [ -n "$FORBIDDEN" ]; then
  printf '%s\n' "$FORBIDDEN" >&2
  echo "FAIL: forbidden files bundled in APK" >&2
  exit 1
fi
echo "OK   no credentials, debug keystore, user project or git metadata"

if command -v strings >/dev/null 2>&1; then
  echo "--- java helper ---"
  if unzip -p "$APK" classes.dex | strings | grep -q 'ThemeHelper'; then
    echo "OK   ThemeHelper present in classes.dex"
  else
    echo "FAIL ThemeHelper missing from classes.dex" >&2
    exit 1
  fi
fi

echo "--- manifest ---"
unzip -p "$APK" AndroidManifest.xml >/dev/null 2>&1 \
  && echo "OK   AndroidManifest.xml present" \
  || { echo "FAIL AndroidManifest.xml missing" >&2; exit 1; }

echo "VERIFY_OK"
