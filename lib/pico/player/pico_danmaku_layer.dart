import 'package:flutter/widgets.dart';
import 'package:kazumi/pico/pico.dart';

/// The player's danmaku layer, as upstream builds it, with a boundary of its own in what the app
/// tells accessibility services about the screen.
///
/// PICO OS always has such a service listening (its "Spatial ComputerControl Service"), so on
/// this headset Flutter keeps that description up to date at all times. The danmaku are no part
/// of it: they are painted, not described. All the same, their painter has the description gone
/// over again with every frame it paints, and what is gone over is everything up to the nearest
/// boundary in it. Without this that is the whole player page with all its controls. With it,
/// it is this layer, in which there is nothing to describe.
///
/// Measured on a PICO Space Pro with danmaku crossing the screen, three recordings each: the
/// description took 0.90 to 0.96 ms of every frame before and 0.43 to 0.49 ms after, of the
/// 2 ms or so that the UI thread works on a frame. Leaving the layer out of the description
/// without giving it a boundary (ExcludeSemantics alone) saved nothing: 0.83 ms.
Widget picoDanmakuLayer(Widget danmaku) =>
    Pico.available ? Semantics(container: true, excludeSemantics: true, child: danmaku) : danmaku;