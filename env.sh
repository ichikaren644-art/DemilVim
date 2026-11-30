#!/data/data/com.termux/files/usr/bin/bash
# Shared environment for building aarch64-linux-android artifacts on-device.
export PREFIX="${PREFIX:-/data/data/com.termux/files/usr}"
export PROJECT_ROOT="$HOME/neovide-android"
export FAKE_NDK="$PROJECT_ROOT/fake-ndk"
export ANDROID_NDK="$FAKE_NDK"
export NDK="$FAKE_NDK"

# The NDK sysroot expects usr/include + usr/lib; Termux has include + lib at $PREFIX.
export SYSROOT="$FAKE_NDK/toolchains/llvm/prebuilt/linux-x86_64/sysroot"
export API=26
export TARGET=aarch64-linux-android$API

export CC_aarch64_linux_android="$PROJECT_ROOT/bin/clang-android"
export CXX_aarch64_linux_android="$PROJECT_ROOT/bin/clangpp-android"
export AR_aarch64_linux_android="$(command -v llvm-ar || echo ar)"
export RANLIB_aarch64_linux_android="$(command -v llvm-ranlib || echo ranlib)"

export PATH="$PROJECT_ROOT/bin:$PREFIX/bin:$PATH"

rust_env() {
  export CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER="$PROJECT_ROOT/bin/clang-android"
  export RUSTFLAGS="-C link-arg=--target=$TARGET -C link-arg=--sysroot=$SYSROOT -C link-arg=-fuse-ld=lld"
}
