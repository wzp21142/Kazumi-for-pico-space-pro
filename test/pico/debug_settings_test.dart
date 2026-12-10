import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/pico/debug/debug_commands.dart';
import 'package:kazumi/services/storage/settings_keys.dart';

void main() {
  // What the debug commands answer is pasted into bug reports. A review found the `settings`
  // command printing the WebDAV password and the Bangumi access token as they are stored.
  test('of a password or an access token, only whether one is stored is said', () {
    for (final key in [SettingsKeys.webDavPassword, SettingsKeys.bangumiAccessToken]) {
      final set = DebugCommands.describeStored(key, 'hunter2');
      final notSet = DebugCommands.describeStored(key, '');
      expect(set, isNot(contains('hunter2')));
      expect(set, isNot(notSet));
      expect(DebugCommands.describeStored(key, null), notSet);
    }
  });

  test('any other setting is shown as it is stored', () {
    expect(DebugCommands.describeStored(SettingsKeys.webDavUsername, 'someone'), 'someone');
    expect(DebugCommands.describeStored(SettingsKeys.superResolutionShader, 2), '2');
    expect(DebugCommands.describeStored(SettingsKeys.superResolutionShader, null), 'null');
  });
}
