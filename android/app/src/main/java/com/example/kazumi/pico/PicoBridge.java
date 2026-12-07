package com.example.kazumi.pico;

import android.app.Activity;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.SharedPreferences;
import android.os.Build;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import androidx.annotation.RequiresApi;
import androidx.core.content.ContextCompat;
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

    private final Activity activity;
    private final MethodChannel channel;
    private GazeLayer gaze;
    private BroadcastReceiver debugCommands;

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
        if (gaze != null && gaze.getParent() instanceof ViewGroup) ((ViewGroup) gaze.getParent()).removeView(gaze);
        gaze = null;
    }

    @Override
    public void onMethodCall(MethodCall call, MethodChannel.Result result) {
        if (call.method.equals("available")) {
            result.success(PicoViews.available());
        } else if (!PicoViews.available() || Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            result.notImplemented();
        } else {
            onPico(call, result);
        }
    }

    @RequiresApi(Build.VERSION_CODES.Q)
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
            case "debug.listen":
                listenForDebugCommands();
                result.success(null);
                break;
            case "debug.picture":
                DebugPicture.save(activity, (String) call.arguments, result);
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
