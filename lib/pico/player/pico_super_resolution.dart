import 'dart:async';

import 'package:flutter/material.dart';
import 'package:kazumi/bean/settings/settings_list.dart';
import 'package:kazumi/pages/player/controller/player_super_resolution.dart';
import 'package:kazumi/pages/player/player_controller.dart';
import 'package:kazumi/pico/stereo/pico_stereo.dart';
import 'package:kazumi/services/storage/storage.dart';

/// 超分辨率 on PICO: a switch in the player, its choices in the app's settings.
///
/// Upstream's button in the player opens a dialog with the level and the kind of shader to
/// choose from. Here the button only switches on and off, which is all that is wanted while
/// watching and takes one pinch. What it switches on is chosen in the settings
/// (设置 › 播放设置 › 超分辨率).
abstract final class PicoSuperResolution {
  // Upstream's setting says what the player draws with, and "off" is one of its values. This
  // one, which upstream does not have, says what the switch turns on, and outlasts switching
  // off. As long as nothing was chosen, it holds "off".
  static final _level = SettingKey<int>(
    'picoSuperResolutionLevel',
    SuperResolutionMode.off.storageValue,
    group: SettingGroup.player,
  );

  static SuperResolutionMode get _inUse =>
      SuperResolutionMode.fromStorageValue(GStorage.getSetting<int>(SettingsKeys.defaultSuperResolutionMode));

  /// What the switch turns on: what was chosen in the settings. Before anything was, what is on
  /// already, and else upstream's lighter level.
  static SuperResolutionMode get level {
    final chosen = SuperResolutionMode.fromStorageValue(GStorage.getSetting<int>(_level));
    if (chosen != SuperResolutionMode.off) return chosen;
    final inUse = _inUse;
    return inUse != SuperResolutionMode.off ? inUse : SuperResolutionMode.efficiency;
  }

  /// From the settings. Where the picture is being sharpened, it is sharpened at the new level
  /// from the next film on.
  static Future<void> choose(SuperResolutionMode level) async {
    final on = _inUse != SuperResolutionMode.off;
    await GStorage.putSetting<int>(_level, level.storageValue);
    if (on) await GStorage.putSetting<int>(SettingsKeys.defaultSuperResolutionMode, level.storageValue);
  }

  /// The player's button.
  static Future<void> toggle(PlayerController player) async {
    final now = player.playback.superResolutionMode;
    final next = now == SuperResolutionMode.off ? level : SuperResolutionMode.off;
    // What was on is what the switch turns on again.
    if (now != SuperResolutionMode.off) await GStorage.putSetting<int>(_level, now.storageValue);
    await GStorage.putSetting<int>(SettingsKeys.defaultSuperResolutionMode, next.storageValue);
    await player.setShader(next);
  }
}

/// The level to choose in the settings, in place of upstream's choice, which has "off" among
/// its levels.
class PicoSuperResolutionLevel extends StatefulWidget {
  const PicoSuperResolutionLevel({super.key});

  @override
  State<PicoSuperResolutionLevel> createState() => _PicoSuperResolutionLevelState();
}

class _PicoSuperResolutionLevelState extends State<PicoSuperResolutionLevel> {
  late SuperResolutionMode _level = PicoSuperResolution.level;

  @override
  Widget build(BuildContext context) => SettingsRadioSection<SuperResolutionMode>(
        title: const Text('档位'),
        bottomInfo: Text([
          '在播放界面用“超分”按钮开关。',
          // The player sharpens every frame before 3D gets it.
          if (PicoStereo.instance.possible.value) '与 3D 同时开启时可能存在性能压力，画面可能不流畅。',
        ].join()),
        groupValue: _level,
        onChanged: (level) {
          if (level == null) return;
          unawaited(PicoSuperResolution.choose(level));
          setState(() => _level = level);
        },
        tiles: [
          for (final level in SuperResolutionMode.values)
            if (level != SuperResolutionMode.off)
              SettingsTile<SuperResolutionMode>.radioTile(
                title: Text(level.label),
                description: level.description == null ? null : Text(level.description!),
                radioValue: level,
              ),
        ],
      );
}
