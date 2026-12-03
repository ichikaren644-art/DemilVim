#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]
// Test naming occasionally uses camelCase with underscores to separate sections of
// the test name.
#![cfg_attr(test, allow(non_snake_case))]
#![allow(unknown_lints)]
#[macro_use]
extern crate neovide_derive;

#[cfg(target_os = "windows")]
#[cfg(test)]
#[macro_use]
extern crate approx;

#[macro_use]
extern crate clap;

mod bridge;
#[cfg(target_os = "android")]
mod android_clipboard;
#[cfg(target_os = "android")]
mod android_looper;
#[cfg(target_os = "android")]
mod android_server;
#[cfg(target_os = "android")]
mod android_window;
mod channel_utils;
mod clipboard;
mod cmd_line;
mod dimensions;
mod editor;
mod errors;
mod frame;
mod ipc;
mod profiling;
mod renderer;
mod running_tracker;
mod settings;
mod units;
mod utils;
mod version;
mod window;

use std::env::args;
use std::env::{self};
use std::fs::File;
use std::fs::OpenOptions;
use std::fs::create_dir_all;
use std::hash::Hash;
use std::hash::Hasher;
use std::io::Write;
use std::panic::PanicHookInfo;
use std::panic::set_hook;
use std::path::PathBuf;
use std::process::ExitCode;
use std::sync::Arc;
use std::time::SystemTime;

use anyhow::Result;
use backtrace::Backtrace;
pub use channel_utils::*;
use cmd_line::CmdLineSettings;
use errors::handle_startup_errors;
#[cfg(not(test))]
use flexi_logger::Cleanup;
#[cfg(not(test))]
use flexi_logger::Criterion;
#[cfg(not(test))]
use flexi_logger::Duplicate;
#[cfg(not(test))]
use flexi_logger::FileSpec;
#[cfg(not(test))]
use flexi_logger::Logger;
#[cfg(not(test))]
use flexi_logger::Naming;
use log::trace;
pub use profiling::startup_profiler;
use renderer::RendererSettings;
use renderer::cursor_renderer::CursorSettings;
use renderer::progress_bar::ProgressBarSettings;
use time::OffsetDateTime;
use time::macros::format_description;
use version::BUILD_VERSION;
use window::Application;
use window::EventPayload;
use window::WindowSettings;
use window::create_event_loop;
use window::determine_grid_size;
use window::determine_window_size;
use winit::error::EventLoopError;
use winit::event_loop::EventLoopProxy;

use crate::errors::StartupErrorOutput;
use crate::errors::report_startup_error;
#[cfg(target_os = "macos")]
use crate::frame::Frame;
use crate::settings::Config;
use crate::settings::Settings;
use crate::settings::load_last_window_settings;
#[cfg(target_os = "macos")]
use crate::utils::resolved_cwd;

/// Print a message to Android logcat so startup failures can be debugged from
/// Termux via `logcat` (app-private log files are not readable from there).
#[cfg(target_os = "android")]
pub fn android_log(message: &str) {
    use std::ffi::CString;
    use std::os::raw::{c_char, c_int};

    unsafe extern "C" {
        fn __android_log_print(prio: c_int, tag: *const c_char, fmt: *const c_char, ...) -> c_int;
    }

    const ANDROID_LOG_ERROR: c_int = 6;
    if let (Ok(tag), Ok(fmt), Ok(msg)) = (
        CString::new("Neovide"),
        CString::new("%s"),
        CString::new(message),
    ) {
        unsafe {
            __android_log_print(ANDROID_LOG_ERROR, tag.as_ptr(), fmt.as_ptr(), msg.as_ptr());
        }
    }

    // Mirror diagnostics to app-specific external storage so they can be read
    // from Termux without broad storage permission. Also keep the legacy
    // public log for devices where storage access has already been granted.
    use std::io::Write;
    if let Ok(path) = std::env::var("NEOVIDE_BACKTRACES")
        && let Ok(mut file) = OpenOptions::new().create(true).append(true).open(path)
    {
        let _ = writeln!(file, "{message}");
    }
    if let Ok(mut file) = OpenOptions::new().create(true).append(true).open(
        "/sdcard/Download/neovide-debug.log",
    ) {
        let _ = writeln!(file, "{message}");
    }
}

const DEFAULT_BACKTRACES_FILE: &str = "neovide_backtraces.log";
const BACKTRACES_FILE_ENV_VAR: &str = "NEOVIDE_BACKTRACES";
const REQUEST_MESSAGE: &str = "This is a bug and we would love for it to be reported to https://github.com/neovide/neovide/issues";
#[cfg(not(target_os = "windows"))]
const FORKED_FROM_TTY_ENV_VAR: &str = "NEOVIDE_FORKED_FROM_TTY";

fn main() -> ExitCode {
    app_main()
}

/// Android NativeActivity entry point. Winit needs the `AndroidApp` handed to
/// `android_main()` to be attached to the event loop builder.
#[cfg(target_os = "android")]
#[unsafe(no_mangle)]
pub extern "C" fn android_main(app: winit::platform::android::activity::AndroidApp) {
    android_log("android: android_main entered");
    bootstrap_android(&app);
    window::set_android_app(app);
    if let Err(error) = crate::android_window::register_keyboard_helper() {
        crate::android_log(&format!(
            "android: keyboard helper registration failed: {error}"
        ));
    }
    let code = app_main();
    android_log(&format!("android: app_main exited: {code:?}"));
}

/// Always use a Neovim instance started from Termux. Its socket cannot live in
/// Termux's private home (this app has a different UID), but a TCP address on
/// localhost works and gives Neovide the real Termux PATH, HOME and tools.
/// There is deliberately no bundled-nvim fallback on Android.
#[cfg(target_os = "android")]
fn configure_termux_nvim_server(app: &winit::platform::android::activity::AndroidApp) {
    use std::net::SocketAddr;
    use std::thread;
    use std::time::Duration;

    fn reachable(address: &str) -> bool {
        crate::android_server::termux_server_ready(address)
    }

    fn use_server(address: &str, source: &str) {
        unsafe {
            std::env::set_var("NEOVIDE_SERVER", address);
        }
        android_log(&format!(
            "bootstrap: attaching to Termux nvim at {address} ({source})"
        ));
    }

    let default: SocketAddr = ([127, 0, 0, 1], 7777).into();
    let default_address = default.to_string();
    let candidates = [
        std::path::PathBuf::from("/data/data/com.termux/files/home/neovide/server.txt"),
        std::path::PathBuf::from("/sdcard/Download/neovide-server.txt"),
    ];

    let file_address = || -> Option<String> {
        for path in &candidates {
            let Ok(text) = std::fs::read_to_string(&path) else {
                continue;
            };
            let address = text.trim().to_string();
            if !address.is_empty() && reachable(&address) {
                android_log(&format!(
                    "bootstrap: found Termux nvim address from {}",
                    path.display()
                ));
                return Some(address);
            }
        }
        None
    };

    if reachable(&default_address) {
        use_server(&default_address, "default port");
        return;
    }
    if let Some(address) = file_address() {
        use_server(&address, "server file");
        return;
    }

    // The server may have been killed while Neovide was force-closed. Wake it
    // through Termux's RUN_COMMAND service before waiting, instead of only
    // waiting for something else to start it.
    let wake_result = crate::android_server::wake_termux_server(app);
    let wake_available = wake_result.is_ok();
    match &wake_result {
        Ok(()) => android_log("bootstrap: asked Termux to start the nvim server"),
        Err(message) => android_log(&format!("bootstrap: Termux wake failed: {message}")),
    }

    // If RUN_COMMAND is not permitted, open Termux's own Activity once. Its
    // interactive shell autostarts the supervised server from .bashrc. With
    // RUN_COMMAND granted, never steal the foreground: the wake is background
    // and silent, which matches the tablet's startup behavior.
    let mut termux_launched = false;
    if !wake_available {
        match crate::android_server::launch_termux_activity(app) {
            Ok(()) => {
                termux_launched = true;
                android_log("bootstrap: launched Termux Activity to start the server");
            }
            Err(message) => {
                android_log(&format!("bootstrap: Termux Activity launch failed: {message}"));
            }
        }
    }

    // Cold start should be fast now that the installer installs dependencies
    // once. Keep a bounded probe for slow devices, but never show a toast: all
    // diagnostics stay in logcat/server log so the UI stays silent.
    android_log(&format!(
        "bootstrap: waiting up to 30s for Termux nvim at {default_address}"
    ));
    for attempt in 0..120 {
        thread::sleep(Duration::from_millis(250));
        if reachable(&default_address) || file_address().is_some() {
            // Termux took the foreground to start nvim; return to DemilVim.
            if termux_launched {
                crate::android_server::bring_activity_to_front(app);
                android_log("bootstrap: brought DemilVim back to the foreground");
            }
            if reachable(&default_address) {
                use_server(&default_address, "default port after wake");
            } else if let Some(address) = file_address() {
                use_server(&address, "server file after wake");
            }
            return;
        }
        if wake_available && attempt > 0 && attempt % 20 == 0 {
            match crate::android_server::wake_termux_server(app) {
                Ok(()) => android_log("bootstrap: retried Termux nvim wake"),
                Err(message) => {
                    android_log(&format!("bootstrap: Termux wake retry failed: {message}"))
                }
            }
        }
    }

    android_log(&format!(
        "bootstrap: Termux nvim did not start within 30s at {default_address}"
    ));
    if let Err(message) = &wake_result {
        android_log(&format!("bootstrap: wake timed out: {message}"));
    }

    // Never fall back to the app-private bundled nvim on Android. Close quietly
    // instead of connecting to a dead address and crashing on launch.
    android_log("bootstrap: giving up; closing without bundled nvim fallback");
    thread::sleep(Duration::from_millis(500));
    std::process::exit(0);
}

/// Extract the bundled Neovim runtime from APK assets into the app's private
/// files directory on first launch. Android forbids exec from the APK itself,
/// so the nvim ELF and its libraries must live on a real filesystem.
#[cfg(target_os = "android")]
fn bootstrap_android(app: &winit::platform::android::activity::AndroidApp) {
    use std::ffi::CString;
    use std::io::Read;
    use std::os::unix::fs::PermissionsExt;

    const NVIM_FILES: &[&str] = &[
        "nvim",
        "nvim-wrapper",
        "libandroid-spawn.so",
        "libandroid-support.so",
        "libc++_shared.so",
        "libiconv.so",
        "liblpeg-5.1.so",
        "libluajit-5.1.so",
        "libluajit.so",
        "libluv.so",
        "libtree-sitter.so",
        "libunibilium.so",
        "libutf8proc.so.3",
        "libuv.so",
    ];

    let home = app
        .internal_data_path()
        .expect("Android internal data path unavailable");
    let config_home = home.join(".config");
    let data_home = home.join(".local/share");
    let runtime = home.join("share/nvim/runtime");
    let fonts = home.join("fonts");
    let python_root = home.join("python");

    // Match Termux's XDG layout so the bundled LazyVim config is picked up as-is.
    unsafe {
        std::env::set_var("HOME", &home);
        std::env::set_var("XDG_CONFIG_HOME", &config_home);
        std::env::set_var("XDG_DATA_HOME", &data_home);
        std::env::set_var("VIMRUNTIME", &runtime);
        std::env::set_var("NEOVIDE_FONT_REGULAR", fonts.join("JetBrainsMonoNerdFont-Regular.ttf"));
        std::env::set_var("NEOVIDE_FONT_BOLD", fonts.join("JetBrainsMonoNerdFont-Bold.ttf"));
        std::env::set_var("NEOVIDE_FONT_ITALIC", fonts.join("JetBrainsMonoNerdFont-Italic.ttf"));
        std::env::set_var(
            "NEOVIDE_FONT_BOLD_ITALIC",
            fonts.join("JetBrainsMonoNerdFont-BoldItalic.ttf"),
        );

        // Neovide's terminal and :! commands inherit this environment. Point
        // them at the bundled Python so "python3" works without Termux paths.
        let old_path = std::env::var("PATH").unwrap_or_default();
        std::env::set_var(
            "PATH",
            format!("{}:{}", python_root.join("bin").display(), old_path),
        );
        let old_ld = std::env::var("LD_LIBRARY_PATH").unwrap_or_default();
        std::env::set_var(
            "LD_LIBRARY_PATH",
            format!(
                "{}:{}:{}",
                python_root.join("lib").display(),
                home.join("nvim").display(),
                old_ld
            ),
        );
        std::env::set_var("PYTHONHOME", &python_root);
        std::env::set_var("PYTHONPATH", python_root.join("lib/python3.14"));
    }

    // If Termux is running an nvim server, use it. That keeps the real Termux
    // HOME/PATH and tools such as clang available inside Neovide.
    configure_termux_nvim_server(app);

    // App-specific external storage needs no permission and is readable from
    // Termux, which makes first-run debugging possible without root.
    if let Some(external) = app.external_data_path() {
        if std::fs::create_dir_all(&external).is_ok() {
            let _ = std::env::set_current_dir(&external);
            unsafe {
                std::env::set_var(
                    "NEOVIDE_BACKTRACES",
                    external.join("neovide_backtraces.log"),
                );
            }
            android_log(&format!("bootstrap: external data dir={}", external.display()));
        }
    }

    android_log(&format!("bootstrap: HOME={home:?}, config={config_home:?}"));

    let nvim_dir = home.join("nvim");
    let assets = app.asset_manager();
    if !nvim_dir.join("nvim").exists() {
        let _ = std::fs::create_dir_all(&nvim_dir);
        for name in NVIM_FILES {
            let path = CString::new(format!("nvim/{name}")).unwrap();
            let mut asset = assets
                .open(&path)
                .unwrap_or_else(|| panic!("Missing APK asset: nvim/{name}"));
            let mut data = Vec::new();
            asset.read_to_end(&mut data).expect("Failed to read APK asset");
            std::fs::write(nvim_dir.join(name), data)
                .unwrap_or_else(|e| panic!("Failed to write {name}: {e}"));
        }
        for name in ["nvim", "nvim-wrapper"] {
            let mut perms = std::fs::metadata(nvim_dir.join(name)).unwrap().permissions();
            perms.set_mode(0o755);
            std::fs::set_permissions(nvim_dir.join(name), perms).unwrap();
        }
        android_log("bootstrap: extracted nvim binaries");
    }

    // Refresh the complete LazyVim bundle when any plugin is missing. Older
    // builds only checked lazy.nvim itself, so a partial extraction left core
    // GUI plugins absent and lazy.nvim tried to git clone them on every start.
    let mut manifest_asset = assets
        .open(&CString::new("manifest.txt").unwrap())
        .expect("Missing APK asset: manifest.txt");
    let mut manifest = String::new();
    manifest_asset.read_to_string(&mut manifest).expect("Failed to read manifest.txt");

    // Fingerprint the shipped manifest so an app update re-extracts new or
    // changed files. A fixed marker name (the old `.neovide-bundle-v40`) made
    // upgraded APKs keep a stale config forever, hiding new Lua modules.
    let mut manifest_hasher = std::collections::hash_map::DefaultHasher::new();
    manifest.hash(&mut manifest_hasher);
    let marker = home.join(format!(".neovide-bundle-{:016x}", manifest_hasher.finish()));

    let mut lazy_plugins = std::collections::BTreeSet::new();
    for line in manifest.lines() {
        if let Some(rest) = line.strip_prefix("data/nvim/lazy/")
            && let Some(name) = rest.split('/').next()
        {
            lazy_plugins.insert(name.to_string());
        }
    }
    let missing_lazy: Vec<String> = lazy_plugins
        .iter()
        .filter(|name| !data_home.join("nvim/lazy").join(name).is_dir())
        .cloned()
        .collect();

    let config_ok = config_home.join("nvim/init.lua").exists();
    let data_ok = data_home.join("nvim/lazy/lazy.nvim/lua/lazy/init.lua").exists();
    let runtime_ok = runtime.join("syntax/syntax.vim").exists();
    let font_ok = fonts.join("JetBrainsMonoNerdFont-Regular.ttf").exists();
    let python_ok = python_root.join("bin/python3").exists()
        && python_root.join("lib/python3.14/os.py").exists();
    if !marker.exists()
        || !config_ok
        || !data_ok
        || !runtime_ok
        || !font_ok
        || !python_ok
        || !missing_lazy.is_empty()
    {
        if !missing_lazy.is_empty() {
            android_log(&format!("bootstrap: missing plugins: {missing_lazy:?}"));
        }
        // Remove stale trees so a newer bundle can never leave old files behind.
        for stale in [
            &config_home.join("nvim"),
            &data_home.join("nvim/lazy"),
            &data_home.join("nvim/site"),
            &runtime,
            &fonts,
            &python_root,
        ] {
            let _ = std::fs::remove_dir_all(stale);
        }

        let mut counts = [0usize; 5];
        for line in manifest.lines() {
            let (root, relative, index) = if let Some(rest) = line.strip_prefix("config/") {
                (&config_home, rest, 0)
            } else if let Some(rest) = line.strip_prefix("data/") {
                (&data_home, rest, 1)
            } else if let Some(rest) = line.strip_prefix("runtime/") {
                (&runtime, rest, 2)
            } else if let Some(rest) = line.strip_prefix("fonts/") {
                (&fonts, rest, 3)
            } else if let Some(rest) = line.strip_prefix("python/") {
                (&python_root, rest, 4)
            } else {
                continue;
            };
            let destination = root.join(relative);
            if let Some(parent) = destination.parent() {
                let _ = std::fs::create_dir_all(parent);
            }
            let mut asset = assets
                .open(&CString::new(line).unwrap())
                .unwrap_or_else(|| panic!("Missing APK asset: {line}"));
            let mut data = Vec::new();
            asset.read_to_end(&mut data).unwrap();
            if std::fs::write(&destination, data).is_ok() {
                counts[index] += 1;
            }
        }
        for name in ["python3", "python3.14", "python"] {
            let binary = python_root.join("bin").join(name);
            if let Ok(metadata) = std::fs::metadata(&binary) {
                let mut perms = metadata.permissions();
                perms.set_mode(0o755);
                let _ = std::fs::set_permissions(&binary, perms);
            }
        }
        let _ = std::fs::write(&marker, b"ok");
        android_log(&format!(
            "bootstrap: extracted config={} data={} runtime={} fonts={} python={} plugins={}",
            counts[0],
            counts[1],
            counts[2],
            counts[3],
            counts[4],
            lazy_plugins.len()
        ));
    } else {
        android_log(&format!(
            "bootstrap: reusing bundled LazyVim ({} plugins), Python ok",
            lazy_plugins.len()
        ));
    }
    android_log(&format!(
        "bootstrap: config_ok={} data_ok={} runtime_ok={} font_ok={} python_ok={} plugins={}",
        config_ok,
        data_ok,
        runtime_ok,
        font_ok,
        python_ok,
        lazy_plugins.len()
    ));

    // One-shot probe: show exactly where Neovim looks for its config and any
    // startup errors from the bundled LazyVim setup.
    let mut probe = std::process::Command::new(nvim_dir.join("nvim"));
    probe
        .arg("--headless")
        .arg("-c")
        .arg("lua print('CONFIG='..vim.fn.stdpath('config'))")
        .arg("-c")
        .arg("lua print('DATA='..vim.fn.stdpath('data'))")
        .arg("-c")
        .arg("lua print('RUNTIME='..vim.env.VIMRUNTIME)")
        .arg("-c")
        .arg("lua print('PYTHON='..vim.fn.exepath('python3'))")
        .arg("-c")
        .arg("qa!")
        .env(
            "LD_LIBRARY_PATH",
            format!("{}:{}", nvim_dir.display(), python_root.join("lib").display()),
        )
        .env("LD_PRELOAD", nvim_dir.join("libluajit.so"));
    match probe.output() {
        Ok(out) => android_log(&format!(
            "probe: status={:?} stdout={:?} stderr={:?}",
            out.status.code(),
            String::from_utf8_lossy(&out.stdout),
            String::from_utf8_lossy(&out.stderr)
        )),
        Err(error) => android_log(&format!("probe: ERROR {error:?}")),
    }
}

fn app_main() -> ExitCode {
    set_hook(Box::new(|panic_info| {
        let backtrace = Backtrace::new();

        let stderr_msg = generate_stderr_log_message(panic_info, &backtrace);
        eprintln!("{stderr_msg}");
        #[cfg(target_os = "android")]
        crate::android_log(&format!("android: panic: {stderr_msg}"));

        log_panic_to_file(panic_info, &backtrace, &None);
    }));

    #[cfg(target_os = "windows")]
    {
        window::platform::configure_process_dpi();
    }

    // This variable is set by the AppImage runtime and causes problems for child processes
    #[cfg(target_os = "linux")]
    unsafe {
        env::remove_var("ARGV0")
    };

    #[cfg(target_os = "android")]
    android_log("app_main: start");

    let settings = Arc::new(Settings::new());
    let config = Config::init();
    if let Err(err) = preflight(&settings) {
        #[cfg(target_os = "android")]
        android_log(&format!("app_main: preflight failed: {err:?}"));
        return report_startup_error(err, StartupErrorOutput::Stderr);
    }

    #[cfg(not(test))]
    init_logger(&settings);

    let event_loop = create_event_loop();
    let clipboard = clipboard::Clipboard::new(&event_loop);
    let clipboard_handle = clipboard::ClipboardHandle::new(&clipboard);
    let setup_proxy = event_loop.create_proxy();
    if let Err(err) = setup(setup_proxy, settings.clone(), &config) {
        #[cfg(target_os = "android")]
        android_log(&format!("app_main: setup failed: {err:?}"));
        return handle_startup_errors(err, event_loop, settings.clone(), clipboard);
    }
    #[cfg(target_os = "android")]
    android_log("app_main: setup complete");

    // Set BgColor by default when using a transparent frame, so the titlebar text gets correct
    // color.
    #[cfg(target_os = "macos")]
    if settings.get::<CmdLineSettings>().frame == Frame::Transparent {
        let mut window_settings = settings.get::<WindowSettings>();
        window_settings.theme = window::ThemeSettings::BgColor;
        settings.set(&window_settings);
    }

    let window_settings = load_last_window_settings().ok();
    let window_size = determine_window_size(window_settings.as_ref(), &settings);
    let grid_size = determine_grid_size(&window_size, window_settings);

    let mut application = Application::new(
        window_size,
        grid_size,
        config.font,
        event_loop.create_proxy(),
        settings.clone(),
        clipboard,
        clipboard_handle,
    );

    // IPC connections are intentionally short-lived: the supervisor closes idle
    // clients, and each future control operation should authenticate afresh.
    #[cfg(target_os = "android")]
    {
        use ipc::secure::{DEFAULT_TOKEN_PATH, SecureClient};
        match SecureClient::connect(std::path::Path::new(DEFAULT_TOKEN_PATH)) {
            Ok(mut client) => {
                match client.call("health", serde_json::json!({})) {
                    Ok(health) => {
                        android_log(&format!(
                            "android: authenticated IPC connected: {}",
                            health.get("state").and_then(|value| value.as_str()).unwrap_or("unknown")
                        ));
                    }
                    Err(error) => {
                        android_log(&format!("android: authenticated IPC health failed: {error:#}"));
                    }
                }
            }
            Err(error) => {
                android_log(&format!("android: authenticated IPC unavailable: {error:#}"));
            }
        }
    }

    #[cfg(target_os = "macos")]
    let _handoff_listener = match ipc::handoff::start_listener(event_loop.create_proxy()) {
        Ok(listener) => Some(listener),
        Err(error) => {
            log::warn!("failed to start handoff listener: {error:#}");
            None
        }
    };

    #[cfg(target_os = "android")]
    android_log("app_main: running event loop");

    let result = application.run(event_loop);
    #[cfg(target_os = "android")]
    match &result {
        Ok(_) => android_log("app_main: event loop exited normally"),
        Err(error) => android_log(&format!("app_main: event loop error: {error:?}")),
    }
    match result {
        Ok(_) => application.runtime_tracker.exit_code(),
        Err(EventLoopError::ExitFailure(code)) => ExitCode::from(code as u8),
        _ => ExitCode::FAILURE,
    }
}

fn preflight(settings: &Settings) -> Result<()> {
    // will exit if -h or -v
    cmd_line::handle_command_line_arguments(args().collect(), settings)?;

    {
        let cmdline_settings = settings.get::<CmdLineSettings>();
        if let Some(status) = cmd_line::maybe_passthrough_to_neovim(&cmdline_settings)? {
            std::process::exit(cmd_line::exit_status_code(status));
        }
    }

    #[cfg(target_os = "macos")]
    match maybe_handoff(settings) {
        HandoffOutcome::Continue => {}
        HandoffOutcome::Exit => std::process::exit(0),
        HandoffOutcome::Error(error) => return Err(anyhow::anyhow!(error)),
    }

    #[cfg(all(not(target_os = "windows"), not(target_os = "android")))]
    maybe_disown(settings);

    startup_profiler();

    trace!("Neovide version: {}", BUILD_VERSION);

    Ok(())
}

fn setup(
    proxy: EventLoopProxy<EventPayload>,
    settings: Arc<Settings>,
    config: &Config,
) -> Result<()> {
    //  --------------
    // | Architecture |
    //  --------------
    //
    // BRIDGE:
    //   The bridge is responsible for the connection to the neovim process itself. It is in charge
    //   of starting and communicating to and from the process. The bridge is async and has a
    //   couple of sub components:
    //
    //     NEOVIM HANDLER:
    //       This component handles events from neovim sent specifically to the gui. This includes
    //       redraw events responsible for updating the gui state, and custom neovide specific
    //       events which are registered on startup and handle syncing of settings or features from
    //       the neovim process.
    //
    //     UI COMMAND HANDLER:
    //       This component handles communication from other components to the neovim process. The
    //       commands are split into Serial and Parallel commands. Serial commands must be
    //       processed in order while parallel commands can be processed in any order and in
    //       parallel. `send_ui` is used to send those commands from the window code.
    //
    // EDITOR:
    //   The editor is responsible for processing and transforming redraw events into something
    //   more readily renderable. Ligature support and multi window management requires some
    //   significant preprocessing of the redraw events in order to capture what exactly should get
    //   drawn where. Further this step takes a bit of processing power to accomplish, so it is done
    //   on it's own thread. Ideally heavily computationally expensive tasks should be done in the
    //   editor.
    //
    // RENDERER:
    //   The renderer is responsible for drawing the editor's output to the screen. It uses skia
    //   for drawing and is responsible for maintaining the various draw surfaces which are stored
    //   to prevent unnecessary redraws.
    //
    // WINDOW:
    //   The window is responsible for rendering and gathering input events from the user. This
    //   inncludes taking the draw commands from the editor and turning them into pixels on the
    //   screen. The ui commands are then forwarded back to the BRIDGE to convert them into
    //   commands for neovim to handle properly.
    //
    //  ------------------
    // | Other Components |
    //  ------------------
    //
    // Neovide also includes some other systems which are globally available via lazy static
    // instantiations or passed between components.
    //
    // Settings:
    //   The settings system is live updated from global variables in neovim with the prefix
    //   "neovide". They allow us to configure and manage the functionality of neovide from neovim
    //   init scripts and variables.
    //
    // RunningTracker:
    //   The running tracker responds to quit requests, allowing other systems to trigger a process
    //   exit.
    //
    //  ------------------
    // | Communication flow |
    //  ------------------
    //
    // The bridge reads from Neovim, and sends `RedrawEvent` to the editor. Some events are also
    // sent directly to the window event loop using `WindowCommand`. Finally changed settings are
    // parsed, which are sent as a window event through `SettingChanged`.
    //
    // The editor reads `RedrawEvent` and sends `DrawCommand` to the Window.
    //
    // The Window event loop sends UICommand to the bridge, which forwards them to Neovim. It also
    // reads `DrawCommand`, `SettingChanged`, and `WindowCommand` from the other components.

    settings.register::<WindowSettings>();
    settings.register::<RendererSettings>();
    settings.register::<CursorSettings>();
    settings.register::<ProgressBarSettings>();

    Config::watch_config_file(config.clone(), proxy.clone());

    set_hook(Box::new({
        let path = config.backtraces_path.clone();
        move |panic_info: &PanicHookInfo<'_>| {
            let backtrace = Backtrace::new();

            let stderr_msg = generate_stderr_log_message(panic_info, &backtrace);
            eprintln!("{stderr_msg}");
            #[cfg(target_os = "android")]
            crate::android_log(&format!("android: panic: {stderr_msg}"));

            log_panic_to_file(panic_info, &backtrace, &path);
        }
    }));

    Ok(())
}

#[cfg(target_os = "macos")]
enum HandoffOutcome {
    Continue,
    Exit,
    Error(String),
}

#[cfg(target_os = "macos")]
fn maybe_handoff(settings: &Settings) -> HandoffOutcome {
    let cmdline_settings = settings.get::<CmdLineSettings>();
    if !cmdline_settings.reuse_instance
        || cmdline_settings.server.is_some()
        || (cmdline_settings.files_to_open.is_empty() && !cmdline_settings.new_window)
    {
        return HandoffOutcome::Continue;
    }

    let CmdLineSettings { files_to_open, tabs, new_window, neovim_bin, neovim_args, .. } =
        cmdline_settings;

    let request = ipc::handoff::HandoffRequest {
        version: BUILD_VERSION.to_owned(),
        files_to_open,
        cwd: resolved_cwd(cmd_line::argv_chdir().as_deref()),
        caller_cwd: resolved_cwd(None),
        tabs,
        new_window,
        neovim_bin,
        neovim_args: (!neovim_args.is_empty()).then_some(neovim_args),
    };

    match ipc::handoff::try_handoff(&request) {
        ipc::handoff::HandoffResult::Accepted => HandoffOutcome::Exit,
        ipc::handoff::HandoffResult::NoListener => HandoffOutcome::Continue,
        ipc::handoff::HandoffResult::Rejected(error) => {
            HandoffOutcome::Error(format!("reuse-instance request was rejected: {error}"))
        }
        ipc::handoff::HandoffResult::Failed(error) => {
            HandoffOutcome::Error(format!("reuse-instance request failed: {error}"))
        }
    }
}

#[cfg(not(test))]
pub fn init_logger(settings: &Settings) {
    let cmdline_settings = settings.get::<CmdLineSettings>();

    let log_to_file = cmdline_settings.log_to_file || cfg!(target_os = "android");
    let logger = if log_to_file {
        Logger::try_with_env_or_str("neovide")
            .expect("Could not init logger")
            .log_to_file(FileSpec::default())
            .rotate(Criterion::Size(10_000_000), Naming::Timestamps, Cleanup::KeepLogFiles(1))
            .duplicate_to_stderr(Duplicate::Error)
    } else {
        Logger::try_with_env_or_str("neovide = error").expect("Could not init logger")
    };

    logger.start().expect("Could not start logger");
}

#[cfg(not(target_os = "windows"))]
fn maybe_disown(settings: &Settings) {
    use std::process;

    let cmdline_settings = settings.get::<CmdLineSettings>();

    // Never fork unless a tty is attached
    if !cmdline_settings.fork || !utils::is_tty() {
        return;
    }

    match fork::daemon(true, false) {
        Ok(fork::Fork::Parent(_)) => process::exit(0),
        Ok(fork::Fork::Child) => {
            if let Ok(current_exe) = env::current_exe() {
                let mut command = process::Command::new(current_exe);
                command
                    .stdin(process::Stdio::null())
                    .stdout(process::Stdio::null())
                    .stderr(process::Stdio::null())
                    .args(env::args().skip(1));
                command.env(FORKED_FROM_TTY_ENV_VAR, "1");
                assert!(command.spawn().is_ok());
                process::exit(0);
            } else {
                eprintln!(
                    "error in disowning process, cannot obtain the respawn context, exiting..."
                );
                process::exit(1);
            }
        }
        Err(_) => eprintln!("error in disowning process, continuing without disowning..."),
    };
}

fn generate_stderr_log_message(panic_info: &PanicHookInfo, backtrace: &Backtrace) -> String {
    if cfg!(debug_assertions) {
        let print_backtrace = match env::var("RUST_BACKTRACE") {
            Ok(x) => x == "full" || x == "1",
            Err(_) => false,
        };

        let backtrace_msg = match print_backtrace {
            true => format!("{backtrace:?}"),
            false => {
                "note: run with `RUST_BACKTRACE=1` environment variable to display a backtrace"
                    .to_owned()
            }
        };

        let panic_msg = generate_panic_message(panic_info);

        format!("{panic_msg}\n{REQUEST_MESSAGE}\n{backtrace_msg}")
    } else {
        let panic_msg = generate_panic_message(panic_info);
        format!("{panic_msg}\n{REQUEST_MESSAGE}")
    }
}

fn log_panic_to_file(panic_info: &PanicHookInfo, backtrace: &Backtrace, path: &Option<PathBuf>) {
    let log_msg = generate_panic_log_message(panic_info, backtrace);

    let file_path = match path {
        Some(v) => v,
        None => &match env::var(BACKTRACES_FILE_ENV_VAR) {
            Ok(v) => PathBuf::from(v),
            Err(_) => settings::neovide_std_datapath().join(DEFAULT_BACKTRACES_FILE),
        },
    };

    if let Some(parent) = file_path.parent() {
        create_dir_all(parent).ok();
    }

    let mut file = match OpenOptions::new()
        .append(true)
        .open(file_path)
        .or_else(|_| File::create(file_path))
    {
        Ok(x) => x,
        Err(e) => {
            eprintln!("Could not create backtraces file. ({e})");
            return;
        }
    };

    match file.write_all(log_msg.as_bytes()) {
        Ok(()) => eprintln!("\nBacktrace saved to {file_path:?}!"),
        Err(e) => eprintln!("Failed writing panic to {file_path:?}: {e}"),
    }
}

fn generate_panic_log_message(panic_info: &PanicHookInfo, backtrace: &Backtrace) -> String {
    let system_time: OffsetDateTime = SystemTime::now().into();

    let timestamp = system_time
        .format(format_description!("[year]-[month]-[day] [hour]:[minute]:[second]"))
        .expect("Failed to parse current time");

    let partial_panic_msg = generate_panic_message(panic_info);
    let full_panic_msg = format!("{timestamp} - {partial_panic_msg}");

    format!("{full_panic_msg}\n{backtrace:?}\n")
}

fn generate_panic_message(panic_info: &PanicHookInfo) -> String {
    // As per the documentation for `.location()`(https://doc.rust-lang.org/std/panic/struct.PanicInfo.html#method.location)
    // the call to location cannot currently return `None`, so we unwrap.
    let location_info = panic_info.location().unwrap();
    let file = location_info.file();
    let line = location_info.line();
    let column = location_info.column();

    let raw_payload = panic_info.payload();

    let payload = match raw_payload
        .downcast_ref::<&str>()
        .map(ToOwned::to_owned)
        // Some panic messages are &str, some are String, try both to see which it is
        .or_else(|| raw_payload.downcast_ref().map(String::as_str))
    {
        Some(msg) => msg.to_owned(),
        None => return "Could not parse panic payload to a string. This is a bug.".to_owned(),
    };

    format!(
        "Neovide panicked with the message '{payload}'. (File: {file}; Line: {line}, Column: {column})"
    )
}
