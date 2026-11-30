//! Android window sizing via JNI.
//!
//! Winit's Android backend intentionally makes `Window::request_inner_size` a
//! no-op: the surface size is owned by the Activity window. To make border
//! dragging behave like a desktop resize, ask the Activity's `Window` to
//! change its layout, which triggers the normal `APP_CMD_RESIZED` -> winit
//! `WindowEvent::Resized` path.

use jni::JavaVM;
use jni::objects::{JClass, JObject, JString, JValue};

type Result<T> = std::result::Result<T, String>;

fn exception_summary(env: &mut jni::JNIEnv<'_>) -> String {
    let throwable = match env.exception_occurred() {
        Ok(throwable) => throwable,
        Err(error) => {
            let _ = env.exception_clear();
            return error.to_string();
        }
    };
    if let Err(error) = env.exception_clear() {
        return error.to_string();
    }
    match env
        .call_method(&throwable, "toString", "()Ljava/lang/String;", &[])
        .and_then(|value| value.l())
        .and_then(|value| {
            let string = JString::from(value);
            let summary = env.get_string(&string)?;
            Ok(String::from(summary))
        })
    {
        Ok(summary) => summary,
        Err(error) => error.to_string(),
    }
}

fn take_exception(env: &mut jni::JNIEnv<'_>, context: &str) -> Result<()> {
    if env.exception_check().map_err(|e| e.to_string())? {
        let summary = exception_summary(env);
        return Err(format!("Java exception during {context}: {summary}"));
    }
    Ok(())
}

/// Match Android's status/navigation bars (and their icon contrast) to the
/// active Neovim colorscheme, so the app chrome does not stay stuck on a dark
/// navy while the editor uses a light theme.
pub fn set_system_bar_colors(argb: u32) -> Result<()> {
    // Window/View methods must run on Android's main thread. The tiny Java
    // helper posts the whole update there; calling them from the render thread
    // raises CalledFromWrongThreadException.
    crate::window::with_android_app(|app| {
        let vm = unsafe { JavaVM::from_raw(app.vm_as_ptr() as *mut jni::sys::JavaVM) }
            .map_err(|e| e.to_string())?;
        let mut env = vm.attach_current_thread().map_err(|e| e.to_string())?;
        let activity = unsafe { JObject::from_raw(app.activity_as_ptr() as jni::sys::jobject) };

        // FindClass from a native render thread uses the system classloader,
        // which cannot see classes.dex. Resolve the helper through the Activity's
        // own classloader first, then hold a global ref for the static call.
        let result = (|| -> Result<()> {
            let loader = env
                .call_method(&activity, "getClassLoader", "()Ljava/lang/ClassLoader;", &[])
                .map_err(|e| e.to_string())?
                .l()
                .map_err(|e| e.to_string())?;
            let name = env
                .new_string("dev/neovide/android/ThemeHelper")
                .map_err(|e| e.to_string())?;
            let class_object = env
                .call_method(
                    &loader,
                    "loadClass",
                    "(Ljava/lang/String;)Ljava/lang/Class;",
                    &[JValue::Object(&name)],
                )
                .map_err(|e| e.to_string())?
                .l()
                .map_err(|e| e.to_string())?;
            let class = JClass::from(class_object);
            let global = env.new_global_ref(class).map_err(|e| e.to_string())?;
            env.call_static_method(
                &global,
                "apply",
                "(Landroid/app/Activity;I)V",
                &[JValue::Object(&activity), JValue::Int(argb as i32)],
            )
            .map(|_| ())
            .map_err(|e| e.to_string())
        })();

        take_exception(&mut env, "system bar color update")?;
        result
    })
    .ok_or_else(|| "AndroidApp unavailable".to_string())?
}

/// Register the Java `InputDeviceListener` that reports physical keyboard
/// connection and removal. The helper posts registration to Android's main
/// thread and calls back into the native library on that same thread.
pub fn register_keyboard_helper() -> Result<()> {
    crate::window::with_android_app(|app| {
        let vm = unsafe { JavaVM::from_raw(app.vm_as_ptr() as *mut jni::sys::JavaVM) }
            .map_err(|e| e.to_string())?;
        let mut env = vm.attach_current_thread().map_err(|e| e.to_string())?;
        let activity = unsafe { JObject::from_raw(app.activity_as_ptr() as jni::sys::jobject) };

        let result = (|| -> Result<()> {
            let loader = env
                .call_method(&activity, "getClassLoader", "()Ljava/lang/ClassLoader;", &[])
                .map_err(|e| e.to_string())?
                .l()
                .map_err(|e| e.to_string())?;
            let name = env
                .new_string("dev/neovide/android/KeyboardHelper")
                .map_err(|e| e.to_string())?;
            let class_object = env
                .call_method(
                    &loader,
                    "loadClass",
                    "(Ljava/lang/String;)Ljava/lang/Class;",
                    &[JValue::Object(&name)],
                )
                .map_err(|e| e.to_string())?
                .l()
                .map_err(|e| e.to_string())?;
            let class = JClass::from(class_object);
            let global = env.new_global_ref(class).map_err(|e| e.to_string())?;
            env.call_static_method(
                &global,
                "register",
                "(Landroid/app/Activity;)V",
                &[JValue::Object(&activity)],
            )
            .map(|_| ())
            .map_err(|e| e.to_string())
        })();

        take_exception(&mut env, "keyboard helper registration")?;
        if result.is_ok() {
            crate::android_log("android: keyboard helper registered");
        }
        result
    })
    .ok_or_else(|| "AndroidApp unavailable".to_string())?
}

/// Resize the Android Activity window. Sizes are physical pixels, matching
/// `winit::dpi::PhysicalSize` and touch coordinates.
pub fn set_size(width: u32, height: u32) -> Result<()> {
    crate::window::with_android_app(|app| {
        let vm = unsafe { JavaVM::from_raw(app.vm_as_ptr() as *mut jni::sys::JavaVM) }
            .map_err(|e| e.to_string())?;
        let mut env = vm.attach_current_thread().map_err(|e| e.to_string())?;
        let activity = unsafe { JObject::from_raw(app.activity_as_ptr() as jni::sys::jobject) };

        let result = (|| -> Result<()> {
            let window = env
                .call_method(activity, "getWindow", "()Landroid/view/Window;", &[])
                .map_err(|e| e.to_string())?
                .l()
                .map_err(|e| e.to_string())?;
            if window.is_null() {
                return Err("Activity Window unavailable".to_string());
            }

            env.call_method(
                window,
                "setLayout",
                "(II)V",
                &[JValue::Int(width as i32), JValue::Int(height as i32)],
            )
            .map_err(|e| e.to_string())?;
            Ok(())
        })();

        take_exception(&mut env, "window resize")?;
        result
    })
    .ok_or_else(|| "AndroidApp unavailable".to_string())?
}
