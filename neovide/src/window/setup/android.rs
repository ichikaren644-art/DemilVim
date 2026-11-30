use winit::dpi::PhysicalPosition;
use winit::event_loop::ActiveEventLoop;
use winit::window::Icon;
use winit::window::WindowAttributes;

use crate::cmd_line::CmdLineSettings;

/// Android has no window decorations, cursor icon or persisted window
/// position, so keep the default attributes untouched.
pub fn create_window_attributes(
    _event_loop: &ActiveEventLoop,
    window_attributes: WindowAttributes,
    _cmd_line_settings: &CmdLineSettings,
    _icon: Icon,
    _previous_position: Option<PhysicalPosition<i32>>,
) -> WindowAttributes {
    window_attributes
}
