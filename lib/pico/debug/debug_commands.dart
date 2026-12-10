import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:kazumi/navigation.dart';
import 'package:kazumi/pico/gaze/gaze_scanner.dart';
import 'package:kazumi/pico/gaze/screen_walk.dart';
import 'package:kazumi/pico/pico.dart';
import 'package:kazumi/pico/stereo/pico_stereo.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:media_kit/media_kit.dart';

/// Test builds only: commands that drive and inspect the app from a PC, with nobody wearing the
/// headset. Release builds do not contain them.
///
///     adb shell am broadcast -a PACKAGE.DEBUG --es method METHOD --es arg ARG
///
///     state                  where the app is and what the gaze scanner sees
///     texts [TEXT]           the text on screen and where it is
///     targets [TEXT]         what the eyes can pick, each with the text on it
///     press TEXT             taps the target with that text on it
///     longpress TEXT         the same, held
///     tap X,Y                a tap at that place
///     drag X1,Y1,X2,Y2[,MS]  a finger that goes down, travels and lifts
///     back                   what the system's back gesture does
///     type TEXT              replaces the text of the field that has the focus
///     submit                 what the keyboard's action key does in that field
///     gaze on|off            paints every gaze target all the time, for screenshots
///     picture NAME           saves what is drawn as NAME.png and says where, for adb pull
///     tune [NAME=NUMBER]     the numbers in PicoTuning; with an argument, changes one and
///                            builds what is on screen anew with it
///     scale [NUMBER]         how many times Material's size everything is drawn; with a number,
///                            changes it and builds the window anew
///     stereo [on|off|fail|stall]
///                            the 3D mode: its switch, what it shows, what the converter has done;
///                            fail has it give up the way a converter that broke would, stall
///                            has the converter's answers go unheard from then on
///     mpv NAME...            properties of the player whose film is on screen, by mpv's names
///                            for them; NAME=VALUE sets one
///     settings TEXT          the app's settings whose names contain TEXT: what is stored for
///                            each, and what it is without that or after a reset; of a password
///                            or an access token, only whether one is stored
///
/// Places are in the view's physical pixels. Taps are made inside the app, so they cannot land in
/// another app's window the way `adb shell input tap` can.
///
/// The same commands are an extension of the Dart VM service, `ext.kazumi.debug` with the
/// parameters `method` and `arg`. PICO OS has been seen to hold broadcasts to an app back for as
/// long as the headset stayed up after a restart; the VM service is not affected by that.
abstract final class DebugCommands {
  static const _device = 9000;
  static int _pointers = 0;

  /// Offers the commands as an extension of the Dart VM service.
  static void serve() {
    developer.registerExtension('ext.kazumi.debug', (_, parameters) async {
      String answer;
      try {
        answer = await run(parameters['method'] ?? '', parameters['arg'] ?? '');
      } catch (error) {
        answer = 'error: $error';
      }
      return developer.ServiceExtensionResponse.result(jsonEncode({'answer': answer}));
    });
  }

  static Future<String> run(String method, String arg) async {
    switch (method) {
      case 'state':
        return _state();
      case 'texts':
        return _onScreen().texts.where((text) => text.text.contains(arg)).join('\n');
      case 'targets':
        return _targets().where((target) => target.text.contains(arg)).join('\n');
      case 'press' || 'longpress':
        return _press(arg, held: method == 'longpress');
      case 'tap':
        final at = _numbers(arg);
        await _gesture([Offset(at[0], at[1])], const Duration(milliseconds: 60));
        return 'tapped ${at[0]},${at[1]}';
      case 'drag':
        final at = _numbers(arg);
        final time = Duration(milliseconds: at.length > 4 ? at[4].round() : 600);
        await _gesture([Offset(at[0], at[1]), Offset(at[2], at[3])], time);
        return 'dragged from ${at[0]},${at[1]} to ${at[2]},${at[3]} in ${time.inMilliseconds} ms';
      case 'back':
        final went = await rootNavigatorKey.currentState?.maybePop() ?? false;
        return went ? 'went back' : 'nothing to go back from';
      case 'type':
        final field = _focusedField();
        if (field == null) return 'no text field has the focus';
        field.userUpdateTextEditingValue(
          TextEditingValue(text: arg, selection: TextSelection.collapsed(offset: arg.length)),
          SelectionChangedCause.keyboard,
        );
        return 'typed "$arg"';
      case 'submit':
        final field = _focusedField();
        if (field == null) return 'no text field has the focus';
        field.performAction(field.widget.textInputAction ?? TextInputAction.done);
        return 'submitted "${field.textEditingValue.text}"';
      case 'gaze':
        await Pico.channel.invokeMethod<void>('gaze.alwaysVisible', arg == 'on');
        return 'gaze targets are ${arg == 'on' ? 'always painted' : 'shown on gaze only'}';
      case 'picture':
        return await Pico.channel.invokeMethod<String>('debug.picture', arg) ?? 'no picture';
      case 'tune':
        return _tune(arg);
      case 'scale':
        final scale = double.tryParse(arg);
        if (scale == null) return 'scale ${await Pico.channel.invokeMethod<double>('scale.get')}';
        await Pico.channel.invokeMethod<void>('scale.set', scale);
        return 'scale set to $scale; the window is being built anew';
      case 'stereo':
        final stereo = PicoStereo.instance;
        if (arg == 'on' || arg == 'off') stereo.wanted.value = arg == 'on';
        // What the converter giving up in the middle of a film leads to.
        if (arg == 'fail') stereo.debugFail();
        // "stall": what a converter that stops answering in the middle of a film leads to.
        final counts = await Pico.channel.invokeMethod<String>('debug.stereo', arg == 'stall' ? arg : null);
        return '${stereo.describe()}\n$counts';
      case 'mpv':
        final mpv = PicoStereo.instance.player?.platform;
        if (mpv is! NativePlayer) return 'no film is on screen';
        final parts = arg.split('=');
        if (parts.length == 2) await mpv.setProperty(parts[0].trim(), parts[1].trim());
        // Several names, separated by blanks, are answered one a line.
        final names = parts.first.trim().split(RegExp(r'\s+'));
        return [for (final name in names) '$name=${await mpv.getProperty(name)}'].join('\n');
      case 'settings':
        final wanted = arg.toLowerCase();
        return [
          for (final key in SettingsKeys.all)
            if (key.name.toLowerCase().contains(wanted))
              // Read as "any value": nothing stored comes back as null, not as the default.
              '${key.name} (${key.group.name}): stored ${describeStored(key, GStorage.getSetting<Object?>(key))}, '
                  'default ${key.resolveDefault(const SettingContext())}',
        ].join('\n');
      default:
        return 'unknown method "$method"';
    }
  }

  /// The settings that hold a password or an access token, told by the names they are stored
  /// under: "webDavPasswd" and "bangumiAccessToken" as of upstream 2.4.9.
  static final _secret = RegExp('pass|token|secret|cookie|credential', caseSensitive: false);

  /// What the `settings` command says is stored under [key]. Of a password or an access token
  /// it says only whether there is one: what these commands answer is pasted into bug reports.
  static String describeStored(SettingKey<Object?> key, Object? value) {
    if (!_secret.hasMatch(key.name)) return '$value';
    return value == null || '$value'.isEmpty ? '(not set)' : '(set, not shown)';
  }

  static final _tunable = <String, ({double Function() read, void Function(double) write})>{
    'dragGain': (read: () => PicoTuning.dragGain, write: (value) => PicoTuning.dragGain = value),
    'seekGrabWidth': (
      read: () => PicoTuning.seekGrabWidth,
      write: (value) => PicoTuning.seekGrabWidth = value,
    ),
    'islandOpacity': (
      read: () => PicoTuning.islandOpacity,
      write: (value) => PicoTuning.islandOpacity = value,
    ),
  };

  static String _tune(String arg) {
    if (arg.isNotEmpty) {
      final parts = arg.split('=');
      final number = _tunable[parts.first.trim()];
      final value = parts.length == 2 ? double.tryParse(parts[1].trim()) : null;
      if (number == null || value == null) return 'expected NAME=NUMBER, with a name from the list';
      number.write(value);
      // Widgets read these numbers while they are built, so everything is built anew.
      unawaited(WidgetsBinding.instance.reassembleApplication());
    }
    return [for (final MapEntry(:key, :value) in _tunable.entries) '$key=${value.read()}'].join('\n');
  }

  static String _state() {
    final view = RendererBinding.instance.renderViews.first.flutterView;
    final scanner = GazeScanner.instance;
    final route = rootNavigatorKey.currentContext?.routeState(listen: false).uri.path;
    return [
      'route ${route ?? 'unknown'}',
      'view ${view.physicalSize.width.round()}x${view.physicalSize.height.round()} px at ${view.devicePixelRatio}x',
      'gaze targets ${scanner.targets.length}, last scan ${scanner.lastScan.inMicroseconds} us',
      'focus ${FocusManager.instance.primaryFocus?.debugLabel ?? 'none'}',
    ].join('\n');
  }

  static Future<String> _press(String text, {required bool held}) async {
    final matches = _targets().where((target) => target.text.contains(text)).toList();
    if (matches.isEmpty) return 'nothing to press shows "$text"';
    // The control named exactly so, else the smallest one that mentions it.
    matches.sort((a, b) {
      final exact = (b.text == text ? 1 : 0) - (a.text == text ? 1 : 0);
      return exact != 0 ? exact : (a.rect.width * a.rect.height).compareTo(b.rect.width * b.rect.height);
    });
    final target = matches.first;
    await _gesture([target.rect.center], Duration(milliseconds: held ? 800 : 60));
    return '${held ? 'held' : 'pressed'} $target';
  }

  /// The gaze targets as of now, each with the text found on it.
  static List<_Placed> _targets() {
    final labels = _onScreen().labels;
    return [
      for (final target in GazeScanner.instance.scan())
        _Placed(
          target.rect,
          labels
              .where((label) => _belongs(label.rect, target.rect))
              .map((label) => label.text)
              .toSet()
              .join(' | '),
        ),
    ];
  }

  /// Whether a piece of text sits on a target: mostly inside it, or wrapped around it the way a
  /// tooltip is around its button.
  static bool _belongs(Rect label, Rect target) {
    final shared = label.intersect(target);
    if (shared.width <= 0 || shared.height <= 0) return false;
    double area(Rect rect) => rect.width * rect.height;
    final smaller = area(label) < area(target) ? area(label) : area(target);
    return area(shared) >= smaller * .5 && area(label) <= area(target) * 4;
  }

  static ({List<_Placed> texts, List<_Placed> labels}) _onScreen() {
    final texts = <_Placed>[], labels = <_Placed>[];
    walkScreen(RendererBinding.instance.renderViews.first, (node, toScreen, clip) {
      if (node is! RenderBox || !node.hasSize) return;
      String? text, label;
      if (node is RenderParagraph) {
        text = node.text.toPlainText();
      } else if (node is RenderEditable) {
        text = node.text?.toPlainText();
      } else if (node is RenderSemanticsAnnotations) {
        // What icon-only controls are called, and what a slider stands at.
        final properties = node.properties;
        label = [properties.tooltip ?? properties.label, properties.value].nonNulls.join(' ');
      }
      final words = (text ?? label)?.trim().replaceAll('\n', ' ') ?? '';
      if (words.isEmpty) return;
      final rect = visibleBox(node, toScreen, clip);
      if (rect.isEmpty) return;
      final placed = _Placed(rect, words);
      labels.add(placed);
      if (text != null) texts.add(placed);
    });
    return (texts: texts, labels: labels);
  }

  static EditableTextState? _focusedField() =>
      FocusManager.instance.primaryFocus?.context?.findAncestorStateOfType<EditableTextState>();

  static List<double> _numbers(String arg) => [for (final part in arg.split(',')) double.parse(part.trim())];

  /// A finger that goes down at the first place, visits the others and lifts, in [time].
  static Future<void> _gesture(List<Offset> places, Duration time) async {
    final view = RendererBinding.instance.renderViews.first.flutterView;
    final pointer = 1000000 + ++_pointers;
    final watch = Stopwatch()..start();
    Offset logical(Offset place) => place / view.devicePixelRatio;
    void send(PointerEvent event) => GestureBinding.instance.handlePointerEvent(event);

    var at = logical(places.first);
    send(PointerDownEvent(
        viewId: view.viewId, pointer: pointer, device: _device, position: at, timeStamp: watch.elapsed));
    const steps = 12;
    final legs = places.length - 1;
    final pause = time ~/ (legs == 0 ? 1 : legs * steps);
    for (var leg = 0; leg < legs; leg++) {
      for (var step = 1; step <= steps; step++) {
        await Future<void>.delayed(pause);
        final next = logical(Offset.lerp(places[leg], places[leg + 1], step / steps)!);
        send(PointerMoveEvent(
            viewId: view.viewId,
            pointer: pointer,
            device: _device,
            position: next,
            delta: next - at,
            timeStamp: watch.elapsed));
        at = next;
      }
    }
    if (legs == 0) await Future<void>.delayed(time);
    send(PointerUpEvent(
        viewId: view.viewId, pointer: pointer, device: _device, position: at, timeStamp: watch.elapsed));
  }
}

/// Words and where they are on screen.
class _Placed {
  const _Placed(this.rect, this.text);

  final Rect rect;
  final String text;

  @override
  String toString() =>
      '${rect.left.round()},${rect.top.round()},${rect.right.round()},${rect.bottom.round()} $text';
}
