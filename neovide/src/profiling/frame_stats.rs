//! Lightweight Android frame-time logger for on-device benchmarks.
//!
//! Create `/sdcard/Download/demilvim-frame-log` before launching the app to
//! enable it. Every 120 rendered frames, a `perf: frame_ms` line with avg,
//! p50, p95 and p99 values is written through `android_log`. Removing the flag
//! disables the logger on the next launch.

use std::collections::VecDeque;
use std::path::Path;
use std::sync::Mutex;
use std::sync::OnceLock;
use std::sync::atomic::AtomicU64;
use std::sync::atomic::Ordering;

const LOG_FLAG: &str = "/sdcard/Download/demilvim-frame-log";
const SAMPLE_WINDOW: usize = 600;
const LOG_EVERY: u64 = 120;

static ENABLED: OnceLock<bool> = OnceLock::new();
static SAMPLES: Mutex<VecDeque<f32>> = Mutex::new(VecDeque::new());
static COUNT: AtomicU64 = AtomicU64::new(0);

fn enabled() -> bool {
    *ENABLED.get_or_init(|| Path::new(LOG_FLAG).exists())
}

pub fn record_frame(dt_seconds: f32) {
    if !enabled() {
        return;
    }

    let millis = dt_seconds * 1000.0;
    if !millis.is_finite() || millis <= 0.0 || millis > 1000.0 {
        return;
    }

    let count = COUNT.fetch_add(1, Ordering::Relaxed) + 1;
    let mut samples = SAMPLES.lock().unwrap_or_else(|error| error.into_inner());
    samples.push_back(millis);
    while samples.len() > SAMPLE_WINDOW {
        samples.pop_front();
    }
    if count % LOG_EVERY != 0 || samples.is_empty() {
        return;
    }

    let mut sorted: Vec<f32> = samples.iter().copied().collect();
    sorted.sort_by(|left, right| left.total_cmp(right));
    let len = sorted.len();
    let average = sorted.iter().sum::<f32>() / len as f32;
    let p50 = sorted[len / 2];
    let p95 = sorted[(len * 95) / 100];
    let p99 = sorted[(len * 99) / 100];

    crate::android_log(&format!(
        "perf: frame_ms n={len} avg={average:.2} p50={p50:.2} p95={p95:.2} p99={p99:.2}"
    ));
}
