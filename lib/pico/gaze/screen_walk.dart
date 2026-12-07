import 'package:flutter/rendering.dart';

/// Calls [visit] for every render object that is on screen, parents before children.
///
/// "On screen" is what Flutter itself counts as shown: no routes hidden behind another, no list
/// items scrolled out of view, nothing fully transparent. [toScreen] takes the object's own
/// coordinates to the view's physical pixels; [clip] is the part of the screen its ancestors let
/// it show in. See [visibleBox].
void walkScreen(
  RenderView view,
  void Function(RenderObject node, Matrix4 toScreen, Rect clip) visit,
) {
  _walk(view, Matrix4.identity(), Offset.zero & view.flutterView.physicalSize, visit);
}

/// What can be seen of [box], in the view's physical pixels. Empty when nothing can.
Rect visibleBox(RenderBox box, Matrix4 toScreen, Rect clip) {
  final rect = MatrixUtils.transformRect(toScreen, Offset.zero & box.size).intersect(clip);
  return rect.width > 0 && rect.height > 0 ? rect : Rect.zero;
}

void _walk(
  RenderObject node,
  Matrix4 toScreen,
  Rect clip,
  void Function(RenderObject node, Matrix4 toScreen, Rect clip) visit,
) {
  visit(node, toScreen, clip);

  void walkChild(RenderObject child) {
    final childToScreen = Matrix4.copy(toScreen);
    node.applyPaintTransform(child, childToScreen);
    final localClip = node.describeApproximatePaintClip(child);
    final childClip =
        localClip == null ? clip : clip.intersect(MatrixUtils.transformRect(toScreen, localClip));
    if (childClip.width <= 0 || childClip.height <= 0) return;
    _walk(child, childToScreen, childClip, visit);
  }

  // The semantics visit is the one that leaves out what is not shown. It also leaves out what a
  // screen reader is deliberately kept away from, which is on screen all the same.
  if (node is RenderExcludeSemantics) {
    node.visitChildren(walkChild);
  } else {
    node.visitChildrenForSemantics(walkChild);
  }
}
