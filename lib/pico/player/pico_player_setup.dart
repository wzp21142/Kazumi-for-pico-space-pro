import 'package:kazumi/pico/pico.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

/// What a new player is told on PICO before it plays, on top of what upstream tells it.
Future<void> picoPreparePlayer(NativePlayer mpv) async {
  if (!Pico.available) return;
  // mpv compiles its shaders anew for every player, and for 超分辨率's they are large. It keeps
  // what it compiled for the next time, given a folder to keep it in, and on Android it has none
  // of its own. This one is among the app's temporary files, which the system may clear.
  await mpv.setProperty('gpu-shader-cache-dir', path.join((await getTemporaryDirectory()).path, 'mpv-shaders'));
}
