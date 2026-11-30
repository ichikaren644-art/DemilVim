#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail
source "$(dirname "$0")/env.sh"

mkdir -p "$PROJECT_ROOT/bin" \
  "$FAKE_NDK/toolchains/llvm/prebuilt/linux-x86_64" \
  "$FAKE_NDK/sources/android/cpufeatures"

cat > "$FAKE_NDK/source.properties" <<'EOF'
Pkg.Revision = 30.0.0
Pkg.UserSrc = false
AndroidVersion.ApiLevel = 26
EOF

# Headers and libraries from Termux's NDK sysroot package.
ln -sfn "$PREFIX/include" "$FAKE_NDK/toolchains/llvm/prebuilt/linux-x86_64/sysroot-include"
ln -sfn "$PREFIX/lib" "$FAKE_NDK/toolchains/llvm/prebuilt/linux-x86_64/sysroot-lib"
mkdir -p "$SYSROOT/usr"
ln -sfn "$PREFIX/include" "$SYSROOT/usr/include"
ln -sfn "$PREFIX/lib" "$SYSROOT/usr/lib"

# cpufeatures is referenced by Skia's bindgen args.
if [ ! -f "$FAKE_NDK/sources/android/cpufeatures/cpu-features.h" ]; then
  cat > "$FAKE_NDK/sources/android/cpufeatures/cpu-features.h" <<'EOF'
#pragma once
/* Stub: Skia prebuilt binaries are used, so cpufeatures is not compiled. */
EOF
fi

# The tuned Python wrappers map -lc++_static to -lc++_shared and drop -lc++abi.
# Do not replace them during routine setup; FORCE=1 is an explicit opt-in.
if [ "${FORCE:-0}" = 1 ] || [ ! -x "$PROJECT_ROOT/bin/clang-android" ]; then
  cat > "$PROJECT_ROOT/bin/clang-android" <<EOF
#!/data/data/com.termux/files/usr/bin/bash
exec "$PREFIX/bin/clang" --target=$TARGET --sysroot="$SYSROOT" "\$@"
EOF
  chmod +x "$PROJECT_ROOT/bin/clang-android"
fi

if [ "${FORCE:-0}" = 1 ] || [ ! -x "$PROJECT_ROOT/bin/clangpp-android" ]; then
  cat > "$PROJECT_ROOT/bin/clangpp-android" <<EOF
#!/data/data/com.termux/files/usr/bin/bash
exec "$PREFIX/bin/clang++" --target=$TARGET --sysroot="$SYSROOT" "\$@"
EOF
  chmod +x "$PROJECT_ROOT/bin/clangpp-android"
fi

echo "fake NDK ready at $FAKE_NDK"
