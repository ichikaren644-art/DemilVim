# Building

All builds happen **on the device in Termux**. The project uses a fake NDK
sysroot that maps Termux headers/libraries to the Android NDK layout.

## Prerequisites

```sh
pkg install rust clang cmake ninja python nodejs-lts bun git aapt2 apksigner imagemagick
```

Termux must allow external app commands:

```text
~/.termux/termux.properties
allow-external-apps=true
```

## Environment

```sh
cd ~/neovide-android
source ./env.sh
rust_env
```

Key variables:

- `TARGET=aarch64-linux-android26`
- `SYSROOT=$FAKE_NDK/toolchains/llvm/prebuilt/linux-x86_64/sysroot`
- Native linker: `bin/clang-android`
- Output library: `neovide/target/aarch64-linux-android/release/libneovide.so`

The checked-in `neovide/.cargo/config.toml` records the paths used on the
development device. `env.sh` and `rust_env` are authoritative; update the Cargo
config when building on a different home directory.

## Repository layout

- `neovide/` — the modified Neovide source tree, imported with its upstream
  history into this repository. Its previous `origin` was upstream Neovide and
  is not the DemilVim remote.
- `assets/` — offline LazyVim config, plugins, runtime, fonts and Python host.
- `tools/` — verifier, IPC test client, and environment report scripts.
- `start-termux-neovide.sh` — supervised Termux Neovim server.
- `java-src/` — Android helper classes compiled into `classes.dex`.
- `docs/` — architecture, security, IPC, benchmark and reconnect notes.

Build outputs (`apk-work/`, `fake-ndk/`, `bin/`, `neovide/target/`), APKs,
archives, jars and signing keys are ignored.

## Build the Rust library

Only the library target is valid on Android. The unused binary target fails to
link against `ALooper_pollAll`, so do not build the whole workspace.

```sh
cd neovide
cargo build --release --target aarch64-linux-android --lib
```

## Package and sign

```sh
cd ~/neovide-android
OUT=/sdcard/Download/neovide-install.apk bash package-apk.sh
sha256sum /sdcard/Download/neovide-install.apk
```

`debug.jks` is intentionally not tracked. If it is absent, `package-apk.sh`
generates a local debug keypair with the standard `android` password and alias
`androiddebugkey`. Never commit a keystore, token, or `service.json`.

The script:

1. Generates `apk-work/AndroidManifest.xml`.
2. Compiles resources and links a minimal APK with `aapt2`.
3. Appends `lib/arm64-v8a/libneovide.so`, `libc++_shared.so` and all `assets/`.
4. Aligns native libraries to 16 KiB.
5. Signs with `debug.jks` using APK Signature Scheme v2/v3.

Current release hash is printed by `sha256sum` and reported after each build.
Run the release verifier before installing:

```sh
tools/verify-apk.sh /sdcard/Download/neovide-install.apk
```

It checks signature, required native library, manifest and newly added Lua
assets.
The installed APK can be compared with:

```sh
pm path dev.neovide.android | sed 's/^package://' | xargs sha256sum
```

## Install

```sh
termux-open --view --content-type application/vnd.android.package-archive \
  /sdcard/Download/neovide-install.apk
```

If the installer prompt does not appear, open **Files → Download →
neovide-install.apk**.

## Runtime restart

The GUI does not bundle a fallback Neovim. It wakes Termux and waits for the
server at `127.0.0.1:7777`.

```sh
bash ~/neovide-android/start-termux-neovide.sh
```

Useful state files:

- Address: `/sdcard/Download/neovide-server.txt`
- GUI log: `/sdcard/Download/neovide-debug.log`
- Server log: `/sdcard/Download/termux-nvim-server.log`
- Bundle marker: `~/.neovide-bundle-v28` (name changes when bundled config changes)

## Lua asset validation

Before packaging:

```sh
cd assets/config/nvim
nvim --headless \
  -c 'lua for _,f in ipairs(vim.fn.glob("lua/**/*.lua", true, true)) do local ok,err=loadfile(f); if not ok then print("FAIL "..f..": "..tostring(err)) end end' \
  -c 'qa!'
```

## Known build limitations

- Full `cargo build --release --target aarch64-linux-android` tries to link an
  unused binary and fails; use `--lib`.
- `package-apk.sh` currently targets SDK 28 and leaves `android:debuggable=true`;
  both must be changed for a production release.
- Legacy APKs and backup directories are preserved intentionally; do not delete
  them without an explicit cleanup decision.
