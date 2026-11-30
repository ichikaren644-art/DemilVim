#!/data/data/com.termux/files/usr/bin/bash
# Collect a minimal, self-contained Python 3 runtime for the Android APK.
# Neovide runs under dev.neovide.android and cannot read Termux's files, so
# Python + its stdlib must be bundled as APK assets and extracted at startup.
set -euo pipefail
source "$(dirname "$0")/env.sh"

OUT="$PROJECT_ROOT/assets/python"
PREFIX_LIB="$PREFIX/lib"
PY_STDLIB="$PREFIX_LIB/python3.14"
rm -rf "$OUT"
mkdir -p "$OUT/bin" "$OUT/lib/python3.14/lib-dynload"

cp -L "$PREFIX/bin/python3.14" "$OUT/bin/python3.14"
cp -L "$PREFIX/bin/python3.14" "$OUT/bin/python3"
cp -L "$PREFIX/bin/python3.14" "$OUT/bin/python"

python3 - "$PREFIX_LIB" "$PY_STDLIB" "$OUT" <<'PY'
import os, re, shutil, subprocess, sys

prefix_lib, stdlib, out = sys.argv[1], sys.argv[2], sys.argv[3]
lib_out = os.path.join(out, "lib")


def needed(path):
    try:
        data = subprocess.check_output(
            ["readelf", "-d", path], text=True, errors="replace"
        )
    except subprocess.CalledProcessError:
        return []
    return re.findall(r"NEEDED\)\s+Shared library: \[([^\]]+)\]", data)


def copy_file(src, dst):
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    if os.path.islink(src):
        src = os.path.realpath(src)
    if not os.path.exists(dst) or os.path.getsize(dst) != os.path.getsize(src):
        shutil.copyfile(src, dst, follow_symlinks=True)


# Library closure for the launcher, libpython and every extension module.
roots = [
    os.path.join(out, "bin", "python3.14"),
    os.path.join(prefix_lib, "libpython3.14.so"),
]
dynload = os.path.join(stdlib, "lib-dynload")
for name in os.listdir(dynload):
    if name.endswith(".so"):
        roots.append(os.path.join(dynload, name))

seen = set()
queue = list(roots)
while queue:
    candidate = queue.pop(0)
    if candidate in seen or not os.path.exists(candidate):
        continue
    seen.add(candidate)
    for lib in needed(candidate):
        src = os.path.join(prefix_lib, lib)
        if os.path.exists(src):
            copy_file(src, os.path.join(lib_out, lib))
            queue.append(os.path.realpath(src))

# Slim stdlib: skip site-packages, tests, bundler/caches and build config.
skip_dirs = {
    "site-packages",
    "ensurepip",
    "test",
    "idlelib",
    "turtledemo",
    "__pycache__",
}
skip_prefixes = ("config-", ".git")
for root, dirs, files in os.walk(stdlib):
    dirs[:] = sorted(
        d
        for d in dirs
        if d not in skip_dirs and not d.startswith(skip_prefixes)
    )
    for name in sorted(files):
        if name.endswith((".pyc", ".pyo")) or name.startswith(skip_prefixes):
            continue
        src = os.path.join(root, name)
        rel = os.path.relpath(src, stdlib)
        copy_file(src, os.path.join(out, "lib", "python3.14", rel))

print("python runtime:", out)
PY

find "$OUT" -type f | wc -l
du -sh "$OUT"
