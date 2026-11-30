# Benchmarks

This file defines the measurement protocol so that results are comparable and
not fabricated. One preliminary GLES frame-time sample is recorded below; it is
not a 120/144 Hz certification and does not replace the full renderer benchmark.

## Test device

- Model: OnePlus OPD2408 (Oppo Pad 3)
- SoC: MediaTek Dimensity 8350
- GPU: Mali-G615 MC6
- RAM: 12 GB
- Android: 15 (API 35), OxygenOS
- Build: current release APK SHA256, recorded with each run

## Conditions to record

- Battery level and charging state
- Display refresh rate and brightness
- Thermal state (`dumpsys thermalservice`)
- Termux nvim PID and restart count from `neovide-runtime.json`
- OpenCode model/provider (never record credentials)
- Project size and file count

## Metrics

| Metric | Method | Target | Result |
|---|---|---|---|
| Cold start to first editor frame | `logcat` timestamps + app trace | < 1500 ms | not measured |
| Editor attach to nvim | debug log bootstrap timestamps | < 1000 ms | not measured |
| Frame time p50/p95/p99 | Skia frame instrumentation | <= 8.3 ms at 120 Hz | preliminary GLES sample below |
| Input-to-paint latency | high-speed capture or instrumented touch trace | < 30 ms | not measured |
| Scroll smoothness | dropped-frame counter over 10 s swipe | 0 sustained drops | not measured |
| RSS / PSS | `dumpsys meminfo dev.neovide.android` | documented baseline | not measured |
| CPU while idle | `top -H` over 60 s | documented baseline | not measured |
| Battery drain | Battery Historian over 30 min | documented baseline | not measured |
| C++ compile time | `time clang++ ...` | documented baseline | not measured |
| AI first-token latency | OpenCode API timestamps | documented baseline | not measured |

## Preliminary GLES frame sample

Recorded with `demilvim-frame-log` enabled on the Oppo Pad 3 / Mali-G615. These
are interactive idle/edit sessions, not a synthetic GPU benchmark:

- `n=360 avg=7.28 p50=6.94 p95=8.11 p99=16.28`
- final launch: `n=120 avg=7.42 p50=6.90 p95=10.31 p99=22.79`

Later launches showed `n=120 avg=7.70..8.06 p50=6.92..6.94 p95=8.46..16.45
p99=32.63..44.39` while the app was repeatedly relaunched during validation.
Record battery, thermal state, refresh rate and brightness before treating any
of these as a release number.

## Renderer comparison

Do not switch from OpenGL ES to Vulkan based on assumption. Run the same benchmark
suite against both paths on the Mali-G615 and record frame time, power and
stability. Keep the lower-power path if frame targets are both met.

## Reproduce

1. Force-stop the app and clear only app cache, never user projects.
2. Restart the Termux supervisor and wait for `state=running`.
3. Launch Neovide and record timestamps from
   `/sdcard/Download/neovide-debug.log`.
4. Run each workload three times; discard the first run.
5. Append results with the APK hash and device conditions.
