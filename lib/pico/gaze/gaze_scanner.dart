import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:kazumi/pico/gaze/screen_walk.dart';
import 'package:kazumi/pico/pico.dart';

/// How a target looks while it is looked at. The order is the Android side's (GazeLayer).
enum GazeLook {
  /// A soft plate over the control.
  button,

  /// A fainter plate, for sliders.
  slider,
}

/// One thing on screen that can be picked with the eyes.
class GazeTarget {
  const GazeTarget(this.node, this.rect, this.look);

  final RenderBox node;

  /// In the view's physical pixels, cut down to what is visible.
  final Rect rect;
  final GazeLook look;
}

/// Tells PICO which places on screen can be pressed, so that it lights them up under the eyes.
///
/// The system never says where the eyes are. An app registers the places that can be picked, and
/// the system shows the highlight of the one being looked at. A pinch then arrives as an ordinary
/// tap at that spot.
///
/// The places are found here without help from the widgets: after frames were drawn, a few times
/// a second at most, everything on screen is walked and whatever takes a tap is collected. That
/// covers pages, dialogs and menus alike, also ones upstream adds later.
class GazeScanner {
  GazeScanner._();

  static final instance = GazeScanner._();

  /// Frames come 90 times a second; looking that often would be a waste.
  static const _pause = Duration(milliseconds: 150);

  /// A tap area this much of the window or more is a backdrop or a page, not a button.
  static const _largestShare = 0.4;

  /// Nothing thinner than this, in logical pixels, can be picked by eye anyway.
  static const _thinnest = 8.0;

  /// Numbers per target in the message to Android: id, left, top, right, bottom, look.
  static const _stride = 6;

  final _ids = Expando<int>();
  int _lastId = 0;
  Timer? _timer;
  bool _drawnSinceScan = false;
  Int32List _sent = Int32List(0);

  /// What the last scan found.
  List<GazeTarget> targets = const [];

  /// How long the last scan took.
  Duration lastScan = Duration.zero;

  void start() {
    SchedulerBinding.instance.addPersistentFrameCallback((_) {
      _drawnSinceScan = true;
      _timer ??= Timer(_pause, _update);
    });
  }
  /// Forgets what Android was told, so that it is told everything again. For when the Android
  /// half is new and this half is not.
  void resend() {
    _sent = Int32List(0);
    _drawnSinceScan = true;
    _timer ??= Timer(_pause, _update);
  }


  void _update() {
    _timer = null;
    if (!_drawnSinceScan) return;
    _drawnSinceScan = false;
    final watch = Stopwatch()..start();
    targets = scan();
    lastScan = watch.elapsed;

    final message = Int32List(targets.length * _stride);
    for (var i = 0; i < targets.length; i++) {
      final target = targets[i];
      message
        ..[i * _stride] = _ids[target.node] ??= ++_lastId
        ..[i * _stride + 1] = target.rect.left.floor()
        ..[i * _stride + 2] = target.rect.top.floor()
        ..[i * _stride + 3] = target.rect.right.ceil()
        ..[i * _stride + 4] = target.rect.bottom.ceil()
        ..[i * _stride + 5] = target.look.index;
    }
    if (listEquals(message, _sent)) return;
    _sent = message;
    unawaited(Pico.channel.invokeMethod<void>('gaze.show', message));
  }

  /// Everything on screen that takes a tap, large ones first so that small ones win inside them.
  List<GazeTarget> scan() {
    final view = RendererBinding.instance.renderViews.firstOrNull;
    if (view == null) return const [];
    final candidates = <GazeTarget>[];
    walkScreen(view, (node, toScreen, clip) {
      if (node is! RenderBox || !node.hasSize) return;
      final look = _lookOf(node);
      if (look == null) return;
      final rect = visibleBox(node, toScreen, clip);
      if (!rect.isEmpty) candidates.add(GazeTarget(node, rect, look));
    });
    candidates.sort((a, b) => _area(b.rect).compareTo(_area(a.rect)));

    final scale = view.flutterView.devicePixelRatio;
    final screen = view.flutterView.physicalSize;
    final found = <GazeTarget>[];
    for (final candidate in candidates) {
      final rect = candidate.rect;
      if (rect.shortestSide < _thinnest * scale) continue;
      if (_area(rect) > screen.width * screen.height * _largestShare) continue;
      // A control and the wrapper that gives it its tap have the same box: one target is enough.
      if (found.any((target) => _sameBox(target.rect, rect))) continue;
      if (!_reachable(candidate, view, scale)) continue;
      found.add(candidate);
    }
    return found;
  }

  /// The look for a render object that takes a tap, or null for one that does not.
  static GazeLook? _lookOf(RenderBox node) {
    // GestureDetector.
    if (node is RenderSemanticsGestureHandler) {
      return node.onTap != null || node.onLongPress != null ? GazeLook.button : null;
    }
    // InkWell and what is made of it: buttons, list tiles, menu items. Sliders. Text fields.
    if (node is RenderSemanticsAnnotations) {
      final properties = node.properties;
      if (properties.slider ?? false) return GazeLook.slider;
      if (properties.onTap != null || properties.onLongPress != null) return GazeLook.button;
    }
    return null;
  }

  /// Whether a tap in the target would reach it: nothing in front swallows it.
  static bool _reachable(GazeTarget target, RenderView view, double scale) {
    final rect = target.rect;
    // The middle first. A tap area may have a hole there, so two more places are tried.
    final quarter = Offset(rect.width / 4, 0);
    for (final place in [rect.center, rect.center - quarter, rect.center + quarter]) {
      final result = HitTestResult();
      WidgetsBinding.instance.hitTestInView(result, place / scale, view.flutterView.viewId);
      if (result.path.any((entry) => identical(entry.target, target.node))) return true;
    }
    return false;
  }

  static double _area(Rect rect) => rect.width * rect.height;

  static bool _sameBox(Rect a, Rect b) =>
      (a.left - b.left).abs() < 2 &&
      (a.top - b.top).abs() < 2 &&
      (a.right - b.right).abs() < 2 &&
      (a.bottom - b.bottom).abs() < 2;
}
