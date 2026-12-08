package com.example.kazumi.pico;

import android.app.Application;
import android.hardware.HardwareBuffer;
import android.os.Build;
import android.util.Log;
import android.view.Surface;
import androidx.annotation.RequiresApi;
import java.lang.ref.WeakReference;
import java.lang.reflect.Method;
import java.lang.reflect.Proxy;
import java.util.function.IntConsumer;

/**
 * PICO's 2D-to-3D converter, the one behind the "2D 转 3D" switch of PICO's video player. It takes
 * decoded frames and writes side-by-side stereo frames into a surface.
 *
 * The converter belongs to the player and has no published interface. Everything here is found by
 * name, and a player that changed it makes {@link #start} throw.
 */
@RequiresApi(Build.VERSION_CODES.Q)
final class Mono2Stereo {
    private static final String TAG = "KazumiPico";
    private static final String MANAGER = "com.ss.android.spatial.videoplayer.mono2stereo.Mono2StereoManager";
    private Class<?> type;
    private Object manager;
    private Method submit;
    private IntConsumer listener;   // held here: the converter only gets a weak link to it
    private boolean started;

    /**
     * @param destination receives the stereo pair, {@code 2 * width} by {@code height}
     * @param completed called with a frame's id once its pair has been written
     */
    void start(Application app, Surface destination, int width, int height, IntConsumer completed) throws Exception {
        ClassLoader loader = PicoPlayerApp.classes(app);
        type = Class.forName(MANAGER, true, loader);
        manager = type.getField("INSTANCE").get(null);
        int result = (Integer) type.getMethod("initAlgorithm", android.content.Context.class)
            .invoke(manager, PicoPlayerApp.assets(app));
        if (result != 0) throw new IllegalStateException("converter did not initialise (" + result + ")");
        started = true;

        // The callback is a Kotlin two-argument function from the player's own Kotlin runtime;
        // its first argument is the id of the finished frame.
        Class<?> function = loader.loadClass("kotlin.jvm.functions.Function2");
        Object unit = loader.loadClass("kotlin.Unit").getField("INSTANCE").get(null);
        listener = completed;
        WeakReference<IntConsumer> target = new WeakReference<>(listener);
        Object callback = Proxy.newProxyInstance(loader, new Class<?>[] {function}, (proxy, method, args) -> {
            switch (method.getName()) {
                case "invoke":
                    IntConsumer client = target.get();
                    if (client != null) client.accept(((Number) args[0]).intValue());
                    return unit;
                case "equals":
                    return proxy == args[0];
                case "hashCode":
                    return System.identityHashCode(proxy);
                default:
                    return "Kazumi stereo frame callback";
            }
        });
        type.getMethod("setProcessCallback", function).invoke(manager, callback);
        submit = type.getMethod("runAlgorithmNoOutput", int.class, int.class, int.class, HardwareBuffer.class,
            float.class, int.class, boolean.class, float.class, String.class);
        result = (Integer) type.getMethod("configureRenderSurface", Surface.class, int.class, int.class, boolean.class)
            .invoke(manager, destination, width * 2, height, true);
        if (result != 0) throw new IllegalStateException("converter rejected the output surface (" + result + ")");
    }

    /**
     * Queues one frame. Ids count up from 1.
     *
     * @param lastCompleted id of the newest finished frame, -1 before the first
     * @return negative when the frame was not accepted
     */
    int submit(int id, int width, int height, HardwareBuffer frame, int lastCompleted, float rate, String metadata)
            throws Exception {
        return (Integer) submit.invoke(manager, id, width, height, frame, 2f, lastCompleted, id == 1, rate, metadata);
    }

    void close() {
        if (!started) return;
        started = false;
        listener = null;
        try {
            type.getMethod("releaseRenderSurface").invoke(manager);
        } catch (Exception e) {
            Log.w(TAG, "Releasing the converter's surface", e);
        }
        try {
            type.getMethod("stopAlgorithm", boolean.class).invoke(manager, true);
        } catch (Exception e) {
            Log.w(TAG, "Stopping the converter", e);
        }
    }
}
