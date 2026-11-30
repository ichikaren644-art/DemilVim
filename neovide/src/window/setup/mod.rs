use std::fs::File;
use std::io::Read;

use glamour::Size2;
use image::GenericImageView;
use image::Pixel;
use image::load_from_memory;
use winit::dpi::PhysicalSize;
use winit::dpi::Size;
use winit::event_loop::ActiveEventLoop;
#[cfg(target_os = "android")]
use winit::event_loop::EventLoopProxy;
use winit::event_loop::EventLoop;
use winit::window::Cursor;
use winit::window::Icon;
use winit::window::Theme;
use winit::window::Window;

#[cfg(target_os = "android")]
use jni::objects::JString;
#[cfg(target_os = "android")]
use std::sync::Mutex;

#[cfg(target_os = "android")]
use super::AndroidThemeColors;
use super::EventPayload;
use crate::cmd_line::CmdLineSettings;
use crate::cmd_line::GeometryArgs;
use crate::renderer::WindowConfig;
use crate::renderer::build_window_config;
use crate::settings::PersistentWindowSettings;
use crate::settings::Settings;
use crate::settings::clamped_grid_size;
use crate::settings::load_last_window_settings;
use crate::units::Grid;
use crate::units::GridSize;
use crate::utils::expand_tilde;

#[cfg_attr(target_os = "macos", path = "macos.rs")]
#[cfg_attr(target_os = "linux", path = "linux.rs")]
#[cfg_attr(target_os = "windows", path = "windows.rs")]
#[cfg_attr(target_os = "android", path = "android.rs")]
pub mod platform;

#[cfg(target_os = "android")]
static ANDROID_APP: std::sync::Mutex<
    Option<winit::platform::android::activity::AndroidApp>,
> = std::sync::Mutex::new(None);

#[cfg(target_os = "android")]
static ANDROID_EVENT_LOOP_PROXY: std::sync::OnceLock<EventLoopProxy<EventPayload>> =
    std::sync::OnceLock::new();

#[cfg(target_os = "android")]
pub fn set_android_event_loop_proxy(proxy: EventLoopProxy<EventPayload>) {
    let _ = ANDROID_EVENT_LOOP_PROXY.set(proxy);
}

/// Store the `AndroidApp` received by `android_main()` so the event loop can
/// pick it up later (Winit deliberately avoids global state for this).
#[cfg(target_os = "android")]
pub fn set_android_app(app: winit::platform::android::activity::AndroidApp) {
    *ANDROID_APP.lock().unwrap() = Some(app);
}

#[cfg(target_os = "android")]
pub fn with_android_app<T>(
    f: impl FnOnce(&winit::platform::android::activity::AndroidApp) -> T,
) -> Option<T> {
    let guard = ANDROID_APP.lock().ok()?;
    guard.as_ref().map(f)
}

/// Current Neovim theme shared with the Skia overlay and Android system bars.
#[cfg(target_os = "android")]
static ANDROID_THEME: Mutex<AndroidThemeColors> = Mutex::new(AndroidThemeColors {
    background: 0xff1e1e2e,
    foreground: 0xffcdd6f4,
    float_background: 0xff313244,
    dim: 0xff6c7086,
    accent: 0xffa6e3a1,
    accent_alt: 0xff94e2d5,
});

#[cfg(target_os = "android")]
pub fn set_android_theme(theme: AndroidThemeColors) -> bool {
    let changed = ANDROID_THEME.lock().map(|old| *old != theme).unwrap_or(false);
    if changed
        && let Ok(mut current) = ANDROID_THEME.lock()
    {
        *current = theme;
    }
    changed
}

#[cfg(target_os = "android")]
pub fn android_theme() -> AndroidThemeColors {
    ANDROID_THEME.lock().map(|theme| *theme).unwrap_or_default()
}

/// Visibility of Neovide's own, Skia-drawn keyboard. No Android IME, EditText
/// or JNI is involved, so the keyboard works even when no soft keyboard is
/// installed and cannot crash through the input bridge.
#[cfg(target_os = "android")]
static ANDROID_IME_VISIBLE: std::sync::atomic::AtomicBool =
    std::sync::atomic::AtomicBool::new(true);

/// A real KeyEvent proves a physical keyboard exists. Android configuration
/// changes then track add/remove so the Skia keyboard can be restored on
/// removal without waiting for another key press.
#[cfg(target_os = "android")]
static ANDROID_HARDWARE_KEYBOARD: std::sync::atomic::AtomicBool =
    std::sync::atomic::AtomicBool::new(false);

#[cfg(target_os = "android")]
static ANDROID_HARDWARE_KEYBOARD_SEEN: std::sync::atomic::AtomicBool =
    std::sync::atomic::AtomicBool::new(false);

/// The KEY button can deliberately keep the on-screen keyboard visible while a
/// physical keyboard remains attached. This override is cleared on removal.
#[cfg(target_os = "android")]
static ANDROID_HARDWARE_KEYBOARD_MANUAL: std::sync::atomic::AtomicBool =
    std::sync::atomic::AtomicBool::new(false);

#[cfg(target_os = "android")]
pub fn android_hardware_keyboard_used() -> bool {
    ANDROID_HARDWARE_KEYBOARD.load(std::sync::atomic::Ordering::Relaxed)
}

#[cfg(target_os = "android")]
pub fn note_android_hardware_keyboard() {
    ANDROID_HARDWARE_KEYBOARD_SEEN.store(true, std::sync::atomic::Ordering::Relaxed);
    ANDROID_HARDWARE_KEYBOARD_MANUAL.store(false, std::sync::atomic::Ordering::Relaxed);
    ANDROID_HARDWARE_KEYBOARD.store(true, std::sync::atomic::Ordering::Relaxed);
}

/// Called by the KEY button: the user explicitly wants the Skia keyboard even
/// if a hardware keyboard is still attached.
#[cfg(target_os = "android")]
pub fn clear_android_hardware_keyboard() {
    ANDROID_HARDWARE_KEYBOARD_MANUAL.store(true, std::sync::atomic::Ordering::Relaxed);
    ANDROID_HARDWARE_KEYBOARD.store(false, std::sync::atomic::Ordering::Relaxed);
}

#[cfg(target_os = "android")]
fn show_android_ime_for_hardware_removal() {
    ANDROID_IME_VISIBLE.store(true, std::sync::atomic::Ordering::Relaxed);
    crate::android_log("android: keyboard shown");
}

/// Update state from a real Android `InputDevice` change, not from key events
/// or configuration flags. Called on Android's main thread through JNI.
#[cfg(target_os = "android")]
pub fn android_set_physical_keyboard_present(present: bool) {
    if present {
        if ANDROID_HARDWARE_KEYBOARD_MANUAL.load(std::sync::atomic::Ordering::Relaxed) {
            return;
        }
        ANDROID_HARDWARE_KEYBOARD_SEEN.store(true, std::sync::atomic::Ordering::Relaxed);
        if !ANDROID_HARDWARE_KEYBOARD.swap(true, std::sync::atomic::Ordering::Relaxed) {
            set_android_ime_visible(false);
            crate::android_log("android: physical keyboard connected; on-screen keyboard hidden");
        }
    } else {
        let manual = ANDROID_HARDWARE_KEYBOARD_MANUAL.swap(false, std::sync::atomic::Ordering::Relaxed);
        let active = ANDROID_HARDWARE_KEYBOARD.swap(false, std::sync::atomic::Ordering::Relaxed);
        if active || manual {
            show_android_ime_for_hardware_removal();
            crate::android_log("android: physical keyboard disconnected; on-screen keyboard restored");
        }
    }
}

/// JNI entry point for `KeyboardHelper.nativePhysicalKeyboardPresent`.
#[cfg(target_os = "android")]
#[unsafe(no_mangle)]
pub extern "C" fn Java_dev_neovide_android_KeyboardHelper_nativePhysicalKeyboardPresent(
    _env: jni::JNIEnv<'_>,
    _class: jni::objects::JClass<'_>,
    present: jni::sys::jboolean,
    count: jni::sys::jint,
) {
    let present = present != 0;
    crate::android_log(&format!(
        "android: input device update keyboards={count} present={present}"
    ));
    android_set_physical_keyboard_present(present);
}

/// Diagnostic bridge for Java input-device events. Termux cannot read the app's
/// logcat buffer, so mirror Java-side failures into the shared debug log.
#[cfg(target_os = "android")]
#[unsafe(no_mangle)]
pub extern "C" fn Java_dev_neovide_android_KeyboardHelper_nativeKeyboardDiagnostic(
    mut env: jni::JNIEnv<'_>,
    _class: jni::objects::JClass<'_>,
    message: JString<'_>,
) {
    let message = env
        .get_string(&message)
        .map(|value| String::from(value))
        .unwrap_or_else(|_| "unreadable diagnostic".to_string());
    crate::android_log(&format!("android: keyboard helper java: {message}"));
}

#[cfg(target_os = "android")]
pub fn set_android_ime_visible(visible: bool) {
    // Only the KEY button may show the keyboard. Mode changes, editor touches
    // and RPC notifications are only allowed to hide it.
    if !visible {
        ANDROID_IME_VISIBLE.store(false, std::sync::atomic::Ordering::Relaxed);
        crate::android_log("android: keyboard hidden");
    }
}

#[cfg(target_os = "android")]
pub fn android_ime_visible() -> bool {
    ANDROID_IME_VISIBLE.load(std::sync::atomic::Ordering::Relaxed)
}

/// Kept for callers that react to surface taps. The virtual keyboard is part
/// of the GL surface and never loses focus.
#[cfg(target_os = "android")]
pub fn refocus_android_keyboard() {}

/// Toggle from the on-screen button; returns the new visibility.
#[cfg(target_os = "android")]
pub fn toggle_android_ime() -> bool {
    let next = !ANDROID_IME_VISIBLE.load(std::sync::atomic::Ordering::Relaxed);
    ANDROID_IME_VISIBLE.store(next, std::sync::atomic::Ordering::Relaxed);
    crate::android_log(&format!("android: keyboard toggled to {next}"));
    next
}

#[cfg(target_os = "android")]
static ANDROID_SELECTION_VISIBLE: std::sync::atomic::AtomicBool =
    std::sync::atomic::AtomicBool::new(false);

#[cfg(target_os = "android")]
pub fn set_android_selection_visible(visible: bool) {
    ANDROID_SELECTION_VISIBLE.store(visible, std::sync::atomic::Ordering::Relaxed);
}

#[cfg(target_os = "android")]
pub fn android_selection_visible() -> bool {
    ANDROID_SELECTION_VISIBLE.load(std::sync::atomic::Ordering::Relaxed)
}

static DEFAULT_ICON: &[u8] = include_bytes!("../../../assets/neovide.ico");

const DEFAULT_WINDOW_SIZE: PhysicalSize<u32> = PhysicalSize { width: 500, height: 500 };
const MIN_PERSISTENT_WINDOW_SIZE: PhysicalSize<u32> = PhysicalSize { width: 300, height: 150 };
const MAX_PERSISTENT_WINDOW_SIZE: PhysicalSize<u32> = PhysicalSize { width: 8192, height: 8192 };

pub fn create_event_loop() -> EventLoop<EventPayload> {
    let mut builder = EventLoop::with_user_event();
    #[cfg(target_os = "macos")]
    platform::configure_event_loop(&mut builder);
    #[cfg(target_os = "android")]
    {
        use winit::platform::android::EventLoopBuilderExtAndroid;
        let app = ANDROID_APP
            .lock()
            .unwrap()
            .clone()
            .expect("android_main() was not called");
        builder.with_android_app(app);
    }
    let event_loop = builder.build().expect("Failed to create winit event loop");
    #[cfg(target_os = "macos")]
    platform::register_file_handler();
    #[allow(clippy::let_and_return)]
    event_loop
}

pub fn create_window(
    event_loop: &ActiveEventLoop,
    maximized: bool,
    title: &str,
    settings: &Settings,
    theme: Option<Theme>,
) -> WindowConfig {
    let cmd_line_settings = settings.get::<CmdLineSettings>();
    let icon = load_icon(cmd_line_settings.icon.as_ref());

    let persistent_window_settings = load_last_window_settings().ok();

    let previous_position = match persistent_window_settings {
        Some(PersistentWindowSettings::Windowed { position, .. }) => Some(position),
        _ => None,
    };

    let window_attributes = Window::default_attributes()
        .with_title(title)
        .with_cursor(Cursor::Icon(cmd_line_settings.mouse_cursor_icon.parse()))
        .with_maximized(maximized)
        .with_transparent(true)
        .with_visible(false)
        .with_theme(theme);

    let window_attributes = platform::create_window_attributes(
        event_loop,
        window_attributes,
        &cmd_line_settings,
        icon,
        previous_position,
    );

    #[allow(clippy::let_and_return)]
    let window_config = build_window_config(window_attributes, event_loop, settings);

    #[cfg(target_os = "macos")]
    platform::apply_previous_position(&window_config, previous_position);

    window_config
}

#[derive(Clone, Debug)]
pub enum WindowSize {
    Size(PhysicalSize<u32>),
    Maximized,
    Grid(GridSize<u32>),
    NeovimGrid, // The geometry is read from init.vim/lua
}

pub fn determine_window_size(
    window_settings: Option<&PersistentWindowSettings>,
    settings: &Settings,
) -> WindowSize {
    let cmd_line = settings.get::<CmdLineSettings>();

    match cmd_line.geometry {
        GeometryArgs { grid: Some(Some(dimensions)), .. } => {
            WindowSize::Grid(clamped_grid_size(&GridSize::new(
                dimensions.width.try_into().unwrap(),
                dimensions.height.try_into().unwrap(),
            )))
        }
        GeometryArgs { grid: Some(None), .. } => WindowSize::NeovimGrid,
        GeometryArgs { size: Some(dimensions), .. } => WindowSize::Size(dimensions.into()),
        GeometryArgs { maximized: true, .. } => WindowSize::Maximized,
        _ => match window_settings {
            Some(PersistentWindowSettings::Maximized { .. }) => WindowSize::Maximized,
            Some(PersistentWindowSettings::Windowed { pixel_size: Some(pixel_size), .. }) => {
                let size = Size::new(*pixel_size);
                let scale = 1.0;
                WindowSize::Size(
                    Size::clamp(
                        size,
                        MIN_PERSISTENT_WINDOW_SIZE.into(),
                        MAX_PERSISTENT_WINDOW_SIZE.into(),
                        scale,
                    )
                    .to_physical(scale),
                )
            }
            _ => WindowSize::Size(DEFAULT_WINDOW_SIZE),
        },
    }
}

pub fn determine_grid_size(
    window_size: &WindowSize,
    window_settings: Option<PersistentWindowSettings>,
) -> Option<Size2<Grid<u32>>> {
    match window_size {
        WindowSize::Grid(grid_size) => Some(*grid_size),
        // Clippy wrongly suggests to use unwrap or default here
        #[allow(clippy::manual_unwrap_or_default)]
        _ => match window_settings {
            Some(PersistentWindowSettings::Maximized { grid_size, .. }) => grid_size,
            Some(PersistentWindowSettings::Windowed { grid_size, .. }) => grid_size,
            _ => None,
        },
    }
}

pub fn load_icon(path: Option<&String>) -> Icon {
    let icon_result = path
        .and_then(|path| {
            let expanded_path = expand_tilde(path);
            let mut file = File::open(expanded_path).ok()?;
            let mut data = Vec::new();
            file.read_to_end(&mut data).ok()?;
            Some(data)
        })
        .map(|data| load_from_memory(&data));

    let icon = match icon_result {
        Some(Ok(icon)) => icon,
        _ => load_from_memory(DEFAULT_ICON).expect("Failed to parse icon data"),
    };

    let (width, height) = icon.dimensions();
    let mut rgba = Vec::with_capacity((width * height) as usize * 4);
    for (_, _, pixel) in icon.pixels() {
        rgba.extend_from_slice(&pixel.to_rgba().0);
    }
    Icon::from_rgba(rgba, width, height).expect("Failed to create icon object")
}
