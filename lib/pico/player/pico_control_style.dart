import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:kazumi/pico/pico_tuning.dart';
import 'package:kazumi/pico/stereo/pico_stereo.dart';

/// The theme's colour as the player's controls use it. They sit on dark plates whatever the
/// theme, so it is the lighter of the theme's two primary colours: the dark theme's own, the
/// light theme's inverse.
Color picoAccent(BuildContext context) {
  final scheme = Theme.of(context).colorScheme;
  return scheme.brightness == Brightness.dark ? scheme.primary : scheme.inversePrimary;
}

/// The colour of a control on the player's dark plates: white, or the theme's colour while what
/// the control stands for is switched on or set to something other than usual.
///
/// Upstream draws its danmaku button in the theme's colour while danmaku are on.
Color picoControlColour(BuildContext context, {required bool lit}) => lit ? picoAccent(context) : Colors.white;

/// The writing on such a control.
TextStyle picoControlWord(BuildContext context, {required bool lit}) =>
    TextStyle(color: picoControlColour(context, lit: lit), fontWeight: lit ? FontWeight.w600 : null);

/// The dark plate that a group of the player's controls sits on, in front of the film. It lets
/// the film show through: [PicoTuning.islandOpacity] says how little.
///
/// In 2D it is Flutter that lays the plate over the film. Over the stereo picture of the 3D mode
/// it is the system that lays what Flutter drew over what is behind the window, and there
/// something drawn half see-through comes out more see-through than it was drawn. Measured on
/// PICO OS 6.3.1, over all of the plates' area on a bright picture, how opaque a plate looks
/// against how opaque it was drawn:
///
///     drawn   0.30  0.45  0.60  0.70  0.80  0.90
///     looks   0.12  0.25  0.43  0.57  0.73  0.90
///
/// which is drawn x (drawn + 0.1) to within 0.01. (The same measurement in 2D: drawn 0.60, looks
/// 0.60.) So the plate is drawn more opaque in 3D, by as much as makes it look the same.
class PicoPlate extends StatelessWidget {
  const PicoPlate({super.key, required this.corner, required this.child});

  final double corner;
  final Widget child;

  static const _colour = Color(0xff14151a);
  static const _edge = Color(0x1affffff);

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<StereoTarget?>(
        valueListenable: PicoStereo.instance.showing,
        builder: (context, stereo, child) {
          final opacity = PicoTuning.islandOpacity;
          return DecoratedBox(
            decoration: BoxDecoration(
              color: _colour.withValues(alpha: stereo == null ? opacity : _overStereo(opacity)),
              border: Border.all(color: _edge),
              borderRadius: BorderRadius.circular(corner),
            ),
            child: child,
          );
        },
        child: child,
      );

  /// How opaque something has to be drawn over the stereo picture to look [opacity] opaque:
  /// what drawn x (drawn + 0.1) = [opacity] gives. From 0.9 up the two are the same.
  static double _overStereo(double opacity) =>
      opacity >= 0.9 ? opacity : (math.sqrt(0.01 + 4 * opacity) - 0.1) / 2;

  /// How opaque see-through white has to be drawn on the plate, to stand out from it as white
  /// of [opacity] does in 2D. Over the stereo picture that takes a little more of it.
  static double white(double opacity) =>
      PicoStereo.instance.showing.value == null ? opacity : math.min(1, opacity * 1.2);
}
