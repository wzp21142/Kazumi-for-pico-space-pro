import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:kazumi/pico/gaze/gaze_look.dart';

/// Marks its child as a place the eyes can pick, for a control that wants a highlight of its own
/// instead of the plate the scanner gives everything that takes a tap.
class PicoGazeRegion extends SingleChildRenderObjectWidget {
  /// The grab area of a slider's dot. While it is looked at, the system draws a disc of [colour],
  /// [radius] logical pixels from its middle, over the middle of the area: the dot appears to grow.
  ///
  /// With [enabled] false the area is no target.
  const PicoGazeRegion.thumb({
    super.key,
    required this.colour,
    required this.radius,
    this.enabled = true,
    super.child,
  });

  final Color colour;
  final double radius;
  final bool enabled;

  @override
  RenderGazeRegion createRenderObject(BuildContext context) =>
      RenderGazeRegion(look: enabled ? GazeLook.thumb : null, colour: colour, lookSize: radius);

  @override
  void updateRenderObject(BuildContext context, RenderGazeRegion renderObject) {
    renderObject
      ..look = enabled ? GazeLook.thumb : null
      ..colour = colour
      ..lookSize = radius;
  }
}

/// What [PicoGazeRegion] puts in the render tree for the scanner to find. It draws nothing.
class RenderGazeRegion extends RenderProxyBox {
  RenderGazeRegion({required this.look, required this.colour, required this.lookSize});

  /// Null while the region is no target.
  GazeLook? look;
  Color colour;

  /// A length the look is drawn with, in logical pixels.
  double lookSize;
}
