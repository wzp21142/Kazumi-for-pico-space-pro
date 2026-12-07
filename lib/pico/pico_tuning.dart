/// Numbers that were found by trying them in the headset.
///
/// Test builds can change them while running (debug command `tune`), which is what they are
/// variables for. A release uses them as written here.
abstract final class PicoTuning {
  /// How far the progress bar's dot moves for the hand's travel while a pinch holds it.
  ///
  /// At 1 the dot would follow the hand, and reaching across a whole episode would take a long
  /// arm. The first PICO build used 4, with which the dot kept overshooting; this is half of it.
  static double dragGain = 2;

  /// Width of the area around the progress bar's dot that takes hold of it, in logical pixels.
  ///
  /// The dot itself is far too small to aim at with the eyes. The area is the bar's only target:
  /// the rest of the line does not answer, so that a pinch meant for a button nearby cannot move
  /// the film.
  static double seekGrabWidth = 54;

  /// How much of the film the dark plates under the player's controls hide: 0 hides nothing,
  /// 1 everything.
  ///
  /// The plates are there so that the white controls can be read on any picture. At 0.88 they
  /// did that well and covered too much of the film. 0.6 is about the least that keeps white
  /// writing at a contrast of 4.5 to 1, the usual floor for small text, when the picture behind
  /// is plain white; at 0.5 it would be 3.4 to 1.
  static double islandOpacity = 0.6;
}
