import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:kazumi/pico/debug/debug_commands.dart';
import 'package:kazumi/pico/gaze/gaze_scanner.dart';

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
    GazeScanner.instance.start();
    if (!kReleaseMode) await _takeDebugCommands();
  }

  /// Test builds can be driven over adb. See [DebugCommands].
  static Future<void> _takeDebugCommands() async {
    channel.setMethodCallHandler((call) async {
      if (call.method != 'debug') throw MissingPluginException();
      final command = (call.arguments as Map).cast<String, String?>();
      try {
        return await DebugCommands.run(command['method'] ?? '', command['arg'] ?? '');
      } catch (error) {
        return 'error: $error';
      }
    });
    await channel.invokeMethod<void>('debug.listen');
  }
}
