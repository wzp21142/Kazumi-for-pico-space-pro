package com.example.kazumi.pico;

import android.graphics.RenderNode;
import android.os.Build;
import android.util.Log;
import android.view.View;
import android.view.ViewGroup;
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
    private static Method collision, effects, flags, composeHost, pxToMetre;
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
            // Only the 3D mode needs this one; without it everything else still works.
            pxToMetre = view.getMethod("pxToMeterWithScale", View.class, float.class);
        } catch (ReflectiveOperationException | LinkageError e) {
            if (ready) Log.i(TAG, "The window's scale is not told here, 3D stays off: " + e);
            else Log.i(TAG, "Not PICO OS 6, the PICO additions stay off: " + e);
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

    /** Whether the system tells how large the window is in the room, which the 3D mode goes by. */
    static boolean canMeasure() {
        return pxToMetre != null;
    }

    /** The physical size of one of the window's pixels, in metres, or 0 when the system does not say. */
    static float metresPerPixel(View view) {
        if (pxToMetre == null) return 0f;
        try {
            return (Float) pxToMetre.invoke(null, view, 1f);
        } catch (ReflectiveOperationException e) {
            return 0f;
        }
    }

    /** The first view of a kind in {@code root} and below, or null. */
    static <T extends View> T find(View root, Class<T> kind) {
        if (kind.isInstance(root)) return kind.cast(root);
        if (!(root instanceof ViewGroup)) return null;
        ViewGroup group = (ViewGroup) root;
        for (int i = 0; i < group.getChildCount(); i++) {
            T found = find(group.getChildAt(i), kind);
            if (found != null) return found;
        }
        return null;
    }
}
