package com.example.kazumi.pico;

import android.graphics.RenderNode;
import android.os.Build;
import android.util.Log;
import android.view.View;
import androidx.annotation.RequiresApi;
import java.lang.reflect.Method;
import java.util.Collections;
import java.util.List;

/**
 * PICO OS additions to the Android view system.
 *
 * They are framework classes without an SDK surface for plain Views, so they are reached by
 * reflection. On any other system {@link #available} is false and every call does nothing.
 */
final class PicoViews {
    private static final String TAG = "KazumiPico";
    private static Method collision, effects, flags, composeHost;
    private static List<?> fadeIn;
    private static int clickable;
    private static boolean ready;

    static {
        try {
            Class<?> node = Class.forName("android.graphics.SpaceRenderNode");
            Class<?> view = Class.forName("android.view.SpaceView");
            Class<?> animation = Class.forName("android.graphics.BaseAnimation");
            Object spring = Class.forName("android.graphics.SpringAnimation")
                .getConstructor(float.class, float.class, float.class).newInstance(0f, 1f, 420f);
            // The node's own drawing is the highlight: invisible at rest, faded in while looked at.
            Object fade = Class.forName("android.graphics.AlphaEffect")
                .getConstructor(float.class, float.class, animation, animation).newInstance(1f, 0f, spring, spring);
            fadeIn = Collections.singletonList(fade);
            collision = node.getMethod("setCollisionEnabled", RenderNode.class, boolean.class);
            effects = node.getMethod("setCustomHoverEffects", RenderNode.class, List.class);
            flags = node.getMethod("setSpatialFlags", RenderNode.class, int.class);
            clickable = Class.forName("android.view.ViewExtraInfo").getField("FLAG_CLICKABLE").getInt(null);
            composeHost = view.getMethod("setIsAndroidComposeView", View.class, boolean.class);
            ready = true;
        } catch (ReflectiveOperationException | LinkageError e) {
            Log.i(TAG, "Not PICO OS 6, the PICO additions stay off: " + e);
        }
    }

    private PicoViews() {}

    /** True on PICO OS 6 only, which is Android 16: what is guarded by this may use any newer API. */
    static boolean available() {
        return ready;
    }

    /** Registers a drawn node as something the eyes can select: the system fades it in on gaze. */
    @RequiresApi(Build.VERSION_CODES.Q)
    static void gazeTarget(RenderNode node) {
        if (!ready) return;
        try {
            effects.invoke(null, node, fadeIn);
            collision.invoke(null, node, true);
            flags.invoke(null, node, clickable);
        } catch (ReflectiveOperationException e) {
            Log.w(TAG, "Registering a gaze target", e);
        }
    }

    /** Tells the compositor this view draws its own interactive nodes, like a Compose host does. */
    static void drawsOwnTargets(View view) {
        if (!ready) return;
        try {
            composeHost.invoke(null, view, true);
        } catch (ReflectiveOperationException e) {
            Log.w(TAG, "Marking the gaze layer", e);
        }
    }
}
