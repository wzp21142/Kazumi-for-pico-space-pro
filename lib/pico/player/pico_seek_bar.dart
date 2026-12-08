import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:kazumi/pico/gaze/gaze_region.dart';
import 'package:kazumi/pico/pico_tuning.dart';
import 'package:kazumi/pico/player/pico_control_style.dart';
import 'package:kazumi/pico/stereo/pico_stereo.dart';
import 'package:kazumi/utils/format.dart';

const _rowHeight = 44.0;
const _dotRadius = 7.5;
const _grownDotRadius = 11.5;
const _barHeight = 5.0;
const _labelGap = 14.0;
const _bubbleLift = 25.0;
const _labelStyle = TextStyle(
  color: Colors.white,
  fontSize: 13,
  fontFeatures: [FontFeature.tabularFigures()],
);

/// The player's progress bar on PICO: the time played, a line with a dot, the film's length.
///
/// Only the dot takes hold. It is the bar's one gaze target, it grows while it is looked at, and
/// a pinch that starts on it drags it; the hand's travel moves it [PicoTuning.dragGain] times as
/// far. The rest of the line shows progress and does nothing, so a pinch that misses a button
/// nearby cannot move the film.
///
/// The callbacks are those of upstream's PlayerProgressBar: every [onDragStart] is followed by
/// exactly one [onDragEnd], also when the bar is removed mid-drag.
class PicoSeekBar extends StatefulWidget {
  const PicoSeekBar({
    super.key,
    required this.progress,
    required this.buffered,
    required this.total,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
  });

  final Duration progress;
  final Duration buffered;
  final Duration total;
  final VoidCallback onDragStart;
  final ValueChanged<Duration> onDragUpdate;
  final void Function(bool cancelled) onDragEnd;

  @override
  State<PicoSeekBar> createState() => _PicoSeekBarState();
}

class _PicoSeekBarState extends State<PicoSeekBar> {
  /// Where the dot is while a pinch drags it, as a share of the line. Null otherwise.
  double? _held;
  double _heldFrom = 0;
  double _grabbedAt = 0;

  /// Whether the pinch has moved far enough to count as a drag. A pinch that only lands on the
  /// dot and lets go changes nothing.
  bool _dragging = false;

  bool get _seekable => widget.total > Duration.zero;

  double _fractionOf(Duration value) =>
      _seekable ? (value.inMilliseconds / widget.total.inMilliseconds).clamp(0.0, 1.0) : 0;

  Duration _timeAt(double fraction) =>
      Duration(milliseconds: (widget.total.inMilliseconds * fraction.clamp(0.0, 1.0)).round());

  /// How far along the bar a place on screen is, in the bar's own pixels. The bar may be drawn
  /// larger than it is laid out, and the dot has to keep its pace with the hand on screen.
  double _along(Offset place) => (context.findRenderObject()! as RenderBox).globalToLocal(place).dx;

  @override
  void dispose() {
    // The recognizer goes away without reporting an end, and disposal runs inside a frame, so
    // the drag is closed right after it.
    if (_dragging) {
      final onDragEnd = widget.onDragEnd;
      scheduleMicrotask(() => onDragEnd(true));
    }
    super.dispose();
  }

  void _grab(DragStartDetails details) {
    _heldFrom = _fractionOf(widget.progress);
    _grabbedAt = _along(details.globalPosition);
  }

  void _move(DragUpdateDetails details, double lineLength) {
    if (!_seekable || lineLength <= 0) return;
    final at = _along(details.globalPosition);
    if (!_dragging) {
      if ((at - _grabbedAt).abs() < kTouchSlop) return;
      _dragging = true;
      // The dot starts from where it is, not a slop's width away.
      _grabbedAt = at;
      widget.onDragStart();
    }
    final fraction = (_heldFrom + (at - _grabbedAt) * PicoTuning.dragGain / lineLength).clamp(0.0, 1.0);
    setState(() => _held = fraction);
    widget.onDragUpdate(_timeAt(fraction));
  }

  void _release({required bool cancelled}) {
    if (!_dragging) return;
    _dragging = false;
    setState(() => _held = null);
    widget.onDragEnd(cancelled || !_seekable);
  }

  @override
  Widget build(BuildContext context) {
    final textScaler = MediaQuery.textScalerOf(context);
    final colour = picoAccent(context);
    final grabWidth = PicoTuning.seekGrabWidth;
    // Both labels take the width of the film's length, the longer one, so that the line stays
    // put while the time played counts up.
    final total = durationToString(widget.total);
    final label = _layout(total, textScaler);
    final inset = label.width + _labelGap;
    label.dispose();
    final held = _held;
    final fraction = held ?? _fractionOf(widget.progress);
    final position = durationToString(held == null ? widget.progress : _timeAt(held));

    return LayoutBuilder(builder: (context, constraints) {
      final line = _Line(width: constraints.maxWidth, inset: inset);
      return SizedBox(
        width: line.width,
        height: _rowHeight,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _SeekBarPainter(
                    line: line,
                    fraction: fraction,
                    buffered: _fractionOf(widget.buffered),
                    held: held != null,
                    colour: colour,
                    textScaler: textScaler,
                    position: position,
                    total: total,
                  ),
                ),
              ),
            ),
            // The dot comes before the bubble, which comes and goes: a child that appeared in front
            // of the dot would move it to another place in the list, and it would be built anew in
            // the middle of the drag that made the bubble appear.
            if (!line.isEmpty)
              Positioned(
                left: line.xAt(fraction) - grabWidth / 2,
                top: 0,
                width: grabWidth,
                height: _rowHeight,
                child: PicoGazeRegion.thumb(
                  colour: colour,
                  radius: _grownDotRadius,
                  // A held dot is drawn grown by the bar itself.
                  enabled: _seekable && held == null,
                  child: Semantics(
                    label: '播放进度',
                    value: '$position / $total',
                    excludeSemantics: true,
                    child: RawGestureDetector(
                      behavior: HitTestBehavior.opaque,
                      excludeFromSemantics: true,
                      gestures: {
                        _GrabRecognizer: GestureRecognizerFactoryWithHandlers<_GrabRecognizer>(
                          _GrabRecognizer.new,
                          (recognizer) => recognizer
                            ..onStart = _grab
                            ..onUpdate = ((details) => _move(details, line.length))
                            ..onEnd = ((_) => _release(cancelled: recognizer.cancelled)),
                        ),
                      },
                    ),
                  ),
                ),
              ),
            if (held != null && !line.isEmpty)
              Positioned(
                left: line.xAt(fraction),
                bottom: _rowHeight / 2 + _bubbleLift,
                child: FractionalTranslation(
                  translation: const Offset(-0.5, 0),
                  child: _TimeBubble(position),
                ),
              ),
          ],
        ),
      );
    });
  }
}

TextPainter _layout(String text, TextScaler textScaler) => TextPainter(
      text: TextSpan(text: text, style: _labelStyle),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
    )..layout();

/// Where the line runs within the widget's width: between the two time labels.
class _Line {
  const _Line({required this.width, required this.inset});

  final double width;
  final double inset;

  double get start => inset;
  double get end => width - inset;
  double get length => end - start;
  bool get isEmpty => length <= 0;

  double xAt(double fraction) => start + length * fraction;
}

/// Takes the pointer the moment it lands. The player listens for swipes over the whole picture,
/// and a pinch on the dot has to be the dot's from the start.
class _GrabRecognizer extends HorizontalDragGestureRecognizer {
  bool cancelled = false;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    cancelled = false;
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerCancelEvent) cancelled = true;
    super.handleEvent(event);
  }

  @override
  String get debugDescription => 'seek dot grab';
}

/// The time the dot stands for, shown above it while it is dragged.
class _TimeBubble extends StatelessWidget {
  const _TimeBubble(this.time);

  final String time;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xeb14151a),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            child: Text(time, style: _labelStyle.copyWith(fontSize: 14)),
          ),
        ),
      );
}

class _SeekBarPainter extends CustomPainter {
  // Painted anew when the stereo picture comes or goes behind the plate the bar is on, which
  // changes how see-through white looks there.
  _SeekBarPainter({
    required this.line,
    required this.fraction,
    required this.buffered,
    required this.held,
    required this.colour,
    required this.textScaler,
    required this.position,
    required this.total,
  }) : super(repaint: PicoStereo.instance.showing);

  final _Line line;
  final double fraction;
  final double buffered;
  final bool held;
  final Color colour;
  final TextScaler textScaler;
  final String position;
  final String total;

  @override
  void paint(Canvas canvas, Size size) {
    final centreY = size.height / 2;
    final played = _layout(position, textScaler);
    played.paint(canvas, Offset(0, centreY - played.height / 2));
    played.dispose();
    final length = _layout(total, textScaler);
    length.paint(canvas, Offset(size.width - length.width, centreY - length.height / 2));
    length.dispose();
    if (line.isEmpty) return;

    final stroke = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = _barHeight;
    void drawLine(double to, Color lineColour) => canvas.drawLine(
        Offset(line.start, centreY), Offset(line.xAt(to), centreY), stroke..color = lineColour);
    // The film's colours are behind the bar, so what is not played yet is white, not tinted.
    final unplayed = Colors.white.withValues(alpha: PicoPlate.white(0.22));
    drawLine(1, unplayed);
    drawLine(buffered, unplayed);
    drawLine(fraction, colour);

    final dot = Offset(line.xAt(fraction), centreY);
    if (!held) {
      canvas.drawCircle(dot, _dotRadius, Paint()..color = colour);
      return;
    }
    // Dragged: the dot as the system shows it while it is looked at (GazeLayer's thumb).
    canvas.drawCircle(dot, _grownDotRadius * 1.75, Paint()..color = colour.withValues(alpha: 0.28));
    canvas.drawCircle(dot, _grownDotRadius, Paint()..color = colour);
  }

  @override
  bool shouldRepaint(_SeekBarPainter old) =>
      old.line.width != line.width ||
      old.line.inset != line.inset ||
      old.fraction != fraction ||
      old.buffered != buffered ||
      old.held != held ||
      old.colour != colour ||
      old.textScaler != textScaler ||
      old.position != position ||
      old.total != total;
}
