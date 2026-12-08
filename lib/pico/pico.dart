import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:kazumi/pico/debug/debug_commands.dart';
import 'package:kazumi/pico/gaze/gaze_scanner.dart';
import 'package:kazumi/pico/stereo/pico_stereo.dart';
import 'package:kazumi/services/storage/storage.dart';

export 'package:kazumi/pico/pico_tuning.dart';

/// What this fork adds for PICO OS 6. The Android half is the `pico` package next to MainActivity.
abstract final class Pico {
  static const channel = MethodChannel('io.github.wzp21142.kazumi.pico');

  /// Whether the app runs on a PICO headset with the spatial view system.
  ///
  /// False anywhere else, and there nothing in lib/pico does anything: the app is upstream Kazumi.
  static bool get available => _available;
  static bool _available = false;

  /// To be awaited once, before the app is built.
  static Future<void> init() async {
    if (!Platform.isAndroid) return;
    try {
      _available = await channel.invokeMethod<bool>('available') ?? false;
    } on MissingPluginException {
      return;
    }
    if (!_available) return;
    channel.setMethodCallHandler(_onCall);
    GazeScanner.instance.start();
    await PicoStereo.instance.ask();
    // Test builds can be driven from a PC. See [DebugCommands].
    if (!kReleaseMode) {
      DebugCommands.serve();
      await channel.invokeMethod<void>('debug.listen');
    }
  }

  /// To be awaited once the settings can be read. Sets what this fork wants different from
  /// upstream the first time it runs, and leaves what the user chooses afterwards alone.
  ///
  /// Only for settings that nothing ever puts back to their defaults. One that 恢复默认 covers
  /// has its PICO default in the settings' registry instead (SettingsKeys), so that the first
  /// run and a reset come to the same.
  static Future<void> applyDefaults() async {
    if (!_available) return;
    // Upstream follows the system's light or dark, and PICO reports light. A light page glares
    // in a headset.
    if (await channel.invokeMethod<bool>('once', 'dark theme') ?? false) {
      await GStorage.putSetting(SettingsKeys.themeMode, 'dark');
    }
  }

  static Future<Object?> _onCall(MethodCall call) async {
    switch (call.method) {
      // A new activity. The audio service keeps this isolate alive when the window is closed, and
      // the Android half that comes with the next window starts out knowing nothing.
      case 'attached':
        GazeScanner.instance.resend();
        // What the old window showed in 3D went with it.
        PicoStereo.instance.onGone();
        await PicoStereo.instance.ask();
        if (!kReleaseMode) await channel.invokeMethod<void>('debug.listen');
        return null;
      case 'stereo.showing':
        PicoStereo.instance.onShowing(call.arguments as int);
        return null;
      case 'stereo.failed':
        final report = (call.arguments as Map).cast<String, Object?>();
        PicoStereo.instance.onFailed(report['run']! as int, '${report['why']}');
        return null;
      case 'debug' when !kReleaseMode:
        final command = (call.arguments as Map).cast<String, String?>();
        try {
          return await DebugCommands.run(command['method'] ?? '', command['arg'] ?? '');
        } catch (error) {
          return 'error: $error';
        }
      default:
        throw MissingPluginException();
    }
  }
}
