//! Minimal Android system clipboard access via JNI.
//!
//! `copypasta` has no Android backend, and Neovim in this APK is built without
//! `+clipboard`, so the Android copy/paste buttons talk to ClipboardManager
//! directly instead of relying on Neovim's clipboard provider.

use jni::JavaVM;
use jni::objects::{JObject, JString, JValue};

type Result<T> = std::result::Result<T, String>;

fn clipboard_manager<'local>(
    env: &mut jni::JNIEnv<'local>,
    activity: &JObject<'local>,
) -> Result<JObject<'local>> {
    let service = env.new_string("clipboard").map_err(|e| e.to_string())?;
    let manager = env
        .call_method(
            activity,
            "getSystemService",
            "(Ljava/lang/String;)Ljava/lang/Object;",
            &[JValue::Object(&service)],
        )
        .map_err(|e| e.to_string())?
        .l()
        .map_err(|e| e.to_string())?;
    if manager.is_null() {
        return Err("ClipboardManager unavailable".to_string());
    }
    Ok(manager)
}

/// Never leave a pending Java exception on the JNI thread. A pending exception
/// makes every later JNI call undefined and is a common native-crash source.
fn take_exception(env: &mut jni::JNIEnv<'_>) -> Result<()> {
    if env.exception_check().map_err(|e| e.to_string())? {
        env.exception_clear().map_err(|e| e.to_string())?;
        return Err("Java exception during clipboard operation".to_string());
    }
    Ok(())
}

pub fn set_text(text: &str) -> Result<()> {
    // An empty visual selection must not create a primary clip. Android's
    // `hasPrimaryClip()` would then report a clip that contains no pasteable
    // text, which used to make PASTE appear for a selection with no content.
    if text.is_empty() {
        crate::android_log("android: clipboard write skipped (empty text)");
        return Ok(());
    }
    crate::window::with_android_app(|app| {
        let vm = unsafe { JavaVM::from_raw(app.vm_as_ptr() as *mut jni::sys::JavaVM) }
            .map_err(|e| e.to_string())?;
        let mut env = vm.attach_current_thread().map_err(|e| e.to_string())?;
        let activity =
            unsafe { JObject::from_raw(app.activity_as_ptr() as jni::sys::jobject) };

        let result = (|| -> Result<()> {
            let manager = clipboard_manager(&mut env, &activity)?;

            let label = env.new_string("Neovide").map_err(|e| e.to_string())?;
            let content = env.new_string(text).map_err(|e| e.to_string())?;
            let clip = env
                .call_static_method(
                    "android/content/ClipData",
                    "newPlainText",
                    "(Ljava/lang/CharSequence;Ljava/lang/CharSequence;)Landroid/content/ClipData;",
                    &[JValue::Object(&label), JValue::Object(&content)],
                )
                .map_err(|e| e.to_string())?
                .l()
                .map_err(|e| e.to_string())?;
            env.call_method(
                manager,
                "setPrimaryClip",
                "(Landroid/content/ClipData;)V",
                &[JValue::Object(&clip)],
            )
            .map_err(|e| e.to_string())?;
            Ok(())
        })();

        take_exception(&mut env)?;
        result
    })
    .ok_or_else(|| "AndroidApp unavailable".to_string())?
}

pub fn get_text() -> Result<String> {
    crate::android_log("android: clipboard read start");
    let result = crate::window::with_android_app(|app| {
        let vm = unsafe { JavaVM::from_raw(app.vm_as_ptr() as *mut jni::sys::JavaVM) }
            .map_err(|e| e.to_string())?;
        let mut env = vm.attach_current_thread().map_err(|e| e.to_string())?;
        let activity =
            unsafe { JObject::from_raw(app.activity_as_ptr() as jni::sys::jobject) };

        let result = (|| -> Result<String> {
            let manager = clipboard_manager(&mut env, &activity)?;

            let clip = env
                .call_method(manager, "getPrimaryClip", "()Landroid/content/ClipData;", &[])
                .map_err(|e| e.to_string())?
                .l()
                .map_err(|e| e.to_string())?;
            if clip.is_null() {
                return Ok(String::new());
            }
            let item = env
                .call_method(
                    clip,
                    "getItemAt",
                    "(I)Landroid/content/ClipData$Item;",
                    &[JValue::Int(0)],
                )
                .map_err(|e| e.to_string())?
                .l()
                .map_err(|e| e.to_string())?;
            if item.is_null() {
                return Ok(String::new());
            }
            let text = env
                .call_method(item, "getText", "()Ljava/lang/CharSequence;", &[])
                .map_err(|e| e.to_string())?
                .l()
                .map_err(|e| e.to_string())?;
            if text.is_null() {
                return Ok(String::new());
            }

            // Clipboard text is often a SpannedString, not a java.lang.String.
            // Calling JNI string accessors on it directly aborts the process.
            // Convert through CharSequence.toString() instead.
            let string_object = env
                .call_method(text, "toString", "()Ljava/lang/String;", &[])
                .map_err(|e| e.to_string())?
                .l()
                .map_err(|e| e.to_string())?;
            if string_object.is_null() {
                return Ok(String::new());
            }
            let java_string = JString::from(string_object);
            let string = env.get_string(&java_string).map_err(|e| e.to_string())?;
            Ok(String::from(string))
        })();

        take_exception(&mut env)?;
        result
    })
    .ok_or_else(|| "AndroidApp unavailable".to_string())?;

    match &result {
        Ok(text) => crate::android_log(&format!(
            "android: clipboard read ok {} bytes",
            text.len()
        )),
        Err(error) => crate::android_log(&format!("android: clipboard read failed: {error}")),
    }
    result
}
