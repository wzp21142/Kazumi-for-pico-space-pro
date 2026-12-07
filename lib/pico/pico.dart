import 'dart:io';

import 'package:flutter/services.dart';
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
  }
}
