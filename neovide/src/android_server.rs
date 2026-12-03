//! Wake the Termux-hosted nvim server from the Neovide Android app.
//!
//! Android forbids one app from executing another app's private binaries, so
//! Neovide cannot start Termux's `nvim` directly. It can, however, ask Termux
//! to run a script through Termux's RUN_COMMAND service. This needs Termux's
//! one-time "Allow external apps" setting; when that is missing we surface a
//! short toast instead of failing silently.

use jni::{JavaVM, objects::{JObject, JValue}};
use winit::platform::android::activity::AndroidApp;

type Result<T> = std::result::Result<T, String>;

const RUN_ACTION: &str = "com.termux.RUN_COMMAND";
const RUN_COMPONENT: &str = "com.termux.app.RunCommandService";
const TERMUX_ACTIVITY_PACKAGE: &str = "com.termux";
const TERMUX_ACTIVITY_CLASS: &str = "com.termux.app.TermuxActivity";
const START_SCRIPT: &str =
    "/data/data/com.termux/files/home/neovide-android/start-termux-neovide.sh";
const WORKDIR: &str = "/data/data/com.termux/files/home";

fn describe_exception(env: &mut jni::JNIEnv<'_>) -> String {
    if !env.exception_check().unwrap_or(false) {
        return "unknown Java exception".to_string();
    }

    let message = (|| -> Result<String> {
        let throwable = env.exception_occurred().map_err(|e| e.to_string())?;
        let value = env
            .call_method(throwable, "toString", "()Ljava/lang/String;", &[])
            .map_err(|e| e.to_string())?
            .l()
            .map_err(|e| e.to_string())?;
        Ok(env.get_string((&value).into()).map_err(|e| e.to_string())?.into())
    })();

    let _ = env.exception_clear();
    match message {
        Ok(text) if !text.is_empty() => text,
        _ => "unknown Java exception".to_string(),
    }
}

fn take_exception(env: &mut jni::JNIEnv<'_>) -> Result<()> {
    if env.exception_check().map_err(|e| e.to_string())? {
        Err(describe_exception(env))
    } else {
        Ok(())
    }
}

fn jstring<'a>(env: &mut jni::JNIEnv<'a>, text: &str) -> Result<jni::objects::JString<'a>> {
    env.new_string(text).map_err(|e| e.to_string())
}

fn put_string(
    env: &mut jni::JNIEnv<'_>,
    intent: &JObject<'_>,
    key: &str,
    value: &str,
) -> Result<()> {
    let key = jstring(env, key)?;
    let value = jstring(env, value)?;
    let result = env.call_method(
        intent,
        "putExtra",
        "(Ljava/lang/String;Ljava/lang/String;)V",
        &[JValue::Object(key.as_ref()), JValue::Object(value.as_ref())],
    );
    take_exception(env)?;
    result.map_err(|e| e.to_string())?;
    Ok(())
}

fn put_bool(env: &mut jni::JNIEnv<'_>, intent: &JObject<'_>, key: &str, value: bool) -> Result<()> {
    let key = jstring(env, key)?;
    let result = env.call_method(
        intent,
        "putExtra",
        "(Ljava/lang/String;Z)V",
        &[JValue::Object(key.as_ref()), JValue::Bool(value as jni::sys::jboolean)],
    );
    take_exception(env)?;
    result.map_err(|e| e.to_string())?;
    Ok(())
}

fn put_args(
    env: &mut jni::JNIEnv<'_>,
    intent: &JObject<'_>,
    key: &str,
    values: &[&str],
) -> Result<()> {
    let key = jstring(env, key)?;
    let args = env
        .new_object_array(values.len() as i32, "java/lang/String", JObject::null())
        .map_err(|e| e.to_string())?;
    for (index, value) in values.iter().enumerate() {
        let value = jstring(env, value)?;
        env.set_object_array_element(&args, index as i32, &value)
            .map_err(|e| e.to_string())?;
    }
    let result = env.call_method(
        intent,
        "putExtra",
        "(Ljava/lang/String;[Ljava/lang/String;)V",
        &[JValue::Object(key.as_ref()), JValue::Object(args.as_ref())],
    );
    take_exception(env)?;
    result.map_err(|e| e.to_string())?;
    Ok(())
}

/// Ask Termux to start (or reuse) the headless nvim server.
pub fn wake_termux_server(app: &AndroidApp) -> Result<()> {
    let vm = unsafe { JavaVM::from_raw(app.vm_as_ptr() as *mut jni::sys::JavaVM) }
        .map_err(|e| e.to_string())?;
    let mut env = vm.attach_current_thread().map_err(|e| e.to_string())?;
    let activity = unsafe { JObject::from_raw(app.activity_as_ptr() as jni::sys::jobject) };

    let result = (|| -> Result<()> {
        let intent_class = env.find_class("android/content/Intent").map_err(|e| e.to_string())?;
        let action = jstring(&mut env, RUN_ACTION)?;
        let intent = env
            .new_object(intent_class, "(Ljava/lang/String;)V", &[JValue::Object(action.as_ref())])
            .map_err(|e| e.to_string())?;

        let component_class = env
            .find_class("android/content/ComponentName")
            .map_err(|e| e.to_string())?;
        let package = jstring(&mut env, "com.termux")?;
        let class = jstring(&mut env, RUN_COMPONENT)?;
        let component = env
            .new_object(
                component_class,
                "(Ljava/lang/String;Ljava/lang/String;)V",
                &[JValue::Object(package.as_ref()), JValue::Object(class.as_ref())],
            )
            .map_err(|e| e.to_string())?;
        let set_component = env.call_method(
            &intent,
            "setComponent",
            "(Landroid/content/ComponentName;)Landroid/content/Intent;",
            &[JValue::Object(component.as_ref())],
        );
        take_exception(&mut env)?;
        set_component.map_err(|e| e.to_string())?;

        put_string(&mut env, &intent, "com.termux.RUN_COMMAND_PATH", START_SCRIPT)?;
        put_args(&mut env, &intent, "com.termux.RUN_COMMAND_ARGUMENTS", &[])?;
        put_string(&mut env, &intent, "com.termux.RUN_COMMAND_WORKDIR", WORKDIR)?;
        put_bool(&mut env, &intent, "com.termux.RUN_COMMAND_BACKGROUND", true)?;
        take_exception(&mut env)?;

        // Termux's documented path is startService. Fall back to
        // startForegroundService only if Android blocks a background start.
        let start = env.call_method(
            &activity,
            "startService",
            "(Landroid/content/Intent;)Landroid/content/ComponentName;",
            &[JValue::Object(intent.as_ref())],
        );
        if env.exception_check().map_err(|e| e.to_string())? {
            let first_error = describe_exception(&mut env);
            crate::android_log(&format!("bootstrap: startService failed: {first_error}"));

            let foreground = env.call_method(
                &activity,
                "startForegroundService",
                "(Landroid/content/Intent;)Landroid/content/ComponentName;",
                &[JValue::Object(intent.as_ref())],
            );
            take_exception(&mut env)?;
            let component = foreground.map_err(|e| e.to_string())?.l().map_err(|e| e.to_string())?;
            if component.is_null() {
                return Err(format!("Termux RUN_COMMAND unavailable after: {first_error}"));
            }
        } else {
            let component = start.map_err(|e| e.to_string())?.l().map_err(|e| e.to_string())?;
            if component.is_null() {
                return Err("Termux RUN_COMMAND returned no service component".to_string());
            }
        }
        Ok(())
    })();

    result
}

/// Check the fixed Termux loopback server from app code. Both startup and
/// reconnect must agree on the same address and readiness probe.
pub fn termux_server_reachable(address: &str) -> bool {
    address
        .parse::<std::net::SocketAddr>()
        .is_ok_and(|socket| {
            std::net::TcpStream::connect_timeout(&socket, std::time::Duration::from_millis(300))
                .is_ok()
        })
}

/// A listening socket is not enough: a stalled nvim still accepts TCP but
/// cannot answer RPC. Use the supervisor's published status when available so
/// the GUI never attaches to a dead server and freezes on a blank screen.
pub fn termux_server_ready(address: &str) -> bool {
    if !termux_server_reachable(address) {
        return false;
    }

    const STATUS_PATH: &str = "/sdcard/Download/neovide-runtime.json";
    let Ok(raw) = std::fs::read_to_string(STATUS_PATH) else {
        // No readable status file means no extra evidence; keep the old probe.
        return true;
    };
    let Ok(status) = serde_json::from_str::<serde_json::Value>(&raw) else {
        return true;
    };

    let server_matches = status
        .get("server")
        .and_then(|value| value.as_str())
        .map(|server| server == address)
        .unwrap_or(true);
    let running = status
        .get("state")
        .and_then(|value| value.as_str())
        .map(|state| state == "running")
        .unwrap_or(true);
    let rpc = status
        .get("rpc")
        .and_then(|value| value.as_bool())
        .unwrap_or(true);

    server_matches && running && rpc
}

/// Bring Termux's launcher Activity forward when RUN_COMMAND is unavailable.
/// Its `.bashrc` starts the supervised nvim server, so this needs no special
/// permission and works even on a cold device boot.
pub fn launch_termux_activity(app: &AndroidApp) -> Result<()> {
    let vm = unsafe { JavaVM::from_raw(app.vm_as_ptr() as *mut jni::sys::JavaVM) }
        .map_err(|e| e.to_string())?;
    let mut env = vm.attach_current_thread().map_err(|e| e.to_string())?;
    let activity = unsafe { JObject::from_raw(app.activity_as_ptr() as jni::sys::jobject) };

    let result = (|| -> Result<()> {
        let intent_class = env.find_class("android/content/Intent").map_err(|e| e.to_string())?;
        let intent = env
            .new_object(intent_class, "()V", &[])
            .map_err(|e| e.to_string())?;

        let component_class = env
            .find_class("android/content/ComponentName")
            .map_err(|e| e.to_string())?;
        let package = jstring(&mut env, TERMUX_ACTIVITY_PACKAGE)?;
        let class = jstring(&mut env, TERMUX_ACTIVITY_CLASS)?;
        let component = env
            .new_object(
                component_class,
                "(Ljava/lang/String;Ljava/lang/String;)V",
                &[JValue::Object(package.as_ref()), JValue::Object(class.as_ref())],
            )
            .map_err(|e| e.to_string())?;
        let set_component = env.call_method(
            &intent,
            "setComponent",
            "(Landroid/content/ComponentName;)Landroid/content/Intent;",
            &[JValue::Object(component.as_ref())],
        );
        take_exception(&mut env)?;
        set_component.map_err(|e| e.to_string())?;

        // 0x10000000 = FLAG_ACTIVITY_NEW_TASK.
        let add_flags = env.call_method(
            &intent,
            "addFlags",
            "(I)Landroid/content/Intent;",
            &[JValue::Int(0x1000_0000)],
        );
        take_exception(&mut env)?;
        add_flags.map_err(|e| e.to_string())?;

        let start = env.call_method(
            &activity,
            "startActivity",
            "(Landroid/content/Intent;)V",
            &[JValue::Object(intent.as_ref())],
        );
        take_exception(&mut env)?;
        start.map_err(|e| e.to_string())?;
        Ok(())
    })();

    result
}

/// Return this app's task to the foreground after Termux has started nvim.
pub fn bring_activity_to_front(app: &AndroidApp) {
    let Ok(vm) = (unsafe { JavaVM::from_raw(app.vm_as_ptr() as *mut jni::sys::JavaVM) }) else {
        return;
    };
    let Ok(mut env) = vm.attach_current_thread() else {
        return;
    };
    let activity = unsafe { JObject::from_raw(app.activity_as_ptr() as jni::sys::jobject) };
    let result = env
        .call_method(
            &activity,
            "moveTaskToFront",
            "(Z)Z",
            &[JValue::Bool(1 as jni::sys::jboolean)],
        )
        .map(|_| ())
        .map_err(|error| error.to_string());
    if let Err(error) = take_exception(&mut env).and(result) {
        crate::android_log(&format!("bootstrap: moveTaskToFront failed: {error}"));
    }
}

/// Show a short hint when Termux has not allowed external commands yet.
pub fn show_permission_hint(app: &AndroidApp, text: &str) {
    let Ok(vm) = (unsafe { JavaVM::from_raw(app.vm_as_ptr() as *mut jni::sys::JavaVM) }) else {
        return;
    };
    let Ok(mut env) = vm.attach_current_thread() else {
        return;
    };
    let activity = unsafe { JObject::from_raw(app.activity_as_ptr() as jni::sys::jobject) };

    let result = (|| -> Result<()> {
        let context = env
            .call_method(activity, "getApplicationContext", "()Landroid/content/Context;", &[])
            .map_err(|e| e.to_string())?
            .l()
            .map_err(|e| e.to_string())?;
        let toast_class = env.find_class("android/widget/Toast").map_err(|e| e.to_string())?;
        let message = jstring(&mut env, text)?;
        let toast = env
            .call_static_method(
                toast_class,
                "makeText",
                "(Landroid/content/Context;Ljava/lang/CharSequence;I)Landroid/widget/Toast;",
                &[
                    JValue::Object(context.as_ref()),
                    JValue::Object(message.as_ref()),
                    JValue::Int(1),
                ],
            )
            .map_err(|e| e.to_string())?
            .l()
            .map_err(|e| e.to_string())?;
        env.call_method(toast, "show", "()V", &[])
            .map_err(|e| e.to_string())?;
        take_exception(&mut env)
    })();

    if result.is_err() {
        let _ = env.exception_check().and_then(|pending| {
            if pending {
                env.exception_clear()
            } else {
                Ok(())
            }
        });
    }
}
