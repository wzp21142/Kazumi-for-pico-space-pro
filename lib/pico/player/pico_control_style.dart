import 'package:flutter/material.dart';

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
