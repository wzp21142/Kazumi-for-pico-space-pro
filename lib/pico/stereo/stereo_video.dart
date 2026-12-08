import 'dart:ui' show FlutterView;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:kazumi/pico/pico.dart';
import 'package:kazumi/pico/stereo/pico_stereo.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// The player's film, as upstream shows it, made ready for 3D on PICO. Anywhere else, and where
/// 3D cannot be had, it is [video] itself.
Widget picoStereoVideo(Video video) =>
    Pico.available && PicoStereo.instance.possible.value ? _StereoVideo(video) : video;

/// Tells [PicoStereo] where the film is on screen, and leaves that place empty while the stereo
/// picture is up behind the window.
///
/// The film's own widget is not drawn then: what it holds is the frame 3D began with. With it
/// go the subtitles, which media_kit draws as part of that widget, so those are drawn here.
class _StereoVideo extends StatefulWidget {
  const _StereoVideo(this.video);

  final Video video;

  @override
  State<_StereoVideo> createState() => _StereoVideoState();
}

class _StereoVideoState extends State<_StereoVideo> {
  @override
  void initState() {
    super.initState();
    PicoStereo.instance.attach(this, _measure);
  }

  @override
  void dispose() {
    PicoStereo.instance.detach(this);
    super.dispose();
  }

  /// Where the film is right now, or null while 3D has no business with it.
  StereoTarget? _measure() {
    if (!mounted) return null;
    // A window that only lost the focus is still looked at; one that is hidden is not.
    switch (WidgetsBinding.instance.lifecycleState) {
      case AppLifecycleState.hidden || AppLifecycleState.paused || AppLifecycleState.detached:
        return null;
      case AppLifecycleState.resumed || AppLifecycleState.inactive || null:
    }
    final controller = widget.video.controller;
    final film = controller.rect.value?.size;
    // media_kit starts with a texture of one pixel and learns the film's size later.
    if (film == null || film.width <= 1 || film.height <= 1) return null;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize || box.size.isEmpty) return null;

    // What media_kit's widget does with the film: fit it into the box, cut what sticks out.
    final fitted = applyBoxFit(widget.video.fit, film, box.size);
    final bounds = Offset.zero & box.size;
    final place = Alignment.center.inscribe(fitted.destination, bounds).intersect(bounds);
    if (place.isEmpty || fitted.source.isEmpty) return null;
    final ratio = View.of(context).devicePixelRatio;
    final onScreen = MatrixUtils.transformRect(box.getTransformTo(null), place);
    return StereoTarget(
      controller: controller,
      film: Rect.fromLTRB(
        (onScreen.left * ratio).roundToDouble(),
        (onScreen.top * ratio).roundToDouble(),
        (onScreen.right * ratio).roundToDouble(),
        (onScreen.bottom * ratio).roundToDouble(),
      ),
      source: fitted.source,
      cut: fitted.source.width < film.width - 1 || fitted.source.height < film.height - 1,
    );
  }

  @override
  Widget build(BuildContext context) {
    final video = widget.video;
    return ValueListenableBuilder<StereoTarget?>(
      valueListenable: PicoStereo.instance.showing,
      builder: (context, showing, _) {
        final player = video.controller.player;
        final mine = showing != null && identical(showing.player, player);
        final subtitles = video.subtitleViewConfiguration;
        // Subtitles are drawn again only where media_kit draws them itself.
        final drawsSubtitles = subtitles.visible && !(player.platform?.configuration.libass ?? false);
        return Stack(
          // The film is laid out exactly as it would be without all this.
          fit: StackFit.passthrough,
          children: [
            // Always here, drawn or not: built anew, the film's widget would start over.
            Visibility(
              visible: !mine,
              maintainState: true,
              maintainAnimation: true,
              maintainSize: true,
              maintainInteractivity: true,
              child: video,
            ),
            if (mine)
              Positioned.fill(
                child: _Hole(
                  place: showing.film,
                  view: View.of(context),
                  child: drawsSubtitles
                      ? SubtitleView(controller: video.controller, configuration: subtitles)
                      : null,
                ),
              ),
          ],
        );
      },
    );
  }
}

/// What is drawn in place of the film's widget while the stereo picture is up: black where that
/// widget is black around the film, nothing where the film is, and its child, in the film's place
/// only. "Nothing" wipes out whatever was drawn there before and leaves the window see-through.
/// Takes no part in input.
class _Hole extends SingleChildRenderObjectWidget {
  const _Hole({required this.place, required this.view, super.child});

  /// Where the film is, in the view's physical pixels.
  final Rect place;

  final FlutterView view;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderHole(place, view);

  @override
  void updateRenderObject(BuildContext context, _RenderHole renderObject) {
    renderObject
      ..place = place
      ..view = view;
  }
}

class _RenderHole extends RenderProxyBox {
  _RenderHole(this._place, this._view);

  Rect get place => _place;
  Rect _place;
  set place(Rect value) {
    if (value == _place) return;
    _place = value;
    markNeedsPaint();
  }

  FlutterView get view => _view;
  FlutterView _view;
  set view(FlutterView value) {
    if (identical(value, _view)) return;
    _view = value;
    markNeedsPaint();
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) => false;

  @override
  void paint(PaintingContext context, Offset offset) {
    final ratio = view.devicePixelRatio;
    final window = Offset.zero & view.physicalSize;
    // The stereo picture behind the window is exactly as large as the film's place. Where that
    // ends inside the window, the hole ends a pixel inside it, so that from no side anything
    // shows between the picture and what is drawn next to the film. Where it ends with the
    // window, so does the hole: the window's own edge is the picture's.
    final hole = Rect.fromLTRB(
      place.left > window.left ? place.left + 1 : place.left,
      place.top > window.top ? place.top + 1 : place.top,
      place.right < window.right ? place.right - 1 : place.right,
      place.bottom < window.bottom ? place.bottom - 1 : place.bottom,
    );
    // Places on screen have to end up there wherever this box is: the stereo picture is put by
    // the same numbers.
    final origin = MatrixUtils.transformPoint(getTransformTo(null), Offset.zero);
    Rect here(Rect onScreen) => Rect.fromLTRB(
          onScreen.left / ratio,
          onScreen.top / ratio,
          onScreen.right / ratio,
          onScreen.bottom / ratio,
        ).shift(offset - origin);

    context
      // A picture kept from frame to frame is laid over what is below it, and wipes nothing out.
      ..setWillChangeHint()
      ..canvas.drawRect(offset & size, Paint()..color = const Color(0xff000000))
      ..canvas.drawRect(
        here(hole),
        Paint()
          ..blendMode = BlendMode.clear
          ..isAntiAlias = false,
      );
    if (child != null) {
      layer = context.pushClipRect(needsCompositing, offset, here(place).shift(-offset), super.paint,
          oldLayer: layer as ClipRectLayer?);
    } else {
      layer = null;
    }
  }
}
