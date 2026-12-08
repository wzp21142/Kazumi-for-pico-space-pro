package com.example.kazumi.pico;

import android.app.Activity;
import android.graphics.Bitmap;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.view.PixelCopy;
import android.view.SurfaceView;
import android.view.View;
import android.view.ViewGroup;
import androidx.annotation.RequiresApi;
import io.flutter.plugin.common.MethodChannel;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;

/**
 * Test builds only: saves what Flutter has drawn as a PNG, flat and at full size, so that a layout
 * can be looked at from a PC. The headset's own screenshot shows the window at an angle in the room.
 * The gaze highlights are another view and are not in the picture. Nor is the film in 3D, whose
 * place Flutter leaves empty.
 */
@RequiresApi(Build.VERSION_CODES.O)
final class DebugPicture {
    private DebugPicture() {}

    /** Answers with the path of the file, which is in the app's own folder on shared storage. */
    static void save(Activity activity, String name, MethodChannel.Result result) {
        SurfaceView surface = surfaceIn(activity.getWindow().getDecorView());
        if (surface == null || surface.getWidth() == 0) {
            result.error("no_surface", "Flutter is not drawing to a surface right now", null);
            return;
        }
        Bitmap picture = Bitmap.createBitmap(surface.getWidth(), surface.getHeight(), Bitmap.Config.ARGB_8888);
        PixelCopy.request(surface, picture, outcome -> {
            if (outcome != PixelCopy.SUCCESS) {
                result.error("not_copied", "PixelCopy answered " + outcome, null);
                return;
            }
            File file = new File(activity.getExternalFilesDir(null), name + ".png");
            try (FileOutputStream out = new FileOutputStream(file)) {
                picture.compress(Bitmap.CompressFormat.PNG, 100, out);
                result.success(file.getPath());
            } catch (IOException e) {
                result.error("not_written", e.toString(), null);
            }
        }, new Handler(Looper.getMainLooper()));
    }

    private static SurfaceView surfaceIn(View view) {
        if (view instanceof SurfaceView) return (SurfaceView) view;
        if (!(view instanceof ViewGroup)) return null;
        ViewGroup group = (ViewGroup) view;
        for (int i = 0; i < group.getChildCount(); i++) {
            SurfaceView found = surfaceIn(group.getChildAt(i));
            if (found != null) return found;
        }
        return null;
    }
}
