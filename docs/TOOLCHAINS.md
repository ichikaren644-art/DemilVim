# Toolchain and device reporting

Use `tools/toolchain_report.py` before recording any benchmark result. It emits
a redacted JSON snapshot containing:

- compiler/runtime versions (`rustc`, `cargo`, `clang`, `clang++`, `cmake`,
  `ninja`, `python3`, `node`, `bun`, `git`, `nvim`, `opencode`)
- Android model, board, platform, and SDK properties
- runtime status from `/sdcard/Download/neovide-runtime.json`
- IPC token presence and socket name, never the token itself
- SHA256 of `/sdcard/Download/DemilVim-final.apk`

The script does not read `~/.config/opencode/service.json`, provider keys, or
IPC token contents. Version strings are sanitized before output.

```sh
python3 tools/toolchain_report.py
python3 tools/toolchain_report.py --out /sdcard/Download/demilvim-toolchain.json
```

Attach the generated JSON to benchmark entries in `docs/BENCHMARKS.md` so
results are tied to an exact APK hash and toolchain set.
