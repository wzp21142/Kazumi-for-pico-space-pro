package com.example.kazumi.pico;

import android.app.Application;
import android.content.Context;
import android.content.ContextWrapper;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.content.res.AssetManager;
import dalvik.system.PathClassLoader;
import java.io.File;

/**
 * PICO's own video player, used as a library.
 *
 * Two things the 3D mode needs come with that app and with nothing else: the classes of PICO's
 * Spatial SDK and the 2D-to-3D converter with its models. They are loaded from the player as it is
 * installed on the headset, into a class loader of their own. Nothing is copied out of the player,
 * its process is not involved, and this app bundles none of it: without the player there is no 3D.
 */
final class PicoPlayerApp {
    private static final String PACKAGE = "com.picoxr.videoplayer";
    private static ClassLoader classes;

    private PicoPlayerApp() {}

    /** The player as it is installed, or null when there is none. */
    static PackageInfo installed(Context context) {
        try {
            return context.getPackageManager().getPackageInfo(PACKAGE, 0);
        } catch (PackageManager.NameNotFoundException e) {
            return null;
        }
    }

    /**
     * The player's classes. They see the system's classes and, of this app, nothing they do not ask
     * for by name: this app brings other versions of the libraries the player was built with, so
     * the player's own come first. This app's code is on the path because the Spatial SDK looks up
     * the activity it is to work in by its class name.
     */
    static synchronized ClassLoader classes(Context context) throws PackageManager.NameNotFoundException {
        if (classes == null) {
            ApplicationInfo player = context.getPackageManager().getApplicationInfo(PACKAGE, 0);
            StringBuilder code = new StringBuilder();
            for (ApplicationInfo app : new ApplicationInfo[] {player, context.getApplicationInfo()}) {
                if (code.length() > 0) code.append(File.pathSeparator);
                code.append(app.sourceDir);
                if (app.splitSourceDirs != null) {
                    for (String split : app.splitSourceDirs) code.append(File.pathSeparator).append(split);
                }
            }
            String libraries = player.nativeLibraryDir + File.pathSeparator + player.sourceDir + "!/lib/arm64-v8a";
            classes = new PathClassLoader(code.toString(), libraries, Context.class.getClassLoader());
        }
        return classes;
    }

    /** A context whose assets are the player's, which is where the converter looks for its models. */
    static Context assets(Application app) throws PackageManager.NameNotFoundException {
        ApplicationInfo player = app.getPackageManager().getApplicationInfo(PACKAGE, 0);
        AssetManager assets = app.getPackageManager().getResourcesForApplication(player).getAssets();
        return new ContextWrapper(app) {
            @Override
            public AssetManager getAssets() {
                return assets;
            }
        };
    }
}
