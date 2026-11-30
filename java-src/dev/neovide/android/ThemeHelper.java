package dev.neovide.android;

import android.app.Activity;
import android.os.Build;
import android.view.Window;
import android.view.WindowInsetsController;

/** Applies system-bar colors on Android's main thread. */
public final class ThemeHelper {
    private ThemeHelper() {}

    public static void apply(final Activity activity, final int argb) {
        activity.runOnUiThread(new Runnable() {
            @Override
            public void run() {
                Window window = activity.getWindow();
                if (window == null) {
                    return;
                }
                window.addFlags(0x80000000);
                window.clearFlags(0x04000000 | 0x08000000);
                window.setStatusBarColor(argb);
                window.setNavigationBarColor(argb);

                if (Build.VERSION.SDK_INT >= 30) {
                    WindowInsetsController controller = window.getInsetsController();
                    if (controller != null) {
                        float red = ((argb >> 16) & 0xff) / 255f;
                        float green = ((argb >> 8) & 0xff) / 255f;
                        float blue = (argb & 0xff) / 255f;
                        boolean light = 0.2126f * red + 0.7152f * green + 0.0722f * blue > 0.55f;
                        int mask = 0x08 | 0x10; // LIGHT_STATUS_BARS | LIGHT_NAVIGATION_BARS
                        controller.setSystemBarsAppearance(light ? mask : 0, mask);
                    }
                }
            }
        });
    }
}
