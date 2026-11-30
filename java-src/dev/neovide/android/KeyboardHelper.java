package dev.neovide.android;

import android.app.Activity;
import android.content.Context;
import android.hardware.input.InputManager;
import android.os.Handler;
import android.util.Log;
import android.view.InputDevice;
import java.util.HashSet;
import java.util.Set;

/** Reports real input-device add/remove events to the native UI state. */
public final class KeyboardHelper {
    private KeyboardHelper() {}

    private static final Object LOCK = new Object();
    private static InputManager manager;
    private static final Set<Integer> KEYBOARDS = new HashSet<Integer>();

    private static final InputManager.InputDeviceListener LISTENER =
            new InputManager.InputDeviceListener() {
                @Override
                public void onInputDeviceAdded(int deviceId) {
                    refresh();
                }

                @Override
                public void onInputDeviceRemoved(int deviceId) {
                    refresh();
                }

                @Override
                public void onInputDeviceChanged(int deviceId) {
                    refresh();
                }
            };

    public static void register(final Activity activity) {
        activity.runOnUiThread(new Runnable() {
            @Override
            public void run() {
                diag("register:start");
                InputManager inputManager =
                        (InputManager) activity.getSystemService(Context.INPUT_SERVICE);
                if (inputManager == null) {
                    diag("register:no input manager");
                    return;
                }
                synchronized (LOCK) {
                    if (manager != null) {
                        diag("register:already registered");
                        return;
                    }
                    manager = inputManager;
                }
                try {
                    inputManager.registerInputDeviceListener(
                            LISTENER, new Handler(activity.getMainLooper()));
                    Log.d("DemilVimKeyboard", "listener registered");
                    diag("register:listener registered");
                } catch (Throwable error) {
                    Log.e("DemilVimKeyboard", "listener registration failed", error);
                    diag("register:failed " + error);
                }
                refresh();
            }
        });
    }

    private static void diag(String message) {
        try {
            nativeKeyboardDiagnostic(message);
        } catch (Throwable ignored) {
            // Never let diagnostics break input handling.
        }
    }

    private static boolean isKeyboard(int deviceId) {
        InputDevice device = InputDevice.getDevice(deviceId);
        if (device == null || device.isVirtual()) {
            return false;
        }
        int sources = device.getSources();
        return (sources & InputDevice.SOURCE_KEYBOARD) == InputDevice.SOURCE_KEYBOARD;
    }

    private static void refresh() {
        InputManager inputManager;
        synchronized (LOCK) {
            inputManager = manager;
        }
        if (inputManager == null) {
            return;
        }

        Set<Integer> present = new HashSet<Integer>();
        int[] ids = InputDevice.getDeviceIds();
        diag("refresh:devices=" + ids.length);
        for (int deviceId : ids) {
            InputDevice device = InputDevice.getDevice(deviceId);
            int sources = device == null ? 0 : device.getSources();
            boolean virtualDevice = device != null && device.isVirtual();
            String summary = "device id=" + deviceId
                    + " name=" + (device == null ? "null" : device.getName())
                    + " sources=" + sources + " virtual=" + virtualDevice;
            Log.d("DemilVimKeyboard", summary);
            diag(summary);
            if (isKeyboard(deviceId)) {
                present.add(deviceId);
            }
        }
        synchronized (LOCK) {
            KEYBOARDS.clear();
            KEYBOARDS.addAll(present);
        }
        String summary = "refresh:keyboards=" + present.size()
                + " present=" + !present.isEmpty();
        Log.d("DemilVimKeyboard", summary);
        diag(summary);
        try {
            nativePhysicalKeyboardPresent(!present.isEmpty(), present.size());
        } catch (Throwable error) {
            Log.e("DemilVimKeyboard", "native callback failed", error);
            diag("refresh:native failed " + error);
        }
    }

    private static native void nativePhysicalKeyboardPresent(boolean present, int count);
    private static native void nativeKeyboardDiagnostic(String message);
}
