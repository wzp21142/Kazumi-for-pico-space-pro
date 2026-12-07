import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Keeps the player's swipe gestures off the PICO controls.
///
/// The player listens for swipes in a layer above its controls, over the whole picture: a
/// sideways one seeks, an upright one changes the volume or the brightness. A pinch that lands
/// on a control and drifts is such a swipe, and it would move the film.
///
/// This takes the place of the `Positioned.fill` around that layer and makes the layer deaf to
/// touches that land on a [PicoIslandArea]. Where there are no such areas, which is everywhere
/// but on PICO, it is a `Positioned.fill` and nothing more.
class PicoSwipeGuard extends StatelessWidget {
  const PicoSwipeGuard.fill({
    super.key,
    this.left = 0,
    this.top = 0,
    this.right = 0,
    this.bottom = 0,
    required this.child,
  });

  final double left, top, right, bottom;
  final Widget child;

  @override
  Widget build(BuildContext context) => Positioned.fill(
        left: left,
        top: top,
        right: right,
        bottom: bottom,
        child: _SwipeGuard(child: child),
      );
}

class _SwipeGuard extends SingleChildRenderObjectWidget {
  const _SwipeGuard({super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSwipeGuard();
}

class _RenderSwipeGuard extends RenderProxyBox {
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    final place = localToGlobal(position);
    if (_areas.any((area) => area.covers(place))) return false;
    return super.hitTest(result, position: position);
  }
}

/// A group of controls that swipes must not start from. See [PicoSwipeGuard].
class PicoIslandArea extends SingleChildRenderObjectWidget {
  const PicoIslandArea({super.key, super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderIslandArea();
}

/// The areas on screen right now.
final _areas = <_RenderIslandArea>{};

class _RenderIslandArea extends RenderProxyBox {
  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _areas.add(this);
  }

  @override
  void detach() {
    _areas.remove(this);
    super.detach();
  }

  /// Whether [place], in the view's logical pixels, is on this area.
  bool covers(Offset place) => hasSize && size.contains(globalToLocal(place));
}
