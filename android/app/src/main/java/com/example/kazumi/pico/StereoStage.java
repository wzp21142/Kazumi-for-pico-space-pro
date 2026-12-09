package com.example.kazumi.pico;

import android.app.Activity;
import android.app.Application;
import android.graphics.Rect;
import android.util.Log;
import android.view.Surface;
import android.view.View;
import android.view.ViewGroup;
import java.lang.reflect.Constructor;
import java.lang.reflect.Method;
import java.util.function.Consumer;

/**
 * The stereo picture of the 3D mode: a panel of PICO's Spatial SDK that shows side-by-side frames
 * as a pair for the two eyes. It lies where the film is, just behind the window, and is seen
 * through the window where Flutter leaves the film's place empty.
 *
 * The panel is a layer of the system's compositor, as the surface Flutter draws to is. Nothing is
 * put in front of the window: its outline, its corners and everything Flutter draws are what
 * they are in 2D.
 *
 * The SDK is no part of the system and is not bundled with this app. Its classes are the ones that
 * PICO's video player carries ({@link PicoPlayerApp}) and are found by name here; a player that
 * carries a different SDK makes the constructor throw, which callers take as "no 3D".
 */
final class StereoStage {
    private static final String TAG = "KazumiPico";
    private static final String SDK = "com.pico.spatial.core.";
    private static ClassLoader sdk;

    private final View view;
    private final Object panel, texture;
    private final float metre;         // metres per pixel of the window
    private final float x, y, behind;  // in pixels; x and y from the middle of the view
    private Surface surface;
    private boolean up;

    /**
     * Starts the SDK. It has to learn of the app's window from the system, which announces it
     * once, before the first activity is created: this runs before that.
     *
     * @throws Exception when the player is missing or its SDK is not the one this class knows
     */
    static synchronized void prepare(Application app) throws Exception {
        if (sdk != null) return;
        ClassLoader loader = PicoPlayerApp.classes(app);
        Class<?> spatialApp = Class.forName(SDK + "app.SpatialApp", true, loader);
        call(spatialApp.getField("INSTANCE").get(null), "initialize", app);
        sdk = loader;
    }

    static synchronized boolean ready() {
        return sdk != null;
    }

    /**
     * @param anchor the view the film is in
     * @param film where the picture goes, in the anchor's pixels
     * @param pairWidth width of the side-by-side frames, twice one eye's
     * @param corner radius of the picture's corners, in the anchor's pixels
     * @param behind how far behind the window's surface the picture lies, in pixels
     * @param misplaced told when the picture, once up, can no longer be put where it belongs
     */
    StereoStage(Activity activity, View anchor, Rect film, int pairWidth, int pairHeight, float corner, float behind,
            Consumer<Exception> misplaced) throws Exception {
        if (!ready()) throw new IllegalStateException("the PICO Spatial SDK did not start");
        metre = PicoViews.metresPerPixel(anchor);
        if (!(metre > 0 && metre < 1)) throw new IllegalStateException("the window's scale is unknown: " + metre);
        x = film.exactCenterX() - anchor.getWidth() / 2f;
        y = anchor.getHeight() / 2f - film.exactCenterY();   // the SDK's y points up
        this.behind = behind;

        Object frames = null, entity = null;
        View stage;
        try {
            Object material = callStatic("ecs.resource.VideoMaterial", "create", constant("ecs.resource.BlendingMode", "OPAQUE"));
            call(material, "setCullingMode", constant("ecs.resource.MaterialCullingMode", "NONE"));
            call(material, "setDimensionMode", constant("ecs.video.VideoDimensionMode", "SIDE_BY_SIDE"));
            frames = make("ecs.resource.SurfaceRenderTexture", pairWidth, pairHeight, 3, 0L);
            call(frames, "toGlobal");
            call(material, "bindSurfaceRenderTexture", frames);
            Object mesh = callStatic("ecs.resource.MeshResource", "createVideoPanel",
                film.width() * metre, film.height() * metre, corner * metre);
            entity = make("ecs.Entity");
            call(entity, "setName", "Kazumi stereo picture");
            call(call(entity, "getComponents"), "set", type("ecs.VideoComponent"), make("ecs.VideoComponent", mesh, material));
            stage = (View) make("container.SpatialView", activity);
        } catch (Exception e) {
            release(entity, frames);
            throw e;
        }
        panel = entity;
        texture = frames;
        view = stage;
        // The stage takes no part in input or accessibility: pinches go to Flutter's view.
        view.setClickable(false);
        view.setFocusable(false);
        view.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS);
        // The SDK centres its content in the depth of the window's volume, far in front of the
        // window. The depth is known once the view is measured, so placing follows layout.
        view.addOnLayoutChangeListener((v, l, t, r, b, ol, ot, or, ob) -> {
            try {
                place();
            } catch (Exception e) {
                misplaced.accept(e);
            }
        });
        Log.i(TAG, "3D: picture " + film.width() * metre + " x " + film.height() * metre + " m, frames "
            + pairWidth + "x" + pairHeight);
    }

    /** The view that holds the picture. The picture is in the window once this is and {@link #show} was called. */
    View view() {
        return view;
    }

    /** Where the side-by-side frames go. */
    Surface surface() throws Exception {
        if (surface == null) surface = (Surface) call(texture, "acquireSurface");
        return surface;
    }

    /**
     * Puts the picture up. To be called once a pair is on its surface: a panel with nothing on it
     * shows whatever the system makes of that.
     *
     * @throws Exception when the picture cannot be put where the film is. The caller must not
     *     have Flutter leave the film's place to it then.
     */
    void show() throws Exception {
        if (up) return;
        call(view, "addEntity", panel);
        up = true;
        place();
    }

    /**
     * Puts the picture where the film is. Left alone, the SDK has it far in front of the window.
     *
     * Where the film is in depth is known once the view is laid out. A view in a window that is
     * being drawn is laid out before a session hears of its first frame. One that is not yet
     * belongs to a window nobody sees just now, and is placed by the layout that comes when
     * somebody does.
     */
    private void place() throws Exception {
        if (!up || view.getWidth() == 0) return;
        float volumeCentre = ((Number) call(view, "getDepthZ")).floatValue() / 2f;
        call(call(call(panel, "getComponents"), "get", type("ecs.TransformComponent")), "setPosition",
            make("math.Vector3", x * metre, y * metre, (-behind - volumeCentre) * metre));
    }

    /** Takes everything away. Nothing may be drawing on the picture's surface any more. */
    void close() {
        if (view.getParent() instanceof ViewGroup) ((ViewGroup) view.getParent()).removeView(view);
        if (surface != null) surface.release();
        release(panel, texture);
    }

    private static void release(Object entity, Object texture) {
        try {
            if (entity != null) call(entity, "destroy", true);
            if (texture != null && (Boolean) call(texture, "isValid")) call(texture, "close");
        } catch (Exception e) {
            Log.w(TAG, "Removing the stereo picture", e);
        }
    }

    // ---------- the SDK by name ----------
    // Methods are picked by name and by what they take, not by what they give back: that has
    // differed between builds of the SDK.

    private static Class<?> type(String name) throws ClassNotFoundException {
        return Class.forName(SDK + name, true, sdk);
    }

    @SuppressWarnings({"unchecked", "rawtypes"})
    private static Object constant(String type, String name) throws ClassNotFoundException {
        return Enum.valueOf((Class) type(type), name);
    }

    private static Object make(String type, Object... arguments) throws Exception {
        for (Constructor<?> constructor : type(type).getConstructors()) {
            if (takes(constructor.getParameterTypes(), arguments)) return constructor.newInstance(arguments);
        }
        throw new NoSuchMethodException(type + " cannot be made from " + arguments.length + " such values");
    }

    private static Object callStatic(String type, String name, Object... arguments) throws Exception {
        return find(type(type), name, arguments).invoke(null, arguments);
    }

    private static Object call(Object target, String name, Object... arguments) throws Exception {
        return find(target.getClass(), name, arguments).invoke(target, arguments);
    }

    private static Method find(Class<?> type, String name, Object[] arguments) throws NoSuchMethodException {
        for (Method method : type.getMethods()) {
            if (method.getName().equals(name) && takes(method.getParameterTypes(), arguments)) return method;
        }
        throw new NoSuchMethodException(type.getName() + "." + name + " for " + arguments.length + " such values");
    }

    private static boolean takes(Class<?>[] parameters, Object[] arguments) {
        if (parameters.length != arguments.length) return false;
        for (int i = 0; i < parameters.length; i++) {
            Class<?> wanted = parameters[i];
            if (wanted == int.class) wanted = Integer.class;
            else if (wanted == long.class) wanted = Long.class;
            else if (wanted == float.class) wanted = Float.class;
            else if (wanted == boolean.class) wanted = Boolean.class;
            if (!wanted.isInstance(arguments[i])) return false;
        }
        return true;
    }
}
