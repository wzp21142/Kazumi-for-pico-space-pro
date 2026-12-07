package com.example.kazumi.pico;

import android.content.Context;
import android.content.res.Configuration;

/**
 * Draws the whole app larger on PICO.
 *
 * Material sizes controls for fingertips: 48 dp for a button. Eyes aim less exactly, and PICO's
 * design guide asks for 56 dp. Flutter takes its pixel ratio from the display density of the
 * activity it is shown in, so raising that for this one activity scales every page, dialog and menu
 * alike, with nothing to change in the pages themselves.
 */
public final class PicoScale {
    /** 48 dp becomes 57.6 dp. */
    private static final float DEFAULT = 1.2f;
    private static final float SMALLEST = 0.8f, LARGEST = 2f;
    private static final String PREFERENCES = "pico", KEY = "ui_scale";

    private PicoScale() {}

    /** For Activity.attachBaseContext: the context to attach. On PICO it is scaled, elsewhere it is {@code base}. */
    public static Context wrap(Context base) {
        if (!PicoViews.available()) return base;
        Configuration scaled = new Configuration();
        scaled.densityDpi = Math.round(base.getResources().getConfiguration().densityDpi * get(base));
        return base.createConfigurationContext(scaled);
    }

    static float get(Context context) {
        return context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE).getFloat(KEY, DEFAULT);
    }

    /** Test builds: a scale to try. It applies when the activity is made anew. */
    static void set(Context context, float scale) {
        float within = Math.max(SMALLEST, Math.min(LARGEST, scale));
        context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE).edit().putFloat(KEY, within).apply();
    }
}
