import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:kazumi/pico/gaze/gaze_look.dart';
import 'package:kazumi/pico/gaze/gaze_region.dart';
import 'package:kazumi/pico/gaze/screen_walk.dart';
import 'package:kazumi/pico/pico.dart';

/// One thing on screen that can be picked with the eyes.
class GazeTarget {
  const GazeTarget(this.node, this.rect, this.look, {this.colour = 0, this.size = 0});

  final RenderBox node;

  /// In the view's physical pixels, cut down to what is visible.
  final Rect rect;
  final GazeLook look;

  /// For a look drawn in a colour of the app's: 0xAARRGGBB. Otherwise 0.
  final int colour;

  /// For a look with a length of its own, in physical pixels. Otherwise 0.
  final int size;
}

/// Tells PICO which places on screen can be pressed, so that it lights them up under the eyes.
///
/// The system never says where the eyes are. An app registers the places that can be picked, and
/// the system shows the highlight of the one being looked at. A pinch then arrives as an ordinary
/// tap at that spot.
///
/// The places are found here without help from the widgets: after frames were drawn, a few times
/// a second at most, everything on screen is walked and whatever takes a tap is collected. That
/// covers pages, dialogs and menus alike, also ones upstream adds later. A [PicoGazeRegion] adds
/// a place with a highlight of its own.
class GazeScanner {
  GazeScanner._();

  static final instance = GazeScanner._();

  /// Frames come 90 times a second; looking that often would be a waste.
  static const _pause = Duration(milliseconds: 150);

  /// A tap area this much of the window or more is a backdrop or a page, not a button.
  static const _largestShare = 0.4;

  /// Nothing thinner than this, in logical pixels, can be picked by eye anyway.
  static const _thinnest = 8.0;

  /// The side of Material's smallest tap area, in logical pixels.
  static const _tapSize = 48.0;

  /// Numbers per target in the message to Android: id, left, top, right, bottom, look, colour, size.
  static const _stride = 8;

  final _ids = Expando<int>();
  final _margins = Expando<({Rect drawn, Rect tapped})>();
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
        ..[i * _stride + 5] = target.look.index
        ..[i * _stride + 6] = target.colour
        ..[i * _stride + 7] = target.size;
    }
    if (listEquals(message, _sent)) return;
    _sent = message;
    unawaited(Pico.channel.invokeMethod<void>('gaze.show', message));
  }

  /// Everything on screen that takes a tap, large ones first so that small ones win inside them.
  List<GazeTarget> scan() {
    final view = RendererBinding.instance.renderViews.firstOrNull;
    if (view == null) return const [];
    final scale = view.flutterView.devicePixelRatio;
    final candidates = <GazeTarget>[];
    // How many physical pixels one of a candidate's own logical pixels is drawn as: the screen's
    // pixel ratio, times whatever enlarges the control.
    final drawnScale = <RenderBox, double>{};
    final selectableText = <Rect>[];
    walkScreen(view, (node, toScreen, clip) {
      if (node is! RenderBox || !node.hasSize) return;
      if (node is RenderEditable && node.readOnly) selectableText.add(visibleBox(node, toScreen, clip));
      final look = _lookOf(node);
      if (look == null) return;
      final rect = visibleBox(node, toScreen, clip);
      if (rect.isEmpty) return;
      final drawn = drawnScale[node] = toScreen.getMaxScaleOnAxis();
      candidates.add(node is RenderGazeRegion
          ? GazeTarget(node, rect, look, colour: node.colour.toARGB32(), size: (node.lookSize * drawn).round())
          : GazeTarget(node, rect, look));
    });
    candidates.sort((a, b) => _area(b.rect).compareTo(_area(a.rect)));

    final screen = view.flutterView.physicalSize;
    final found = <GazeTarget>[];
    for (final candidate in candidates) {
      final rect = candidate.rect;
      if (rect.shortestSide < _thinnest * scale) continue;
      if (_area(rect) > screen.width * screen.height * _largestShare) continue;
      // Text that can be selected takes taps for that, and a pinch has no use for it: a
      // paragraph is not a button.
      if (selectableText.any((text) => _sameBox(text, rect))) continue;
      if (!_hits(candidate.node, rect.center, view, scale) && !_reachable(candidate, view, scale)) continue;
      final target = _withTapMargin(candidate, view, scale, drawnScale[candidate.node]!);
      // A control and the wrapper that gives it its tap have the same box: one target is enough.
      if (found.any((other) => _sameBox(other.rect, target.rect))) continue;
      found.add(target);
    }
    return found;
  }

  /// The look for a render object that can be picked, or null for one that cannot.
  static GazeLook? _lookOf(RenderBox node) {
    if (node is RenderGazeRegion) return node.look;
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
  ///
  /// The middle is tried by the caller. A tap area may have a hole there, so two more places are
  /// tried here.
  static bool _reachable(GazeTarget target, RenderView view, double scale) {
    final rect = target.rect;
    final quarter = Offset(rect.width / 4, 0);
    return _hits(target.node, rect.center - quarter, view, scale) ||
        _hits(target.node, rect.center + quarter, view, scale);
  }

  /// Whether a tap at [place], in physical pixels, reaches [node].
  static bool _hits(RenderBox node, Offset place, RenderView view, double scale) {
    final result = HitTestResult();
    WidgetsBinding.instance.hitTestInView(result, place / scale, view.flutterView.viewId);
    return result.path.any((entry) => identical(entry.target, node));
  }

  /// The target with the margin Material gives a small control around what it draws: an icon
  /// button is drawn 40 pixels wide and answers a tap within 48. The highlight should cover
  /// what answers a pinch, so the box grows to [_tapSize] on each side where a tap out there
  /// does reach the control.
  ///
  /// Finding that out takes four taps tried per control, so the answer is kept for as long as
  /// the control stays where it is.
  ///
  /// [drawn] is how many physical pixels one of the control's logical pixels takes on screen.
  GazeTarget _withTapMargin(GazeTarget target, RenderView view, double scale, double drawn) {
    final rect = target.rect;
    final size = _tapSize * drawn;
    if (rect.width >= size && rect.height >= size) return target;
    final known = _margins[target.node];
    final Rect box;
    if (known != null && known.drawn == rect) {
      box = known.tapped;
    } else {
      final grown = Rect.fromCenter(
        center: rect.center,
        width: rect.width < size ? size : rect.width,
        height: rect.height < size ? size : rect.height,
      );
      final edges = [
        if (grown.width > rect.width) ...[
          Offset(grown.left + 1, rect.center.dy),
          Offset(grown.right - 1, rect.center.dy),
        ],
        if (grown.height > rect.height) ...[
          Offset(rect.center.dx, grown.top + 1),
          Offset(rect.center.dx, grown.bottom - 1),
        ],
      ];
      box = edges.every((place) => _hits(target.node, place, view, scale)) ? grown : rect;
      _margins[target.node] = (drawn: rect, tapped: box);
    }
    return GazeTarget(target.node, box, target.look, colour: target.colour, size: target.size);
  }

  static double _area(Rect rect) => rect.width * rect.height;

  static bool _sameBox(Rect a, Rect b) =>
      (a.left - b.left).abs() < 2 &&
      (a.top - b.top).abs() < 2 &&
      (a.right - b.right).abs() < 2 &&
      (a.bottom - b.bottom).abs() < 2;
}
