#!/data/data/com.termux/files/usr/bin/bash
# Package a Rust cdylib as a NativeActivity APK, entirely on-device.
set -euo pipefail
source "$(dirname "$0")/env.sh"

APP=${APP:-neovide}
SO=${SO:-$PROJECT_ROOT/neovide/target/aarch64-linux-android/release/libneovide.so}
OUT=${OUT:-$PROJECT_ROOT/$APP.apk}
WORK=$PROJECT_ROOT/apk-work
PKG=${PKG:-dev.neovide.android}
VERSION_CODE=${VERSION_CODE:-1}
VERSION_NAME=${VERSION_NAME:-0.1.0}
ICON_SRC=${ICON_SRC:-$HOME/file_00000000764482078b9cf6cedae24df4.png}
# Pure-Rust input path: no IME bridge, no JNI input crashes. A small Java
# helper is included when present so system bars can be colored on the main
# thread; it does not replace the plain NativeActivity.
JAVA_SRC=${JAVA_SRC:-}
if [ -z "$JAVA_SRC" ] && [ -d "$PROJECT_ROOT/java-src" ]; then
  JAVA_SRC="$PROJECT_ROOT/java-src"
fi
if [ -z "$JAVA_SRC" ]; then
  JAVA_SRC="$PROJECT_ROOT/java-src-disabled"
fi

rm -rf "$WORK"
mkdir -p "$WORK/lib/arm64-v8a" "$WORK/build" "$WORK/build/classes"

# Keep the asset extraction manifest in sync with the files that are actually
# shipped. Android AssetManager enumeration is unreliable for nested assets.
(
  cd "$PROJECT_ROOT/assets"
  find config data runtime fonts python -type f 2>/dev/null | sort > manifest.txt
)

# Pure-Rust builds need no Java. The virtual keyboard is drawn by Skia and
# sends keys directly to Neovim, so no IME, EditText or JNI is involved.
HAS_CODE=false
if [ -d "$JAVA_SRC" ]; then
  find "$JAVA_SRC" -type f -name '*.java' -print > "$WORK/build/java-sources.txt"
  if [ -s "$WORK/build/java-sources.txt" ]; then
    javac -source 8 -target 8 -encoding UTF-8 \
      -classpath "$PROJECT_ROOT/android.jar" \
      -d "$WORK/build/classes" @"$WORK/build/java-sources.txt"
    java -cp "$PROJECT_ROOT/d8.jar" com.android.tools.r8.D8 \
      --lib "$PROJECT_ROOT/android.jar" --min-api 26 --output "$WORK/build" \
      $(find "$WORK/build/classes" -type f -name '*.class' -print)
    test -f "$WORK/build/classes.dex"
    HAS_CODE=true
  fi
fi

# Only builds that actually provide a custom Activity subclass need a custom
# entry point. Helper classes alone keep the plain NativeActivity.
if [ "$HAS_CODE" = true ] && grep -Rqs 'class NeovideActivity' "$JAVA_SRC"; then
  ACTIVITY=${ACTIVITY:-dev.neovide.android.NeovideActivity}
else
  ACTIVITY=${ACTIVITY:-android.app.NativeActivity}
fi

# Use the PNG in Termux home as the launcher icon when available.
ICON_ATTR=""
LINK_RES=()
if [ -f "$ICON_SRC" ]; then
  for spec in "mdpi:48" "hdpi:72" "xhdpi:96" "xxhdpi:144" "xxxhdpi:192"; do
    density=${spec%%:*}
    size=${spec##*:}
    mkdir -p "$WORK/res/mipmap-$density"
    convert "$ICON_SRC" -resize "${size}x${size}" -strip "$WORK/res/mipmap-$density/ic_launcher.png"
  done
  aapt2 compile --dir "$WORK/res" -o "$WORK/build/res.flata"
  ICON_ATTR='android:icon="@mipmap/ic_launcher"'
  LINK_RES=(-R "$WORK/build/res.flata")
fi

cat > "$WORK/AndroidManifest.xml" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android"
    package="$PKG"
    android:versionCode="$VERSION_CODE"
    android:versionName="$VERSION_NAME">
  <uses-sdk android:minSdkVersion="26" android:targetSdkVersion="28" />
  <uses-feature android:glEsVersion="0x00030000" android:required="true" />
  <uses-permission android:name="android.permission.INTERNET" />
  <uses-permission android:name="com.termux.permission.RUN_COMMAND" />
  <uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE" />
  <uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE" />
  <application android:label="DemilVim" android:hasCode="$HAS_CODE" android:debuggable="true"
      $ICON_ATTR android:requestLegacyExternalStorage="true">
    <activity android:name="$ACTIVITY"
        android:exported="true"
        android:label="DemilVim"
        android:configChanges="orientation|keyboard|keyboardHidden|screenSize|screenLayout|uiMode|density"
        android:windowSoftInputMode="adjustResize">
      <meta-data android:name="android.app.lib_name" android:value="$APP" />
      <intent-filter>
        <action android:name="android.intent.action.MAIN" />
        <category android:name="android.intent.category.LAUNCHER" />
      </intent-filter>
    </activity>
  </application>
</manifest>
EOF

# Bundle extra shared libraries (libc++_shared, etc.) if present.
for extra in ${EXTRA_SO:-}; do
  cp "$extra" "$WORK/lib/arm64-v8a/"
done
cp "$SO" "$WORK/lib/arm64-v8a/lib$APP.so"

# Skia links against the shared C++ runtime on Android.
if [ -f "$PREFIX/lib/libc++_shared.so" ]; then
  cp "$PREFIX/lib/libc++_shared.so" "$WORK/lib/arm64-v8a/"
fi

aapt2 link \
  -o "$WORK/build/unaligned.apk" \
  -I "$PROJECT_ROOT/android.jar" \
  --manifest "$WORK/AndroidManifest.xml" \
  "${LINK_RES[@]}" \
  --min-sdk-version 26 \
  --target-sdk-version 28 \
  --version-code "$VERSION_CODE" \
  --version-name "$VERSION_NAME"

# aapt2 creates a minimal APK; add native libraries, classes.dex and the nvim runtime assets.
python3 - "$WORK/build/unaligned.apk" "$WORK/lib" "$PROJECT_ROOT/assets" "$WORK/build/classes.dex" <<'PY'
import os, sys, zipfile
apk, libdir, assetsdir, dex = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
with zipfile.ZipFile(apk, 'a', allowZip64=True) as z:
    if os.path.exists(dex) and 'classes.dex' not in z.namelist():
        zi = zipfile.ZipInfo('classes.dex')
        zi.compress_type = zipfile.ZIP_STORED
        zi.external_attr = 0o644 << 16
        z.writestr(zi, open(dex, 'rb').read())
    for base, prefix, compress in ((libdir, 'lib/', False), (assetsdir, 'assets/', True)):
        for root, _, files in os.walk(base):
            for f in files:
                path = os.path.join(root, f)
                arc = prefix + os.path.relpath(path, base).replace(os.sep, '/')
                if arc in z.namelist():
                    continue
                zi = zipfile.ZipInfo(arc)
                zi.compress_type = zipfile.ZIP_DEFLATED if compress else zipfile.ZIP_STORED
                zi.external_attr = 0o644 << 16
                z.writestr(zi, open(path, 'rb').read())
PY

# Android requires zip alignment: resources.arsc on 4-byte boundaries and
# uncompressed native libraries on 16 KiB boundaries (also valid for 4 KiB
# devices). Python has no zipalign, so rebuild the archive with padded extras.
python3 - "$WORK/build/unaligned.apk" "$WORK/build/aligned.apk" <<'PY'
import struct, sys, zipfile
src, dst = sys.argv[1], sys.argv[2]

def align_of(name):
    if name in ('resources.arsc', 'classes.dex'):
        return 4
    if name.startswith('lib/') and name.endswith('.so'):
        return 16384
    return 1

with zipfile.ZipFile(src) as zin, zipfile.ZipFile(dst, 'w') as zout:
    for info in zin.infolist():
        data = zin.read(info.filename)
        new = zipfile.ZipInfo(info.filename, date_time=info.date_time)
        new.compress_type = info.compress_type
        new.external_attr = info.external_attr
        new.internal_attr = info.internal_attr
        new.create_system = info.create_system
        align = align_of(info.filename)
        if align > 1:
            base = zout.fp.tell() + 30 + len(info.filename.encode('utf-8')) + 4
            pad = (-base) % align
            new.extra = struct.pack('<HH', 0xd935, pad) + b'\0' * pad
        zout.writestr(new, data)
PY

if [ ! -f "$PROJECT_ROOT/debug.jks" ]; then
  keytool -genkeypair -v -keystore "$PROJECT_ROOT/debug.jks" \
    -storepass android -keypass android -alias androiddebugkey \
    -keyalg RSA -keysize 2048 -validity 10000 \
    -dname "CN=Android Debug,O=Android,C=US" >/dev/null
fi

cp "$WORK/build/aligned.apk" "$OUT"
apksigner sign --ks "$PROJECT_ROOT/debug.jks" \
  --ks-pass pass:android --key-pass pass:android \
  --v1-signing-enabled true --v2-signing-enabled true --v3-signing-enabled true "$OUT"
apksigner verify --verbose "$OUT"
echo "APK ready: $OUT ($(du -h "$OUT" | cut -f1))"
