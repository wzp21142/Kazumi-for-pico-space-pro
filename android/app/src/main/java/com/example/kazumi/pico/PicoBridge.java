package com.example.kazumi.pico;

import android.app.Activity;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.SharedPreferences;
import android.graphics.Rect;
import android.os.Build;
import android.util.Log;
import android.view.SurfaceView;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import androidx.annotation.RequiresApi;
import androidx.core.content.ContextCompat;
import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import java.util.HashMap;
import java.util.Map;

/**
 * The Android half of the PICO additions. The Dart half is lib/pico; the two talk over one
 * method channel, and this class does nothing until Dart asks.
 *
 * Dart asks for nothing but "available" unless that answers true, which it does on PICO OS 6 only.
 */
public final class PicoBridge implements MethodChannel.MethodCallHandler {
    private static final String CHANNEL = "io.github.wzp21142.kazumi.pico";
    private static final String TAG = "KazumiPico";

    private final Activity activity;
    private final MethodChannel channel;
    private GazeLayer gaze;
    private BroadcastReceiver debugCommands;
    private StereoSession stereo;
    private MethodChannel.Result stereoStarting;

    public PicoBridge(Activity activity, FlutterEngine engine) {
        this.activity = activity;
        channel = new MethodChannel(engine.getDartExecutor().getBinaryMessenger(), CHANNEL);
        channel.setMethodCallHandler(this);
        // The audio service keeps the engine, and with it Dart, alive when the activity goes away.
        // A new activity then meets a Dart side that set itself up long ago and has to be told.
        channel.invokeMethod("attached", null);
    }

    /** To be called when the activity goes away. */
    public void dispose() {
        channel.setMethodCallHandler(null);
        if (debugCommands != null) activity.unregisterReceiver(debugCommands);
        debugCommands = null;
        // Dart, which outlives the activity, has not pointed the player away from the session yet.
        if (stereo != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) stereo.abandon();
        stereo = null;
        // Dart would wait for this answer for ever, and could start nothing else meanwhile.
        if (stereoStarting != null) stereoStarting.error("gone", "the window went away", null);
        stereoStarting = null;
        if (gaze != null && gaze.getParent() instanceof ViewGroup) ((ViewGroup) gaze.getParent()).removeView(gaze);
        gaze = null;
    }

    @Override
    public void onMethodCall(MethodCall call, MethodChannel.Result result) {
        if (call.method.equals("available")) {
            result.success(PicoViews.available());
        } else if (!PicoViews.available() || Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            result.notImplemented();
        } else {
            onPico(call, result);
        }
    }

    @RequiresApi(Build.VERSION_CODES.TIRAMISU)
    private void onPico(MethodCall call, MethodChannel.Result result) {
        switch (call.method) {
            case "once":
                result.success(firstTime((String) call.arguments));
                break;
            case "gaze.show":
                gazeLayer().show((int[]) call.arguments);
                result.success(null);
                break;
            case "gaze.alwaysVisible":
                gazeLayer().alwaysVisible((Boolean) call.arguments);
                result.success(null);
                break;
            case "stereo.possible":
                // The stereo picture is seen through the surface Flutter draws to, which only a
                // surface view of its own has.
                result.success(StereoSession.possible(activity) && flutterSurface() != null);
                break;
            case "stereo.start":
                startStereo(call, result);
                break;
            case "stereo.pace":
                result.success(stereo != null && stereo.pace(((Number) call.arguments).floatValue()));
                break;
            case "stereo.stop":
                stopStereo(() -> result.success(null));
                break;
            case "debug.listen":
                listenForDebugCommands();
                result.success(null);
                break;
            case "debug.picture":
                DebugPicture.save(activity, (String) call.arguments, result);
                break;
            case "debug.stereo":
                if (stereo != null && "stall".equals(call.arguments)) stereo.stopHearing();
                result.success(stereo == null ? "no 3D session" : stereo.counts());
                break;
            case "scale.get":
                result.success((double) PicoScale.get(activity));
                break;
            case "scale.set":
                PicoScale.set(activity, ((Number) call.arguments).floatValue());
                result.success(null);
                // After the answer has gone out: the scale is read when an activity is made.
                activity.getWindow().getDecorView().postDelayed(activity::recreate, 300);
                break;
            default:
                result.notImplemented();
        }
    }

    /**
     * True the first time it is asked about {@code what} on this installation, false ever after.
     * For things Dart does once, such as choosing a default the user may later change.
     */
    private boolean firstTime(String what) {
        SharedPreferences done = activity.getSharedPreferences("pico", Context.MODE_PRIVATE);
        String key = "once." + what;
        if (done.getBoolean(key, false)) return false;
        done.edit().putBoolean(key, true).apply();
        return true;
    }

    private View flutterView() {
        return activity.findViewById(FlutterActivity.FLUTTER_VIEW_ID);
    }

    /** The view Flutter draws to, or null where the activity has it draw to another kind of view. */
    private SurfaceView flutterSurface() {
        return PicoViews.find(flutterView(), SurfaceView.class);
    }

    /** The highlights go in a view of their own, laid over the Flutter view. */
    @RequiresApi(Build.VERSION_CODES.Q)
    private GazeLayer gazeLayer() {
        if (gaze == null) {
            gaze = new GazeLayer(activity);
            activity.addContentView(gaze, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        }
        return gaze;
    }

    // ---------- 3D ----------

    /**
     * Sets a 3D session up for the film at left, top, right, bottom of the Flutter view, which the
     * player draws width by height large and of which rate frames a second are to be converted.
     * Answers with the window to point the player at and the size to draw there, or with an error
     * when there will be no 3D: "gone" when the window went away meanwhile, "no_3d" otherwise.
     *
     * After the answer Dart is told "stereo.showing" once the stereo picture is up behind the
     * window, which is when it stops drawing the film itself, or "stereo.failed". Both come with
     * the number Dart gave the session ("run"), so that word from a session that has ended
     * meanwhile is not taken for word from the next. Dart says "stereo.stop" once it draws the
     * film again.
     */
    @RequiresApi(Build.VERSION_CODES.TIRAMISU)
    private void startStereo(MethodCall call, MethodChannel.Result result) {
        // What an earlier session still has to free is freed before this one starts anything:
        // sessions do both on the one worker thread, in the order they were asked.
        stopStereo(null);
        try {
            int run = number(call, "run");
            Rect film = new Rect(number(call, "left"), number(call, "top"), number(call, "right"), number(call, "bottom"));
            StereoSession[] made = new StereoSession[1];
            made[0] = new StereoSession(activity, flutterView(), flutterSurface(), film, number(call, "width"),
                number(call, "height"), ((Number) call.argument("rate")).floatValue(), new StereoSession.Listener() {
                    @Override
                    public void showing() {
                        if (stereo == made[0]) channel.invokeMethod("stereo.showing", run);
                    }

                    @Override
                    public void failed(String why) {
                        if (stereo != made[0]) return;
                        if (stereoStarting != null) {
                            stereoStarting.error("no_3d", why, null);
                            stereoStarting = null;
                            stopStereo(null);
                        } else {
                            Map<String, Object> report = new HashMap<>();
                            report.put("run", run);
                            report.put("why", why);
                            channel.invokeMethod("stereo.failed", report);
                        }
                    }
                });
            stereo = made[0];
            stereoStarting = result;
            stereo.start((window, width, height) -> {
                if (stereo != made[0] || stereoStarting == null) return;
                Map<String, Object> answer = new HashMap<>();
                answer.put("window", window);
                answer.put("width", width);
                answer.put("height", height);
                stereoStarting.success(answer);
                stereoStarting = null;
            });
        } catch (Throwable e) {
            // Whatever it is, PICO's side of this is not as this app knows it: no 3D, nothing else.
            Log.w(TAG, "Setting 3D up", e);
            stereoStarting = null;
            stopStereo(null);
            result.error("no_3d", String.valueOf(e), null);
        }
    }

    private static int number(MethodCall call, String name) {
        return ((Number) call.argument(name)).intValue();
    }

    /**
     * Ends the session, if there is one, and runs {@code done}, if there is one, when all of it
     * is freed. Dart asks for this once the player draws elsewhere again or is gone, which is
     * also when what an earlier window's session left behind can be freed.
     */
    @RequiresApi(Build.VERSION_CODES.TIRAMISU)
    private void stopStereo(Runnable done) {
        StereoSession.freeAbandoned();
        StereoSession session = stereo;
        stereo = null;
        if (stereoStarting != null) stereoStarting.error("no_3d", "stopped", null);
        stereoStarting = null;
        if (session != null) {
            session.close(done);
        } else if (done != null) {
            done.run();
        }
    }

    /**
     * Test builds only (Dart asks for it): hands commands from the adb shell to Dart and gives its
     * answer back, so that the app can be driven and inspected without wearing the headset.
     *
     *   adb shell am broadcast -a PACKAGE.DEBUG --es method METHOD [--es arg ARG]
     *
     * Only senders holding android.permission.DUMP are heard, which the adb shell does and apps do not.
     */
    private void listenForDebugCommands() {
        if (debugCommands != null) return;
        debugCommands = new BroadcastReceiver() {
            @Override
            public void onReceive(Context context, Intent intent) {
                PendingResult pending = goAsync();
                Map<String, String> command = new HashMap<>();
                command.put("method", intent.getStringExtra("method"));
                command.put("arg", intent.getStringExtra("arg"));
                channel.invokeMethod("debug", command, new MethodChannel.Result() {
                    @Override
                    public void success(Object answer) {
                        finish(String.valueOf(answer));
                    }

                    @Override
                    public void error(String code, String message, Object details) {
                        finish("error: " + message);
                    }

                    @Override
                    public void notImplemented() {
                        finish("error: Dart does not take debug commands");
                    }

                    private void finish(String answer) {
                        pending.setResultData(answer);
                        pending.finish();
                    }
                });
            }
        };
        ContextCompat.registerReceiver(activity, debugCommands,
            new IntentFilter(activity.getPackageName() + ".DEBUG"), android.Manifest.permission.DUMP, null,
            ContextCompat.RECEIVER_EXPORTED);
    }
}
