package com.example.kazumi.pico;

import android.app.Activity;
import android.content.res.Resources;
import android.graphics.ImageFormat;
import android.graphics.PixelFormat;
import android.graphics.Rect;
import android.hardware.DataSpace;
import android.hardware.HardwareBuffer;
import android.media.Image;
import android.media.ImageReader;
import android.os.Build;
import android.os.Handler;
import android.os.HandlerThread;
import android.os.Looper;
import android.os.SystemClock;
import android.util.Log;
import android.view.Surface;
import android.view.SurfaceView;
import android.view.View;
import android.view.ViewGroup;
import androidx.annotation.RequiresApi;
import java.lang.reflect.Method;
import java.util.ArrayList;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicBoolean;
import org.json.JSONObject;

/**
 * One run of 3D playback, from switching it on until it is switched off or fails.
 *
 * While it lasts the film takes another road to the eyes. The player decodes into {@link #frames}
 * instead of the texture Flutter shows, PICO's converter turns each frame into a pair for the two
 * eyes, and the pairs go to a {@link StereoStage}, which shows them just behind the window.
 * Flutter draws everything else where it always does and leaves the film's place empty. For the
 * stereo picture to be seen there, the surface Flutter draws to is see-through for as long as
 * this lasts.
 *
 * This class owns the Android side of 3D. Pointing the player at {@link #window} and away from
 * it again, and emptying the film's place, is done in Dart.
 */
@RequiresApi(Build.VERSION_CODES.TIRAMISU)
final class StereoSession {
    interface Listener {
        /** The stereo picture is up behind the window. Called on the UI thread. */
        void showing();

        /** 3D cannot go on; the session should be closed. Called on the UI thread. */
        void failed(String why);
    }

    private static final String TAG = "KazumiPico";
    private static final String MPV_HELPER = "com.alexmercerind.mediakitandroidhelper.MediaKitAndroidHelper";

    /**
     * How far behind the window's surface the picture lies, in the window's pixels: enough for
     * the system to tell which of the two is in front, and so little that the picture does not
     * shift against the window's edge when it is looked at from the side.
     */
    private static final float BEHIND = 1;

    /**
     * How far PICO rounds the corners of a window, in dp, measured off a screenshot: the system does
     * not tell. The picture is not cut to the window's shape and has to round its own corners.
     */
    private static final float WINDOW_CORNER = 30;

    /**
     * The most frames a second the converter is handed, and how many of them it takes of frames
     * with more lines than {@link #FAST_LINES}: faster than that, frames are made that small.
     */
    private static final float MAX_PACE = 60, SLOW_PACE = 30;
    private static final int FAST_LINES = 1440;

    private static final long FIRST_FRAME_TIMEOUT_MS = 7500;
    private static final int MAX_FRAMES_IN_FLIGHT = 6;

    /**
     * How many seconds' worth of frames the converter may let go by without finishing one. After
     * that it has stopped, whatever it says, and the film is better off in 2D than behind a
     * picture that stands still.
     */
    private static final int STALL_SECONDS = 5;
    private static final Handler worker;
    /** Sessions that still hold what their player may be drawing to. Worker thread only. */
    private static final ArrayList<StereoSession> abandoned = new ArrayList<>();

    static {
        HandlerThread thread = new HandlerThread("Kazumi 3D");
        thread.start();
        worker = new Handler(thread.getLooper());
    }

    private final Handler ui = new Handler(Looper.getMainLooper());
    private final Activity activity;
    private final SurfaceView flutterSurface;
    private final Listener listener;
    private final int eyeWidth, eyeHeight;
    private final int sourceLines;  // of the film's shorter side
    private final boolean smaller;  // whether frames are made smaller than the film's for the converter
    private volatile float rate;    // frames per second handed to the converter
    private final StereoStage stage;
    private final Surface picture;
    private final Mono2Stereo converter = new Mono2Stereo();
    private final ConcurrentHashMap<Integer, Image> inFlight = new ConcurrentHashMap<>();
    private final AtomicBoolean firstFrame = new AtomicBoolean(), failed = new AtomicBoolean();
    private volatile boolean closed;
    private volatile boolean deaf;   // test builds: the converter's answers are not heard
    private volatile int completed = -1;
    private ImageReader frames;
    private long window;
    private long nextFrameTime;
    // Worker thread: how many frames have come since the converter last finished one.
    private int unanswered, seenCompleted = -1;
    // Counted on the worker thread and read on the UI thread, for the log and the debug command.
    private volatile int submitted, early, dropped;

    /** Whether this system has what a session needs. Says nothing about the converter itself. */
    static boolean possible(Activity activity) {
        return StereoStage.ready() && PicoPlayerApp.installed(activity) != null;
    }

    /**
     * @param flutter the Flutter view
     * @param flutterSurface the view in it that Flutter draws to
     * @param film where the film is in the Flutter view, in its pixels
     * @param sourceWidth size of the film as the player draws it, before any scaling to the view
     * @param pace how many of the film's frames a second are to be converted
     */
    StereoSession(Activity activity, View flutter, SurfaceView flutterSurface, Rect film, int sourceWidth,
            int sourceHeight, float pace, Listener listener) throws Exception {
        this.activity = activity;
        this.flutterSurface = flutterSurface;
        this.listener = listener;
        sourceLines = Math.min(sourceWidth, sourceHeight);
        smaller = smallerFor(pace);
        double scale = smaller ? (double) FAST_LINES / sourceLines : 1;
        eyeWidth = even(sourceWidth * scale);
        eyeHeight = even(sourceHeight * scale);
        rate = Math.min(MAX_PACE, pace);

        // Only a film that reaches into the window's corners has corners to round.
        float corner = WINDOW_CORNER * Resources.getSystem().getDisplayMetrics().density;
        boolean inCorners = film.left < corner && film.top < corner
            && film.right > flutter.getWidth() - corner && film.bottom > flutter.getHeight() - corner;
        stage = new StereoStage(activity, flutter, film, eyeWidth * 2, eyeHeight, inCorners ? corner : 0f, BEHIND,
            this::fail);
        Surface surface;
        try {
            ((ViewGroup) flutter.getParent()).addView(stage.view(), 0, new ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
            surface = stage.surface();
            if (surface == null || !surface.isValid()) throw new IllegalStateException("the stage has no surface");
        } catch (Exception e) {
            stage.close();
            throw e;
        }
        picture = surface;
        Log.i(TAG, "3D: film " + sourceWidth + "x" + sourceHeight + ", converting " + eyeWidth + "x" + eyeHeight
            + " per eye at " + rate + " fps, shown at " + film.toShortString());
    }

    /** Whether frames have to be made smaller for the converter at so many of them a second. */
    private boolean smallerFor(float pace) {
        return sourceLines > FAST_LINES && pace > SLOW_PACE;
    }

    private static int even(double pixels) {
        return Math.max(2, (int) Math.ceil(pixels / 2 - 1e-8) * 2);
    }

    /**
     * The film is played at another speed than before: {@code pace} is how many of its frames a
     * second are to be converted now. Answers false when that takes frames of another size,
     * which takes a new session.
     */
    boolean pace(float pace) {
        if (closed || smallerFor(pace) != smaller) return false;
        rate = Math.min(MAX_PACE, pace);
        Log.i(TAG, "3D: converting at " + rate + " fps now");
        return true;
    }

    interface Ready {
        /**
         * Called on the UI thread once the player may be pointed at the session.
         *
         * @param window what the player takes as its window ("wid")
         */
        void ready(long window, int width, int height);
    }

    /** Starts the converter. Answers through {@code ready}, or through the listener's failed(). */
    void start(Ready ready) {
        worker.post(() -> {
            if (closed) return;
            try {
                frames = ImageReader.newInstance(eyeWidth, eyeHeight, ImageFormat.PRIVATE, 10,
                    HardwareBuffer.USAGE_GPU_SAMPLED_IMAGE | HardwareBuffer.USAGE_GPU_COLOR_OUTPUT);
                converter.start(activity.getApplication(), picture, eyeWidth, eyeHeight, this::frameDone);
                frames.setOnImageAvailableListener(this::submit, worker);
                window = mpvHelper("newGlobalObjectRef", Object.class, frames.getSurface());
                if (window == 0) throw new IllegalStateException("the player cannot be handed the surface");
                ui.post(() -> {
                    if (closed) return;
                    // Nothing to see of it yet: Flutter draws the film over all of the film's
                    // place until it hears that the stereo picture is up.
                    seeThrough(true);
                    ready.ready(window, eyeWidth, eyeHeight);
                    ui.postDelayed(() -> {
                        if (!closed && !firstFrame.get()) fail(new IllegalStateException("no film frame arrived"));
                    }, FIRST_FRAME_TIMEOUT_MS);
                });
            } catch (Throwable e) {
                fail(e);
            }
        });
    }

    /**
     * Whether what is behind the window shows where Flutter draws nothing. Usually it does not:
     * the system takes every pixel of Flutter's surface for solid, as Flutter's Android embedding
     * asks it to. {@link PixelFormat#OPAQUE} is what a surface view starts out with. The window
     * itself needs nothing: PICO OS has every app's window see-through.
     */
    private void seeThrough(boolean yes) {
        flutterSurface.getHolder().setFormat(yes ? PixelFormat.TRANSLUCENT : PixelFormat.OPAQUE);
    }

    /** media_kit's own helper: makes of a surface the number that mpv takes as a window, and frees it. */
    private static long mpvHelper(String method, Class<?> takes, Object argument) throws Exception {
        Method found = Class.forName(MPV_HELPER).getMethod(method, takes);
        Object answer = found.invoke(null, argument);
        return answer instanceof Number ? ((Number) answer).longValue() : 0;
    }

    /** A decoded frame is ready: hand it to the converter, at no more than the pace asked for. */
    private void submit(ImageReader reader) {
        if (closed) return;
        Image image = null;
        int id = 0;
        try {
            image = reader.acquireLatestImage();
            if (image == null) return;
            float rate = this.rate;
            long now = SystemClock.elapsedRealtimeNanos(), period = Math.round(1_000_000_000d / rate);
            if (starved()) {
                image.close();
                fail(new IllegalStateException("the converter has stopped finishing frames"));
                return;
            }
            // Decoders deliver neighbouring frames in bursts, more so at high rates:
            // allow that much jitter while holding the sustained rate.
            long tolerance = rate >= 50 ? period * 5 / 4 : Math.min(11_000_000L, period * 45 / 100);
            if (now + tolerance < nextFrameTime) {
                early++;
                image.close();
                return;
            }
            if (inFlight.size() >= MAX_FRAMES_IN_FLIGHT) {
                dropped++;
                image.close();
                return;
            }
            nextFrameTime = nextFrameTime == 0 || now - nextFrameTime > period * 3 ? now + period : nextFrameTime + period;
            id = ++submitted;
            String metadata = describe(image, rate);
            int imageWidth = image.getWidth(), imageHeight = image.getHeight();
            inFlight.put(id, image);   // stays open until the converter is done with its buffer
            try (HardwareBuffer buffer = image.getHardwareBuffer()) {
                if (converter.submit(id, imageWidth, imageHeight, buffer, completed, rate, metadata) < 0) release(id);
            }
        } catch (Throwable e) {
            if (id == 0) {
                if (image != null) image.close();
            } else {
                release(id);
            }
            fail(e);
        }
    }

    /**
     * Whether the converter has stopped: {@link #STALL_SECONDS} worth of frames have come since
     * it last finished one, because it no longer answers and holds all it may hold, or takes
     * none, or for a reason nobody has seen yet. Worker thread, once for every frame that comes.
     *
     * Counted in frames, not in time. A film that waits for more of itself brings its frames in
     * bursts, and a clock that started over with every gap between them took half a minute to
     * run out when that was tried. A film that is paused brings no frames and is not counted.
     */
    private boolean starved() {
        int done = completed;
        // Until its first frame is done the converter has FIRST_FRAME_TIMEOUT_MS, counted elsewhere.
        if (!firstFrame.get() || done != seenCompleted) {
            seenCompleted = done;
            unanswered = 0;
        }
        return ++unanswered > STALL_SECONDS * rate;
    }

    private static String describe(Image image, float rate) throws Exception {
        Rect crop = image.getCropRect();
        JSONObject data = new JSONObject()
            .put("display_timestamp", image.getTimestamp())
            .put("source_frame_rate", rate)
            .put("transform", 0)
            .put("crop_rect", new JSONObject().put("left", crop.left).put("top", crop.top)
                .put("right", crop.right).put("bottom", crop.bottom));
        int space = image.getDataSpace();
        if (space != DataSpace.DATASPACE_UNKNOWN) {
            int transfer = DataSpace.getTransfer(space);
            String range = transfer == DataSpace.TRANSFER_ST2084 ? "HDR10" : transfer == DataSpace.TRANSFER_HLG ? "HLG" : "SDR";
            data.put("data_space", space).put("hdr", new JSONObject().put("type", range));
        }
        return data.toString();
    }

    /** Called by the converter, on a thread of its own, when a frame's pair is on the picture's surface. */
    private void frameDone(int id) {
        if (deaf) return;
        release(id);
        completed = id;
        if (firstFrame.compareAndSet(false, true)) {
            ui.post(() -> {
                if (closed) return;
                try {
                    stage.show();
                } catch (Exception e) {
                    fail(e);
                    return;
                }
                Log.i(TAG, "3D: the stereo picture is up");
                listener.showing();
            });
        }
    }

    private void release(int id) {
        Image image = inFlight.remove(id);
        if (image != null) image.close();
    }

    /** Reports that 3D cannot go on. Once: what goes wrong after that is the same failure. */
    private void fail(Throwable cause) {
        if (!failed.compareAndSet(false, true)) return;
        Log.w(TAG, "3D playback", cause);
        ui.post(() -> {
            if (!closed) listener.failed(String.valueOf(cause));
        });
    }

    /** Test builds: from now on, behaves as if the converter had stopped answering. */
    void stopHearing() {
        deaf = true;
    }

    /** What the converter has done so far, for measuring. */
    String counts() {
        return "submitted " + submitted + ", completed " + completed + ", ahead of pace " + early + ", dropped " + dropped
            + ", in flight " + inFlight.size();
    }

    /**
     * Frees everything, and then runs {@code done}, if there is one, on the UI thread. Flutter
     * must be drawing the film again, and the player must have been pointed away from
     * {@link #window} or be gone. UI thread.
     */
    void close(Runnable done) {
        end(true, done);
    }

    /**
     * For when the window goes away under a session whose player may still be drawing for it: the
     * player lives in Dart, which outlives the window. Everything is freed but what the player
     * holds on to, and that is kept until {@link #freeAbandoned}. UI thread.
     */
    void abandon() {
        end(false, null);
    }

    /**
     * Frees what abandoned sessions kept. To be called once no player draws for any of them.
     *
     * Done on the worker thread, where a session puts itself on the list once its converter has
     * stopped. Whatever was abandoned before this was called is therefore on the list by the
     * time it is looked at, however long that converter took.
     */
    static void freeAbandoned() {
        worker.post(() -> {
            if (abandoned.isEmpty()) return;
            for (StereoSession session : abandoned) session.freeWindow();
            Log.i(TAG, "3D: freed what abandoned sessions had kept (" + abandoned.size() + ")");
            abandoned.clear();
        });
    }

    private void end(boolean playerLetGo, Runnable done) {
        if (closed) {
            if (done != null) done.run();
            return;
        }
        closed = true;
        seeThrough(false);
        worker.post(() -> {
            try {
                converter.close();
                // One at a time: the converter may be handing a frame back at this moment.
                for (Integer id : inFlight.keySet()) release(id);
                if (playerLetGo) {
                    freeWindow();
                } else if (frames != null) {
                    // A player that finds nowhere to put its frames stops playing: they are thrown away.
                    frames.setOnImageAvailableListener(reader -> {
                        Image image = reader.acquireLatestImage();
                        if (image != null) image.close();
                    }, worker);
                    abandoned.add(this);
                }
                Log.i(TAG, "3D: stopped after " + submitted + " frames (" + early + " ahead of pace, " + dropped
                    + " dropped while the converter was busy)");
            } finally {
                // The converter has let go of the picture's surface by now.
                ui.post(() -> {
                    stage.close();
                    if (done != null) done.run();
                });
            }
        });
    }

    /** Worker thread. */
    private void freeWindow() {
        if (frames != null) frames.close();
        frames = null;
        if (window == 0) return;
        try {
            mpvHelper("deleteGlobalObjectRef", long.class, window);
        } catch (Exception e) {
            Log.w(TAG, "Freeing the player's window", e);
        }
        window = 0;
    }
}
