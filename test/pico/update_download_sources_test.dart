import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/bean/dialog/update_available_dialog.dart';
import 'package:kazumi/navigation.dart';
import 'package:kazumi/services/update/auto_updater.dart';
import 'package:kazumi/services/update/update_download_source.dart';

// Upstream reads its releases from a server of its own, which names two places to download a
// package from: GitHub and a mirror. This fork reads its releases straight from GitHub, which
// names itself alone. A review found the dialog offering the mirror all the same, and the
// download ending in "no link found" when it was chosen.

const _package = 'Kazumi_android_9.9.9.apk';

UpdateInfo _release({String? mirror}) => UpdateInfo(
      version: '9.9.9',
      description: 'What is new.',
      downloadUrl: '',
      releaseNotes: '',
      publishedAt: '',
      installationType: InstallationType.androidApk,
      availableInstallationTypes: const [InstallationType.androidApk],
      assets: [
        <String, dynamic>{
          'name': _package,
          'browser_download_url': 'https://github.com/owner/repository/releases/download/9.9.9/$_package',
          'mirror_download_url': ?mirror,
        },
      ],
    );

Future<void> _mountApp(WidgetTester tester) async {
  await tester.pumpWidget(MaterialApp(
    navigatorKey: rootNavigatorKey,
    scaffoldMessengerKey: rootScaffoldMessengerKey,
    navigatorObservers: [KazumiDialog.observer],
    home: const Scaffold(body: Text('home')),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a release that names GitHub alone leaves no source to choose', (tester) async {
    await _mountApp(tester);
    final choice = KazumiDialog.show<UpdateDialogChoice>(
      builder: (_) => UpdateAvailableDialog(updateInfo: _release()),
    );
    await tester.pumpAndSettle();
    expect(find.text('下载源'), findsNothing);
    expect(find.text('镜像'), findsNothing);

    await tester.tap(find.text('更新'));
    await tester.pumpAndSettle();
    expect((await choice)?.source, UpdateDownloadSource.github);
  });

  testWidgets('a release that names a mirror as well offers both, the mirror first', (tester) async {
    await _mountApp(tester);
    final choice = KazumiDialog.show<UpdateDialogChoice>(
      builder: (_) => UpdateAvailableDialog(
        updateInfo: _release(mirror: 'https://mirror.example/$_package'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('下载源'), findsOneWidget);
    // The menu is closed, so this is the source that is chosen.
    expect(find.text('镜像'), findsOneWidget);

    await tester.tap(find.text('更新'));
    await tester.pumpAndSettle();
    expect((await choice)?.source, UpdateDownloadSource.mirror);
  });
}
