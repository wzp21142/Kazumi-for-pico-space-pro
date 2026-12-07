/// How a gaze target looks while it is looked at. The order is the Android side's (GazeLayer).
enum GazeLook {
  /// A soft plate over the control.
  button,

  /// A fainter plate, for sliders.
  slider,

  /// A disc that grows out of a slider's dot.
  thumb,
}
