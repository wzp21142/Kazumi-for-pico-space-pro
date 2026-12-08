package com.example.kazumi.pico;

import android.app.Application;
import android.content.ContentProvider;
import android.content.ContentValues;
import android.content.Context;
import android.content.SharedPreferences;
import android.content.pm.PackageInfo;
import android.database.Cursor;
import android.net.Uri;
import android.os.Build;
import android.os.SystemClock;
import android.util.Log;

/**
 * Starts PICO's Spatial SDK for the 3D mode when the app's process starts.
 *
 * It has to be this early. The system announces the app's window to the process once, before the
 * first activity is created, and an SDK that starts after that never learns of the window and
 * cannot put anything into it. Android creates an app's content providers before anything else of
 * the app runs, which is the one place early enough that needs no application class of our own.
 *
 * The SDK is not ours and is loaded from another app, so its start is guarded: a start that did
 * not come back, twice in a row with the same player on the same system, is not tried again until
 * one of the two changes. The app then runs without 3D instead of not starting at all.
 *
 * This is a content provider in name only: it holds no data and answers no queries.
 */
public final class PicoStartup extends ContentProvider {
    private static final String TAG = "KazumiPico";
    private static final String UNFINISHED = "3d.unfinished";

    @Override
    public boolean onCreate() {
        Context context = getContext();
        if (context == null || !PicoViews.available() || !PicoViews.canMeasure()) return true;
        Application app = (Application) context.getApplicationContext();
        if (app == null) return true;
        PackageInfo player = PicoPlayerApp.installed(app);
        if (player == null) return true;

        // What a start depends on: this very player on this very system.
        String versions = player.getLongVersionCode() + "/" + player.lastUpdateTime + "/" + Build.FINGERPRINT;
        SharedPreferences state = app.getSharedPreferences("pico", Context.MODE_PRIVATE);
        String[] unfinished = state.getString(UNFINISHED, "").split("\\|");
        int attempts = unfinished.length == 2 && unfinished[0].equals(versions) ? Integer.parseInt(unfinished[1]) : 0;
        if (attempts >= 2) {
            Log.i(TAG, "3D stays off: the Spatial SDK took the app down twice when it was started");
            return true;
        }
        // Written out before the start, so that it is there if the start takes the process down.
        state.edit().putString(UNFINISHED, versions + "|" + (attempts + 1)).commit();
        long start = SystemClock.elapsedRealtime();
        try {
            StereoStage.prepare(app);
            Log.i(TAG, "3D: the Spatial SDK started in " + (SystemClock.elapsedRealtime() - start) + " ms");
        } catch (Throwable e) {
            // The player's SDK is not the one this app knows: there is no 3D, and nothing else changes.
            Log.i(TAG, "3D stays off, the Spatial SDK did not start: " + e);
        }
        state.edit().remove(UNFINISHED).apply();
        return true;
    }

    @Override
    public Cursor query(Uri uri, String[] projection, String selection, String[] arguments, String order) {
        return null;
    }

    @Override
    public String getType(Uri uri) {
        return null;
    }

    @Override
    public Uri insert(Uri uri, ContentValues values) {
        return null;
    }

    @Override
    public int delete(Uri uri, String selection, String[] arguments) {
        return 0;
    }

    @Override
    public int update(Uri uri, ContentValues values, String selection, String[] arguments) {
        return 0;
    }
}
