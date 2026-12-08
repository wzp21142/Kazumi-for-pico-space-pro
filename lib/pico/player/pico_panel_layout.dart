part of 'package:kazumi/pages/player/player_item_panel.dart';

// Lengths are those of upstream's controls, where a button is 48 logical pixels. What is on an
// island is then drawn _picoScale times as large: eyes tell two buttons apart less easily than
// a fingertip does, and with twelve of them in the panel this is what the window's width allows.
const _picoScale = 7 / 6;
const _picoGap = 8.0;
const _picoIslandEdge = Color(0x1affffff);
const _picoEdgeGap = 14.0;
const _picoPanelWidth = 884.0;
const _picoPanelPadding = EdgeInsets.fromLTRB(22, 10, 22, 8);
const _picoButtonRowHeight = 64.0;
const _picoSkip = Duration(seconds: 30);
// An icon with a number in it is larger than the others, whose 24 pixels leave its digits too
// small to read.
const _picoNumberedIcon = 32.0;
const _picoWord = TextStyle(color: Colors.white);
// Upstream's menu entries are 48 pixels tall.
const _picoChoiceHeight = 64.0;

/// The player's controls on PICO.
///
/// Upstream draws a bar across the top and one across the bottom, with the progress bar directly
/// above a row of buttons. That suits a fingertip. Eyes aim less exactly, so here the controls sit
/// on separate dark islands with room between them, and the progress bar keeps its distance from
/// the buttons under it:
///
///     ( <  Title   )                                        ( 选集 | collect  more )
///     (    Episode )
///                                                                         ( screenshot )
///                                                                         (    lock    )
///       ( 13:06 -----------o------------------------------------------------- 23:40 )
///       ( danmaku  settings  发弹幕  超分     |<  -30  ||  +30  >|     +80  倍速  ratio )
///
/// Upstream's own widgets are used wherever it builds them whole: its buttons, its menus, its
/// danmaku field. The hooks in player_item_panel.dart hand them over and this file arranges them.
extension _PicoPanelLayout on _PlayerItemPanelState {
  /// The top of the player. [children] is upstream's bar: back, title, skip, picture-in-picture,
  /// collect, menu.
  Widget _topRow({required List<Widget> children}) {
    if (!Pico.available) return Row(children: children);
    final menu = children.whereType<PlayerPanelHoldMenuAnchor>().first;
    final episode = videoPageController.roadList[videoPageController.selectedEpisode.road]
        .identifier[videoPageController.selectedEpisode.episode - 1];
    return _PicoEnlarged(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(_picoEdgeGap, 11, _picoEdgeGap, 0),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The title shares the back button's island: danmaku fly through this corner, and
            // on the bare picture the title could not be read among them.
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 380),
                child: _PicoIsland(
                  hold: widget.acquirePlayerPanelHold,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      children.first,
                      const SizedBox(width: 4),
                      Flexible(
                        child: DefaultTextStyle.merge(
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(videoPageController.title, style: const TextStyle(fontSize: 15, height: 1.2)),
                              Text(episode, style: const TextStyle(fontSize: 12, height: 1.3)),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 18),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            _PicoIsland(
              hold: widget.acquirePlayerPanelHold,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: _picoGap,
                children: [
                  if (widget.onToggleSidePanel != null) ...[
                    TextButton(onPressed: widget.onToggleSidePanel, child: const Text('选集', style: _picoWord)),
                    const _PicoRule(),
                  ],
                  ...children.whereType<PlayerPanelHoldCollectButton>(),
                  // Picture-in-picture is a button in upstream's bar; here it is one more line in the menu.
                  PlayerPanelHoldMenuAnchor(
                    acquirePlayerPanelHold: menu.acquirePlayerPanelHold,
                    onVisibilityChanged: menu.onVisibilityChanged,
                    builder: menu.builder,
                    menuChildren: [
                      ...menu.menuChildren,
                      KazumiMenuItem(onPressed: widget.enterAndroidPictureInPicture, label: '画中画'),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The right edge of the player: screenshot and lock. [children] is upstream's column.
  Widget _sideColumn({required List<Widget> children}) {
    if (!Pico.available) return Column(children: children);
    return _PicoEnlarged(
      axis: Axis.vertical,
      child: Padding(
        padding: const EdgeInsets.only(right: _picoEdgeGap),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _PicoIsland(
              hold: widget.acquirePlayerPanelHold,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: _picoGap,
                children: [...children.where((child) => child is! Spacer)],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The bottom of the player. The parameters are those of upstream's [PlayerTransportBar], which
  /// is what this returns anywhere but on PICO.
  Widget _transportBar({
    required bool compact,
    required Widget playPause,
    required Widget nextEpisode,
    required Widget Function({required bool sideLabels}) progressBuilder,
    required Widget timeLabel,
    required PlayerTimeLabelPlacement timePlacement,
    required Widget controls,
    required Widget fullscreen,
  }) {
    if (!Pico.available) {
      return PlayerTransportBar(
        compact: compact,
        playPause: playPause,
        nextEpisode: nextEpisode,
        progressBuilder: progressBuilder,
        timeLabel: timeLabel,
        timePlacement: timePlacement,
        controls: controls,
        fullscreen: fullscreen,
      );
    }
    return _PicoEnlarged(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(_picoEdgeGap, 0, _picoEdgeGap, 18),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _picoPanelWidth),
            child: _PicoIsland(
              corner: 30,
              padding: _picoPanelPadding,
              hold: widget.acquirePlayerPanelHold,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Playback ticks only rebuild the progress bar.
                  Observer(
                    builder: (context) => PicoSeekBar(
                      progress: playerController.playback.currentPosition,
                      buffered: playerController.playback.buffer,
                      total: playerController.playback.duration,
                      onDragStart: widget.handleProgressBarDragStart,
                      onDragUpdate: playerController.seeking.updateInteractiveSeek,
                      onDragEnd: widget.handleProgressBarDragEnd,
                    ),
                  ),
                  const SizedBox(height: 10),
                  _picoButtonsOrComposer(_picoButtons(nextEpisode)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Danmaku and the sharper picture on the left, transport in the middle, the opening skip, the
  /// speed and the picture's shape on the right.
  ///
  /// What is switched on, or set to something other than usual, shows in the theme's colour, as
  /// upstream's danmaku button does: a sharper picture, a speed other than 1, a picture that is
  /// not shown in its own shape.
  Widget _picoButtons(Widget nextEpisode) {
    final playing = playerController.playback.playing;
    final speed = playerController.playback.playerSpeed;
    final sharper = playerController.playback.superResolutionMode != SuperResolutionMode.off;
    final reshaped = playerController.panel.aspectRatioMode != PlayerAspectRatio.automatic;
    final row = Stack(
      alignment: Alignment.center,
      children: [
        Row(
          spacing: _picoGap,
          children: [
            _buildDanmakuToggleButton(context),
            if (playerController.danmaku.danmakuOn) ...[
              _danmakuSettingsButton,
              TextButton(onPressed: textFieldFocus.requestFocus, child: const Text('发弹幕', style: _picoWord)),
            ],
            // Upstream writes 超分辨率. Two characters leave room before the previous-episode button.
            TextButton(
              onPressed: widget.showSuperResolutionDialog,
              child: Text('超分', style: picoControlWord(context, lit: sharper)),
            ),
            const Spacer(),
            _forwardButton(iconSize: _picoNumberedIcon),
            _menuButton(
              child: Text(speed == 1 ? '倍速' : '${speed}x', style: picoControlWord(context, lit: speed != 1)),
              items: _speedItems,
            ),
            _menuButton(
              child: Icon(Icons.aspect_ratio_rounded, color: picoControlColour(context, lit: reshaped)),
              tooltip: '视频比例',
              items: _aspectRatioItems,
            ),
          ],
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: _picoGap,
          children: [
            // No previous episode before the first one. Its place is kept, so that the others stay put.
            Visibility(
              visible: widget.onPreviousEpisode != null && videoPageController.selectedEpisode.episode > 1,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              child: IconButton(
                color: Colors.white,
                icon: const Icon(Icons.skip_previous_rounded),
                tooltip: '上一集',
                onPressed: widget.onPreviousEpisode,
              ),
            ),
            IconButton(
              color: Colors.white,
              iconSize: _picoNumberedIcon,
              icon: const Icon(Icons.replay_30_rounded),
              tooltip: '快退${_picoSkip.inSeconds}秒',
              onPressed: () => playerController.seekBy(-_picoSkip),
            ),
            IconButton(
              tooltip: playing ? '暂停' : '播放',
              onPressed: () => playerController.playOrPause(),
              style: IconButton.styleFrom(
                backgroundColor: const Color(0x2effffff),
                // Enlarged, this stays within the 64 pixels up to which a gaze highlight is
                // round (GazeLayer.plateRadius).
                fixedSize: const Size.square(54),
              ),
              icon: PlayPauseIcon(iconColor: Colors.white, iconSize: 40, playing: playing),
            ),
            IconButton(
              color: Colors.white,
              iconSize: _picoNumberedIcon,
              icon: const Icon(Icons.forward_30_rounded),
              tooltip: '快进${_picoSkip.inSeconds}秒',
              onPressed: () => playerController.seekBy(_picoSkip),
            ),
            nextEpisode,
          ],
        ),
      ],
    );
    // What both sides and the middle need next to each other. A narrower panel shrinks the row.
    final needed = _picoPanelWidth - _picoPanelPadding.horizontal;
    return LayoutBuilder(
      builder: (context, constraints) => constraints.maxWidth >= needed
          ? row
          : FittedBox(fit: BoxFit.scaleDown, child: SizedBox(width: needed, child: row)),
    );
  }

  /// The row of buttons, or in its place upstream's danmaku field while that has the focus. Both
  /// stay in the tree: the field has to be there to take the focus, and must not lose it by
  /// being moved.
  Widget _picoButtonsOrComposer(Widget buttons) => ListenableBuilder(
        listenable: textFieldFocus,
        builder: (context, _) {
          final composing = textFieldFocus.hasFocus;
          return SizedBox(
            height: _picoButtonRowHeight,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Offstage(offstage: composing, child: buttons),
                Offstage(
                  offstage: !composing,
                  child: Row(
                    children: [
                      Expanded(child: _danmakuEditBarrier(_danmakuTextField)),
                      IconButton(
                        color: Colors.white,
                        icon: const Icon(Icons.close_rounded),
                        tooltip: '取消',
                        onPressed: textFieldFocus.unfocus,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      );
}

/// What upstream's menus of choices are on PICO. Eyes tell the entries of a list apart less
/// easily than buttons in a row: an entry above or below the one meant is quickly picked instead.
/// So there are fewer entries, and each is taller.
///
/// The speeds are upstream's in steps of a half instead of a quarter.
Iterable<double> _picoSpeeds(List<double> speeds) =>
    Pico.available ? speeds.where((speed) => speed * 2 == (speed * 2).roundToDouble()) : speeds;

Widget _picoChoice(Widget entry) => Pico.available ? _PicoTallEntry(entry) : entry;

class _PicoTallEntry extends StatelessWidget {
  const _PicoTallEntry(this.entry);

  final Widget entry;

  @override
  Widget build(BuildContext context) => MenuButtonTheme(
        data: MenuButtonThemeData(
          // Everything else stays what the menu gives its entries.
          style: const ButtonStyle(minimumSize: WidgetStatePropertyAll(Size(144, _picoChoiceHeight)))
              .merge(MenuButtonTheme.of(context).style),
        ),
        child: entry,
      );
}

/// Draws [child] [_picoScale] times as large. Along [axis] it fills what it is given, which is
/// what the child alone would do; across, it is as large as the child is drawn.
///
/// The larger size is laid out, not only painted. A control that is merely painted larger does
/// not answer a pinch on the part of it that lies outside the place it was laid out in.
class _PicoEnlarged extends StatelessWidget {
  const _PicoEnlarged({required this.child, this.axis = Axis.horizontal});

  final Widget child;
  final Axis axis;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) => switch (axis) {
          Axis.horizontal => FittedBox(
              fit: BoxFit.fitWidth,
              child: SizedBox(width: constraints.maxWidth / _picoScale, child: child),
            ),
          Axis.vertical => FittedBox(
              fit: BoxFit.fitHeight,
              child: SizedBox(height: constraints.maxHeight / _picoScale, child: child),
            ),
        },
      );
}

/// A dark plate that a group of controls sits on, in front of the film.
///
/// While a pinch is down on it the controls stay up, and the time until they hide starts over
/// when it lets go. Upstream does the same for a mouse that hovers over its bars; eyes do not
/// hover.
///
/// A pinch that lands on it and then moves does not reach the player's swipe gestures
/// ([PicoSwipeGuard]), so a drag that only missed a button does not move the film.
class _PicoIsland extends StatefulWidget {
  const _PicoIsland({
    required this.hold,
    required this.child,
    this.corner = 100,
    this.padding = const EdgeInsets.all(3),
  });

  final PlayerPanelHold Function() hold;
  final Widget child;
  final double corner;
  final EdgeInsets padding;

  @override
  State<_PicoIsland> createState() => _PicoIslandState();
}

class _PicoIslandState extends State<_PicoIsland> {
  PlayerPanelHold? _hold;

  void _release() {
    _hold?.release();
    _hold = null;
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: (_) => _hold ??= widget.hold(),
        onPointerUp: (_) => _release(),
        onPointerCancel: (_) => _release(),
        child: PicoIslandArea(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Color.fromRGBO(20, 21, 26, PicoTuning.islandOpacity),
              border: Border.all(color: _picoIslandEdge),
              borderRadius: BorderRadius.circular(widget.corner),
            ),
            child: Padding(padding: widget.padding, child: widget.child),
          ),
        ),
      );
}

/// A thin line between two groups on one island.
class _PicoRule extends StatelessWidget {
  const _PicoRule();

  @override
  Widget build(BuildContext context) =>
      const SizedBox(width: 1, height: 24, child: ColoredBox(color: Color(0x29ffffff)));
}
