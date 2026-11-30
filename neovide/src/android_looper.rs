//! Compatibility shim for Android's deprecated `ALooper_pollAll`.
//!
//! Recent NDK/sysroot shims expose `ALooper_pollOnce` but not the older
//! `ALooper_pollAll` symbol used by the bundled winit Android backend. The shim
//! drains callback-only events before returning, matching pollAll semantics.

use std::os::raw::{c_int, c_void};

const ALOOPER_POLL_CALLBACK: c_int = -2;

unsafe extern "C" {
    fn ALooper_pollOnce(
        timeout_millis: c_int,
        out_fd: *mut c_int,
        out_events: *mut c_int,
        out_data: *mut *mut c_void,
    ) -> c_int;
}

#[unsafe(no_mangle)]
pub extern "C" fn ALooper_pollAll(
    timeout_millis: c_int,
    out_fd: *mut c_int,
    out_events: *mut c_int,
    out_data: *mut *mut c_void,
) -> c_int {
    let mut timeout = timeout_millis;
    loop {
        let result = unsafe { ALooper_pollOnce(timeout, out_fd, out_events, out_data) };
        if result != ALOOPER_POLL_CALLBACK {
            return result;
        }
        timeout = 0;
    }
}
