import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/pico/pico.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
// What points the player at a window on Android. media_kit's public face stops short of it.
// ignore: implementation_imports
import 'package:media_kit_video/src/video_controller/android_video_controller/android_video_controller.dart';

/// What a 3D session shows: which film, and where on screen.
@immutable
class StereoTarget {
  const StereoTarget({required this.controller, required this.film, required this.source, required this.cut});

  /// What shows the film in 2D.
  final VideoController controller;

  /// Where the film is, in the view's physical pixels. Whole numbers.
  final Rect film;

  /// How large the part of the film that is shown is, in the film's own pixels.
  final Size source;

  /// Whether the film is cut at its edges to fill its place.
  final bool cut;

  Player get player => controller.player;

  @override
  bool operator ==(Object other) =>
      other is StereoTarget &&
      identical(other.controller, controller) &&
      other.film == film &&
      other.source == source &&
      other.cut == cut;

  @override
  int get hashCode => Object.hash(identityHashCode(controller), film, source, cut);

  @override
  String toString() => 'film ${source.width.round()}x${source.height.round()}${cut ? ' (cut)' : ''} at '
      '${film.left.round()},${film.top.round()},${film.right.round()},${film.bottom.round()}';
}

/// The player's 3D mode. Experimental.
///
/// PICO's own video player can turn an ordinary film into a stereo one as it plays. This borrows
/// that converter from the player installed on the headset: while 3D is on, the film is decoded
/// for the converter instead of for Flutter, and the stereo picture is shown by a panel of PICO's
/// that lies just behind the window. Flutter draws everything else where it always does and
/// leaves the film's place empty ([showing]), so that the picture is seen through the window
/// there, with controls, subtitles and danmaku in front of it. Without 3D nothing is different
/// from upstream.
///
/// The converter is no public interface. Whatever goes wrong with it, on any headset or after any
/// system update, ends in the film playing in 2D as before.
///
/// The Android half is StereoSession and what it uses. Pointing the player at the converter and
/// back is done here, where the player is.
///
/// One thing is done at a time ([_reconcile]): whatever happens meanwhile, be it the user's
/// switch, the film leaving the screen or word from Android, is looked at when that is done, and
/// what is found then decides what comes next.
class PicoStereo with WidgetsBindingObserver {
  PicoStereo._();

  static final instance = PicoStereo._();

  /// A film's place has to hold still this long before 3D starts there: a new episode first shows
  /// in 2D, a window is first resized to the end.
  static const _settle = Duration(milliseconds: 1500);
  static const _look = Duration(milliseconds: 250);

  /// A picture the player has drawn is on the stereo picture as a pair this much later, at most.
  static const _conversion = Duration(milliseconds: 250);

  /// How long Android is given for an answer. What answers is PICO's own code in the end, and
  /// nothing else is done about 3D before it has.
  static const _patience = Duration(seconds: 10);

  /// Whether 3D can be offered on this device. The switch is not shown where it cannot.
  final possible = ValueNotifier<bool>(false);

  /// The user's switch. It stays on from episode to episode and from film to film, until it is
  /// switched off or 3D fails.
  final wanted = ValueNotifier<bool>(false);

  /// What the stereo picture is showing right now, or null. Flutter leaves that film's place empty.
  final showing = ValueNotifier<StereoTarget?>(null);

  Object? _owner;
  StereoTarget? Function()? _measure;
  _Session? _session;
  int _runs = 0;
  StereoTarget? _seen;
  DateTime _seenAt = DateTime.now();
  Timer? _timer;
  bool _busy = false;
  bool _again = false;

  // What Android reported since the last look. Acted on by the next one, so that nothing here
  // runs while another step is half done.
  String? _failure;
  bool _gone = false;

  // Whether the user has been told that 3D and a sharpened picture came together.
  bool _strainNoted = false;

  /// To be awaited once at start, and again whenever the Android half is new.
  Future<void> ask() async {
    try {
      possible.value = await Pico.channel.invokeMethod<bool>('stereo.possible') ?? false;
    } on PlatformException {
      possible.value = false;
    } on MissingPluginException {
      possible.value = false;
    }
    WidgetsBinding.instance
      ..removeObserver(this)
      ..addObserver(this);
    wanted
      ..removeListener(_check)
      ..addListener(_check);
  }

  void toggle() => wanted.value = !wanted.value;

  /// A film is on screen. [measure] says where, or null while it has no place 3D could take.
  void attach(Object owner, StereoTarget? Function() measure) {
    _owner = owner;
    _measure = measure;
    _check();
  }

  void detach(Object owner) {
    if (!identical(_owner, owner)) return;
    _owner = null;
    _measure = null;
    _check();
  }

  /// The player whose film is on screen, if it has a place 3D could take.
  Player? get player => _measure?.call()?.player;

  /// The film 3D is to show as things stand, if any.
  StereoTarget? get _target => wanted.value && possible.value ? _measure?.call() : null;

  /// From Android: a pair is on the stereo picture of the session numbered [run], which is up
  /// behind the window.
  void onShowing(int run) {
    final session = _session;
    if (session == null || session.run != run) return;
    session.converted = true;
    if (session.pointed) unawaited(_reveal(session));
  }

  /// Empties the film's place once the picture behind it is the film's.
  ///
  /// That a pair has been converted does not say so. A player that is pointed somewhere new
  /// draws a blank frame there until it has a picture, and a paused film's picture comes with
  /// the seek it is shown by, which over a slow connection takes its time. Until then Flutter
  /// goes on showing the film as it was, which is what it does in 2D.
  Future<void> _reveal(_Session session) async {
    // Seen twice, a conversion's time apart.
    var had = false;
    while (true) {
      final has = await session.hasPicture();
      if (!identical(_session, session)) return;
      if (has && had) break;
      had = has;
      await Future<void>.delayed(has ? _conversion : const Duration(milliseconds: 100));
      if (!identical(_session, session)) return;
    }
    showing.value = session.target;
    await session.watchSharpening(_onSharpening);
    // Ended meanwhile, it has stopped listening before it began.
    if (!identical(_session, session)) await session.unwatch();
  }

  /// From the player, while 3D shows: whether the film is being sharpened (upstream's 超分辨率),
  /// as it stands when 3D comes up and whenever it changes.
  ///
  /// The player sharpens every frame before 3D gets it, and both together can be more than the
  /// headset keeps up with. Which of the two to do without is the user's to say, so they are
  /// told, once each time the two come together, and nothing is switched off.
  void _onSharpening(bool sharpened) {
    if (sharpened && !_strainNoted && showing.value != null) {
      KazumiDialog.showToast(
        message: '3D 与超分辨率同时开启时可能存在性能压力，画面可能不流畅',
        duration: const Duration(seconds: 1),
      );
    }
    _strainNoted = sharpened;
  }

  /// From Android: the converter of the session numbered [run] gave up.
  void onFailed(int run, String why) {
    if (_session?.run != run) return;
    _failure = why;
    _check();
  }

  /// From Android: the window went away, and the session with it.
  void onGone() {
    _gone = true;
    _check();
  }

  /// For the debug command: what a converter that gives up in the middle of a film leads to.
  void debugFail() {
    _failure = 'asked for by the debug command';
    _check();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _check();

  /// Looks at once, and keeps looking for as long as there is something to look after.
  void _check() {
    if (_busy) {
      _again = true;
      return;
    }
    unawaited(_reconcile());
  }

  Future<void> _reconcile() async {
    _busy = true;
    try {
      final failure = _failure;
      _failure = null;
      if (failure != null) await _fail(failure);
      if (_gone) {
        _gone = false;
        await _stop();
      }
      if (!wanted.value) _strainNoted = false;
      final target = _target;
      final session = _session;
      if (session != null && (target != session.target || session.repointed || !await session.keepPace())) {
        await _stop();
      }
      if (_session == null && target != null) {
        final now = DateTime.now();
        if (target != _seen) {
          _seen = target;
          _seenAt = now;
        } else if (now.difference(_seenAt) >= _settle) {
          await _start(target);
        }
      }
      if (target == null) _seen = null;
    } finally {
      _busy = false;
    }
    final needed = _session != null || (wanted.value && possible.value && _measure != null);
    if (needed) {
      _timer ??= Timer.periodic(_look, (_) => _check());
    } else {
      _timer?.cancel();
      _timer = null;
    }
    if (_again) {
      _again = false;
      _check();
    }
  }

  Future<void> _start(StereoTarget target) async {
    final output = target.controller.notifier.value;
    // Not Android's own way of showing a film, or nowhere to draw yet. It will be looked at again.
    if (output is! AndroidVideoController || (output.wid.value ?? 0) == 0) return;
    final mpv = output.platform;
    final _Session session;
    try {
      final filmRate = double.tryParse(await mpv.getProperty('container-fps')) ??
          double.tryParse(await mpv.getProperty('estimated-vf-fps')) ??
          24;
      final pace = _Session.paceOf(filmRate, target.player);
      final panscan = target.cut ? await mpv.getProperty('panscan') : null;
      final run = ++_runs;
      final answer = await Pico.channel.invokeMapMethod<String, Object?>('stereo.start', {
        'run': run,
        'left': target.film.left.round(),
        'top': target.film.top.round(),
        'right': target.film.right.round(),
        'bottom': target.film.bottom.round(),
        'width': target.source.width.round(),
        'height': target.source.height.round(),
        'rate': pace,
      }).timeout(_patience);
      session = _Session(
        run: run,
        target: target,
        output: output,
        window: '${answer!['window']}',
        size: '${answer['width']}x${answer['height']}',
        panscan: panscan,
        filmRate: filmRate,
        pace: pace,
      );
    } catch (error) {
      // Whatever Android has got to by now, it is not waited for.
      if (error is TimeoutException) await _end();
      // A film or a window that went away in the middle of this is nothing wrong with 3D.
      final left = mpv.disposed ||
          error is MissingPluginException ||
          (error is PlatformException && error.code == 'gone');
      if (!left) await _fail('$error');
      return;
    }
    // No pause between Android's answer and here: what it says next about this run finds it.
    _session = session..watchOutput(_check);
    // The answer took its time. The film may have left meanwhile, or 3D been switched off.
    if (_target != target) return _stop();
    try {
      await session.pointPlayerAtConverter();
    } catch (error) {
      return mpv.disposed ? _stop() : _fail('$error');
    }
    session.pointed = true;
    if (session.converted) unawaited(_reveal(session));
  }

  /// Ends the session, if there is one, and has the film drawn by Flutter again.
  Future<void> _stop() async {
    final session = _session;
    if (session == null) return;
    _session = null;
    final wasShowing = showing.value != null;
    await session.unwatch();
    final restored = session.moved && await session.pointPlayerBack();
    // Until the player has drawn into Flutter's texture again, the stereo picture is the better
    // thing to look at than what was left there when 3D began.
    if (restored && wasShowing) {
      for (var waited = 0; waited < 20 && !await session.hasPicture(); waited++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    showing.value = null;
    // The stereo picture goes once Flutter has drawn the film over its place.
    if (wasShowing) await _drawn();
    await _end();
  }

  /// Has Android end its session, in whatever state that is, and free what it holds. The player
  /// must not be drawing for it any more.
  Future<void> _end() async {
    try {
      await Pico.channel.invokeMethod<void>('stereo.stop').timeout(_patience);
    } catch (error) {
      // The Android half is gone already, or does not answer. Nothing is left to do about it here.
      debugPrint('PicoStereo: stopping, $error');
    }
  }

  /// Answers once Flutter has drawn what it is asked to draw now. That takes two frames: the
  /// first of them has gone out by the time the second is done. Answers at once while the
  /// window is not drawn at all.
  Future<void> _drawn() async {
    final binding = WidgetsBinding.instance;
    for (var frame = 0; frame < 2; frame++) {
      switch (binding.lifecycleState) {
        case AppLifecycleState.hidden || AppLifecycleState.paused || AppLifecycleState.detached:
          return;
        case AppLifecycleState.resumed || AppLifecycleState.inactive || null:
      }
      binding.scheduleFrame();
      // A window that is hidden meanwhile draws no more.
      await binding.endOfFrame.timeout(const Duration(milliseconds: 500), onTimeout: () {});
    }
  }

  /// 3D is broken, as far as can be told: back to 2D, and the switch off, until the user tries again.
  Future<void> _fail(String why) async {
    debugPrint('PicoStereo: no 3D, $why');
    wanted.value = false;
    await _stop();
    KazumiDialog.showToast(message: '3D 出了问题，已回到 2D');
  }

  /// For the debug command.
  String describe() {
    final session = _session;
    return [
      'possible ${possible.value}, wanted ${wanted.value}',
      'film on screen: ${_measure?.call() ?? 'none'}',
      'session: ${session == null ? 'none' : 'run ${session.run}, ${session.target}, ${session.pace.toStringAsFixed(2)} frames a second'}',
      'showing: ${showing.value ?? 'nothing'}',
    ].join('\n');
  }
}

/// One run of 3D on the Dart side: the player that draws for the converter while it lasts, and
/// how to have it draw for Flutter again.
class _Session {
  _Session({
    required this.run,
    required this.target,
    required this.output,
    required this.window,
    required this.size,
    required this.panscan,
    required this.filmRate,
    required this.pace,
  });

  static const _shaders = 'glsl-shaders';

  /// The number this run goes by, here and on Android.
  final int run;

  final StereoTarget target;

  /// What points the player at Flutter's texture for media_kit, and knows where that is.
  final AndroidVideoController output;

  /// The converter's window and its size, as mpv takes them.
  final String window, size;

  /// How much of the film mpv cut away before, where this session has it cut the film to fill
  /// the converter's window. Null where it does not.
  final String? panscan;

  /// The film's own frames per second.
  final double filmRate;

  /// How many frames a second the converter is being handed.
  double pace;

  /// Whether pointing the player at the converter was begun, whether it was done, and whether
  /// Android has reported a pair since.
  bool moved = false, pointed = false, converted = false;

  /// Set once media_kit has pointed the player back at Flutter's texture itself, which it does
  /// when that texture is a new one: after the film's size changed, for one.
  bool repointed = false;

  VoidCallback? _onRepointed;
  bool _watchingShaders = false;

  NativePlayer get mpv => output.platform;

  /// Calls [changed] when media_kit has taken the player away from this session.
  void watchOutput(VoidCallback changed) {
    void onRepointed() {
      repointed = true;
      changed();
    }

    output.wid.addListener(_onRepointed = onRepointed);
  }

  /// Tells [heard] whether the player sharpens the film: once at once, and whenever that changes.
  Future<void> watchSharpening(void Function(bool sharpened) heard) async {
    try {
      await mpv.observeProperty(_shaders, (list) async => heard(list.isNotEmpty));
      _watchingShaders = true;
    } catch (_) {
      // The player is gone, or somebody else is listening for the same. Then nothing is heard.
    }
  }

  Future<void> unwatch() async {
    final onRepointed = _onRepointed;
    if (onRepointed != null) output.wid.removeListener(onRepointed);
    if (!_watchingShaders) return;
    _watchingShaders = false;
    try {
      await mpv.unobserveProperty(_shaders);
    } catch (_) {
      // The player is gone, and its listeners with it.
    }
  }

  /// Whether the player has drawn the film's picture where it draws now: it is not on its way
  /// to another place in the film, and not waiting for more of the film to arrive.
  Future<bool> hasPicture() async {
    try {
      return await mpv.getProperty('seeking') == 'no' && await mpv.getProperty('paused-for-cache') == 'no';
    } catch (_) {
      return false;
    }
  }

  /// How many of a film's frames a second are converted: all of them, at the speed the film is
  /// played at, but no more than at normal speed. Played faster, the film shows every second or
  /// third of its frames.
  ///
  /// Every conversion is work for the graphics processor, which the system needs as well for
  /// putting the window on the display. When that comes late, what moves in the window hitches.
  /// Measured at double speed on a film of 24 frames a second with all 48 converted: 3.1 hitches
  /// a second in the danmaku, against 0.6 at normal speed.
  static double paceOf(double filmRate, Player player) => filmRate * math.min(1, player.state.rate);

  /// Tells Android when the film is played at another speed than before. Answers false when
  /// the session cannot go on at the new pace and has to be set up anew.
  Future<bool> keepPace() async {
    final now = paceOf(filmRate, target.player);
    if ((now - pace).abs() < 0.01) return true;
    try {
      if (!(await Pico.channel.invokeMethod<bool>('stereo.pace', now) ?? false)) return false;
    } catch (_) {
      return false;
    }
    pace = now;
    return true;
  }

  Future<void> pointPlayerAtConverter() {
    moved = true;
    // mpv fills a window of another shape than the film by cutting the film's edges.
    return _point(window: window, size: size, panscan: panscan == null ? null : '1.0');
  }

  /// Answers whether the player is drawing for Flutter again. Where that is, media_kit knows:
  /// it need not be where the player drew when this session began.
  Future<bool> pointPlayerBack() async {
    final texture = output.rect.value;
    try {
      await _point(
        window: '${output.wid.value ?? 0}',
        size: '${texture?.width.toInt() ?? 1}x${texture?.height.toInt() ?? 1}',
        panscan: panscan,
      );
      return (output.wid.value ?? 0) != 0;
    } catch (_) {
      // The player is gone.
      return false;
    }
  }

  /// The order is media_kit's own: the output is taken down, pointed elsewhere and put up again.
  /// So is the lock. media_kit does the same on its own account when Flutter's texture changes,
  /// and two such runs that took turns step by step would leave the player half pointed.
  Future<void> _point({required String window, required String size, required String? panscan}) =>
      output.lock.synchronized(() async {
        await mpv.setProperty('vo', 'null');
        await mpv.setProperty('android-surface-size', size);
        await mpv.setProperty('wid', window);
        if (panscan != null) await mpv.setProperty('panscan', panscan);
        // An output without a window to draw to would bring mpv down. It stays down.
        if (window == '0') return;
        await mpv.setProperty('vo', output.configuration.vo!);
        // A paused film draws nothing until it is asked for the frame it stands on.
        final player = target.player;
        if (!player.state.playing) await player.seek(player.state.position);
      });
}
