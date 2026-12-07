package com.example.kazumi.pico;

import android.app.Activity;
import android.os.Build;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import androidx.annotation.RequiresApi;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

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

    public PicoBridge(Activity activity, FlutterEngine engine) {
        this.activity = activity;
        channel = new MethodChannel(engine.getDartExecutor().getBinaryMessenger(), CHANNEL);
        channel.setMethodCallHandler(this);
    }

    /** To be called when the activity goes away. */
    public void dispose() {
        channel.setMethodCallHandler(null);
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
            case "gaze.show":
                gazeLayer().show((int[]) call.arguments);
                result.success(null);
                break;
            case "gaze.alwaysVisible":
                gazeLayer().alwaysVisible((Boolean) call.arguments);
                result.success(null);
                break;
            default:
                result.notImplemented();
        }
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
}
