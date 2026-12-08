import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/services/storage/settings_keys.dart';

void main() {
  // 恢复默认播放设置 deletes what the registry lists for the player, and nothing else. A review
  // found a setting of this fork that was kept elsewhere: the level that the player's 超分
  // switch turns on outlived the reset, while the kind of shader went back to upstream's.
  test('a reset of the player\'s settings covers all three that 超分辨率 has on PICO', () {
    final reset = SettingsKeys.byGroup(SettingGroup.player);
    expect(reset, contains(SettingsKeys.defaultSuperResolutionMode));
    expect(reset, contains(SettingsKeys.superResolutionShader));
    expect(reset, contains(SettingsKeys.picoSuperResolutionLevel));
  });

  test('anywhere but on PICO the kind of shader starts as upstream has it', () {
    expect(SettingsKeys.superResolutionShader.resolveDefault(const SettingContext()), 1);
  });

  test('until a level is chosen, the switch has none of its own', () {
    expect(SettingsKeys.picoSuperResolutionLevel.resolveDefault(const SettingContext()), 1);
  });
}
