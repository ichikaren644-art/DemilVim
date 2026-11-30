mod application;
mod error_window;
mod events;
mod keyboard_manager;
#[cfg(target_os = "macos")]
pub mod macos;
mod mouse_manager;
mod settings;
mod setup;
mod wrapper;

#[cfg(target_os = "android")]
pub use events::AndroidThemeColors;
pub use application::Application;
pub use application::ShouldRender;
pub use error_window::show_error_window;
pub use events::EventPayload;
pub use events::EventTarget;
#[cfg(target_os = "macos")]
pub use events::ForceClickKind;
#[cfg(target_os = "macos")]
pub use events::MacShortcutCommand;
#[allow(unused_imports)]
pub use events::Pressure;
pub use events::ProgressBarUpdate;
pub use events::RouteId;
pub use events::UserEvent;
pub use events::WindowCommand;
use keyboard_manager::KeyboardManager;
pub use mouse_manager::MessageSelectionEvent;
use mouse_manager::MouseManager;
pub use mouse_manager::OverlayEvent;
pub use settings::ThemeSettings;
pub use settings::WindowSettings;
pub use settings::WindowSettingsChanged;
pub use setup::WindowSize;
pub use setup::create_event_loop;
pub use setup::create_window;
pub use setup::determine_grid_size;
pub use setup::determine_window_size;
pub use setup::load_icon;
#[cfg(target_os = "android")]
pub use setup::set_android_app;
#[cfg(target_os = "android")]
pub use setup::set_android_ime_visible;
#[cfg(target_os = "android")]
pub use setup::toggle_android_ime;
#[cfg(target_os = "android")]
pub use setup::{
    android_hardware_keyboard_used, android_ime_visible, android_selection_visible, android_theme,
    clear_android_hardware_keyboard, note_android_hardware_keyboard, refocus_android_keyboard,
    set_android_event_loop_proxy, set_android_selection_visible, set_android_theme, with_android_app,
};
#[cfg(target_os = "windows")]
pub use setup::platform;
pub use wrapper::WinitWindowWrapper;
