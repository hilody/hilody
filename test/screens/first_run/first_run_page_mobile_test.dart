import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/data/scan/scan_folders.dart';
import 'package:hilody/src/library/state/music_folders_providers.dart';
import 'package:hilody/src/platform/data/permissions/android_media_permissions.dart';
import 'package:hilody/src/platform/domain/local_audio_catalog.dart';
import 'package:hilody/src/platform/domain/media_permissions.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../support/async_settle.dart';
import '../../support/icon_button_finders.dart';
import 'support/first_run_host.dart';

const _none = MediaPermissionStatus.denied;
const _ok = MediaPermissionStatus.granted;
const _music = '/storage/emulated/0/Music';

MediaPermissionState _p(
  MediaPermissionStatus audio,
  MediaPermissionStatus images,
) => perms(audio, images);

FakeCatalog _androidCatalog({
  bool withSuggestion = false,
}) => FakeCatalog(android: true)
  ..suggestion = withSuggestion ? _music : null
  ..folders = const [
    AudioFolderSummary(path: _music, audioCount: 10),
    AudioFolderSummary(path: '$_music/Rock', audioCount: 4),
    AudioFolderSummary(path: '$_music/Ringtones', audioCount: 3),
    AudioFolderSummary(path: '/storage/emulated/0/Download', audioCount: 18),
    AudioFolderSummary(path: '/storage/emulated/0/Telegram', audioCount: 41),
  ];

/// Answers the status check only when [answer] completes.
class _SlowPermissions extends FakePermissions {
  _SlowPermissions(super.state);

  final answer = Completer<void>();

  @override
  Future<MediaPermissionState> status() async {
    await answer.future;
    return state;
  }
}

/// The app goes to the background and comes back, step by step as the
/// platform reports it.
void _leaveAndReturn(WidgetTester tester) {
  for (final state in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
}

SetupNextButton _next(WidgetTester tester) =>
    tester.widget<SetupNextButton>(find.byType(SetupNextButton));

void main() {
  group('permissions', () {
    testWidgets('none granted: both rows open, "Allow", the note', (
      tester,
    ) async {
      await pumpFirstRun(tester, android: true);
      expect(find.text('Permissions'), findsOneWidget);
      expect(find.text('Music and audio'), findsOneWidget);
      expect(find.text('Photos and videos'), findsOneWidget);
      expect(find.text('Allow'), findsOneWidget);
      expect(
        find.text(
          'Both are needed to continue. Hilody does not ask for “All files '
          'access”.',
        ),
        findsOneWidget,
      );
      expect(find.byIcon(KIcons.check), findsNothing);
    });

    testWidgets('only music granted: one check and "Allow the missing '
        'permission"', (tester) async {
      await pumpFirstRun(tester, android: true, permission: _p(_ok, _none));
      expect(find.text('Allow the missing permission'), findsOneWidget);
      expect(find.byIcon(KIcons.check), findsOneWidget);
    });

    testWidgets('both granted: collapses to a two-line row', (tester) async {
      await pumpFirstRun(tester, android: true, permission: _p(_ok, _ok));
      expect(find.text('All permissions allowed'), findsOneWidget);
      expect(find.text('Music and audio · Photos and videos'), findsOneWidget);
      expect(find.text('Allow'), findsNothing);
    });

    testWidgets('blocked for good: "Open app settings" and how to turn them '
        'on', (tester) async {
      final h = await pumpFirstRun(
        tester,
        android: true,
        permission: _p(MediaPermissionStatus.permanentlyDenied, _none),
      );
      expect(find.text('Open app settings'), findsOneWidget);
      expect(find.textContaining('Settings › Apps › Hilody'), findsOneWidget);
      await tester.tap(find.text('Open app settings'));
      await tester.pumpAndSettle();
      expect(h.fake.settingsOpened, 1);
    });

    testWidgets('"Allow" asks for music, then photos at once', (tester) async {
      final permissions = FakePermissions(_p(_none, _none))
        ..onAudio = ((s) => _p(_ok, s.images))
        ..onImages = ((s) => _p(s.audio, _ok));
      final h = await pumpFirstRun(
        tester,
        android: true,
        permissions: permissions,
      );
      await tester.tap(find.text('Allow'));
      await tester.pumpAndSettle();
      expect(h.fake.requests, ['audio', 'images']);
      expect(find.text('Allow'), findsNothing);
      expect(find.text('All permissions allowed'), findsOneWidget);
      expect(find.text('Music and audio · Photos and videos'), findsOneWidget);
    });

    testWidgets('music denied once explains why; photos are not asked', (
      tester,
    ) async {
      final h = await pumpFirstRun(tester, android: true);
      await tester.tap(find.text('Allow'));
      await tester.pumpAndSettle();
      expect(h.fake.requests, ['audio']);
      expect(
        find.text('Music permission is needed to find songs on the device.'),
        findsOneWidget,
      );
      expect(find.text('Allow'), findsOneWidget);
    });

    testWidgets('"only some photos" is not granted and says what to do', (
      tester,
    ) async {
      final permissions = FakePermissions(_p(_ok, _none))
        ..onImages = ((s) => _p(s.audio, MediaPermissionStatus.limited));
      await pumpFirstRun(tester, android: true, permissions: permissions);
      await tester.tap(find.text('Allow the missing permission'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Choosing only some photos cannot read cover.jpg: choose “Allow '
          'all”.',
        ),
        findsOneWidget,
      );
      expect(find.byIcon(KIcons.check), findsOneWidget);
      expect(find.text('Allow the missing permission'), findsOneWidget);
    });

    testWidgets('a permanent denial survives the check when the app comes '
        'back', (tester) async {
      // The plugin reports a permanent denial as plain "denied" when read.
      final real = AndroidMediaPermissions(
        sdkInt: () async => 34,
        readStatus: (_) async => PermissionStatus.denied,
        requestPermission: (_) async => PermissionStatus.permanentlyDenied,
      );
      await pumpFirstRun(tester, android: true, permissions: real);
      await tester.tap(find.text('Allow'));
      await tester.pumpAndSettle();
      expect(find.text('Open app settings'), findsOneWidget);

      _leaveAndReturn(tester);
      await tester.pumpAndSettle();
      expect(find.text('Open app settings'), findsOneWidget);
      expect(find.text('Allow'), findsNothing);
    });

    testWidgets('permissions granted in the settings show up on return', (
      tester,
    ) async {
      final h = await pumpFirstRun(
        tester,
        android: true,
        permission: _p(MediaPermissionStatus.permanentlyDenied, _none),
      );
      h.fake.state = _p(_ok, _ok);
      _leaveAndReturn(tester);
      await tester.pumpAndSettle();
      expect(find.text('Open app settings'), findsNothing);
      expect(find.textContaining('All permissions allowed'), findsOneWidget);
    });
  });

  group('folders', () {
    testWidgets('without music permission only the note is shown', (
      tester,
    ) async {
      await pumpFirstRun(
        tester,
        android: true,
        catalog: _androidCatalog(withSuggestion: true),
      );
      expect(
        find.text('Allow music access to see the folders that have music.'),
        findsNWidgets(2),
      );
      expect(find.text('Add folder'), findsNothing);
      expect(find.text('Add excluded folder'), findsNothing);
    });

    testWidgets('the arrow stays hidden until both permissions and a folder '
        'exist', (tester) async {
      final h = await pumpFirstRun(
        tester,
        android: true,
        permission: _p(_ok, _ok),
        catalog: _androidCatalog(),
      );
      expect(_next(tester).visible, isFalse);

      await h.editor.addFolder(_music, fromCatalog: true);
      await tester.pumpAndSettle();
      expect(_next(tester).visible, isTrue);
      expect(_next(tester).onPressed, isNotNull);
    });

    testWidgets('the arrow stays hidden with a folder but a missing photo '
        'permission', (tester) async {
      final h = await pumpFirstRun(
        tester,
        android: true,
        permission: _p(_ok, _none),
        catalog: _androidCatalog(),
      );
      await h.editor.addFolder(_music, fromCatalog: true);
      await tester.pumpAndSettle();
      expect(_next(tester).visible, isFalse);
    });

    testWidgets('the arrow waits for the permission check of a resumed setup', (
      tester,
    ) async {
      final permissions = _SlowPermissions(_p(_ok, _none));
      final h = await pumpFirstRun(
        tester,
        android: true,
        permissions: permissions,
        catalog: _androidCatalog(),
        settle: false,
      );
      await h.editor.addFolder(_music, fromCatalog: true);
      await settleIo(tester);
      expect(_next(tester).visible, isFalse);
      permissions.answer.complete();
      await tester.pumpAndSettle();
      expect(_next(tester).visible, isFalse);
    });

    testWidgets('defaults: Music is chosen and its ringtone folder excluded, '
        'with an estimate', (tester) async {
      final h = await pumpFirstRun(
        tester,
        android: true,
        permission: _p(_ok, _ok),
        catalog: _androidCatalog(withSuggestion: true),
      );
      expect(find.text('Internal storage › Music'), findsOneWidget);
      expect(find.text('Internal storage › Music › Ringtones'), findsOneWidget);
      expect(
        find.text('Hilody scans these folders · about 14 songs'),
        findsOneWidget,
      );
      expect(find.text('14 songs'), findsOneWidget);
      expect(find.text('3 songs'), findsOneWidget);
      expect(await liveScanFolders(h.db), hasLength(1));
      expect(h.fake.requests, isEmpty);
    });

    testWidgets('defaults wait for the music permission', (tester) async {
      final permissions = FakePermissions(_p(_none, _none))
        ..onAudio = ((s) => _p(_ok, s.images))
        ..onImages = ((s) => _p(s.audio, _ok));
      final h = await pumpFirstRun(
        tester,
        android: true,
        permissions: permissions,
        catalog: _androidCatalog(withSuggestion: true),
      );
      expect(await liveScanFolders(h.db), isEmpty);
      await tester.tap(find.text('Allow'));
      await tester.pumpAndSettle();
      expect(await liveScanFolders(h.db), hasLength(1));
      expect(find.text('Internal storage › Music'), findsOneWidget);
    });

    testWidgets('the add picker lists the folders Android found and adds '
        'one folder per opening', (tester) async {
      final h = await pumpFirstRun(
        tester,
        android: true,
        permission: _p(_ok, _ok),
        catalog: _androidCatalog(),
      );
      await tester.tap(find.text('Add folder'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.text('Add music folders'), findsOneWidget);
      expect(
        find.textContaining('Folders with music that Android found.'),
        findsOneWidget,
      );
      expect(find.text('18 songs'), findsOneWidget);
      // At the volume itself nothing can be added.
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );

      await tester.tap(find.text('Download'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use this folder'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(await liveScanFolders(h.db), hasLength(1));
      expect(find.text('Internal storage › Download'), findsOneWidget);

      await tester.tap(find.text('Add folder'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Telegram'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use this folder'));
      await tester.pumpAndSettle();
      expect(await liveScanFolders(h.db), hasLength(2));
      expect(find.text('Internal storage › Telegram'), findsOneWidget);
    });

    testWidgets('cancelling the picker adds nothing', (tester) async {
      final h = await pumpFirstRun(
        tester,
        android: true,
        permission: _p(_ok, _ok),
        catalog: _androidCatalog(),
      );
      await tester.tap(find.text('Add folder'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Download'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(await liveScanFolders(h.db), isEmpty);
    });

    testWidgets('the exclusion picker opens in the chosen folder and lists '
        'only its sub-folders', (tester) async {
      final h = await pumpFirstRun(
        tester,
        android: true,
        permission: _p(_ok, _ok),
        catalog: _androidCatalog(),
      );
      await h.editor.addFolder(_music, fromCatalog: true);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add excluded folder'));
      await tester.pumpAndSettle();
      expect(find.text('Choose a folder to exclude'), findsOneWidget);
      expect(find.text('Rock'), findsOneWidget);
      expect(find.text('Ringtones'), findsOneWidget);
      expect(find.text('Download'), findsNothing);

      await tester.tap(find.text('Ringtones'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Exclude “Ringtones”'));
      await tester.pumpAndSettle();
      expect(find.text('Internal storage › Music › Ringtones'), findsOneWidget);
      expect(find.text('No folder excluded.'), findsNothing);
    });

    testWidgets('a removed Music folder can be added again from the picker', (
      tester,
    ) async {
      final catalog = FakeCatalog(android: true)
        ..folders = const [
          AudioFolderSummary(path: '$_music/A', audioCount: 1),
          AudioFolderSummary(path: '$_music/B', audioCount: 1),
        ];
      final h = await pumpFirstRun(
        tester,
        android: true,
        permission: _p(_ok, _ok),
        catalog: catalog,
      );
      await h.editor.addFolder(_music, fromCatalog: true);
      await tester.pumpAndSettle();
      await tester.tap(byIconButton('Remove Music'));
      await tester.pumpAndSettle();
      expect(await liveScanFolders(h.db), isEmpty);

      await tester.tap(find.text('Add folder'));
      await tester.pumpAndSettle();
      expect(find.text('2 songs · 2 folders'), findsOneWidget);
      await tester.tap(find.text('Music'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use this folder'));
      await tester.pumpAndSettle();
      expect(await liveScanFolders(h.db), hasLength(1));
    });

    testWidgets('a folder inside a music folder is listed but cannot be '
        'used, and no refusal is shown', (tester) async {
      final catalog = FakeCatalog(
        android: true,
      )..folders = const [AudioFolderSummary(path: '$_music/A', audioCount: 1)];
      final h = await pumpFirstRun(
        tester,
        android: true,
        permission: _p(_ok, _ok),
        catalog: catalog,
      );
      await h.editor.addFolder(_music, fromCatalog: true);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add folder'));
      await tester.pumpAndSettle();
      // The page behind lists the chosen folder too: tap the picker's row.
      await tester.tap(find.text('Music').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('A'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(
                FilledButton,
                'Already inside a music folder',
              ),
            )
            .onPressed,
        isNull,
      );
      expect([for (final f in await liveScanFolders(h.db)) f.root], [_music]);
      expect(find.textContaining('already inside'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('MediaStore is read once for all the lists', (tester) async {
      final catalog = _androidCatalog(withSuggestion: true);
      final h = await pumpFirstRun(
        tester,
        android: true,
        permission: _p(_ok, _ok),
        catalog: catalog,
      );
      await h.editor.excludeFolder(
        (await h.container.read(musicFoldersProvider.future)).single,
        '$_music/Rock',
        fromCatalog: true,
      );
      await tester.pumpAndSettle();
      // One shared read for the lists, one for the defaults.
      expect(catalog.audioFolderReads, lessThanOrEqualTo(2));
    });

    testWidgets('a chosen folder stays listed and enterable in the picker', (
      tester,
    ) async {
      final catalog = FakeCatalog(android: true)
        ..folders = const [AudioFolderSummary(path: _music, audioCount: 10)];
      final h = await pumpFirstRun(
        tester,
        android: true,
        permission: _p(_ok, _ok),
        catalog: catalog,
      );
      await h.editor.addFolder(_music, fromCatalog: true);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add folder'));
      await tester.pumpAndSettle();
      expect(find.text('Already a music folder · 10 songs'), findsOneWidget);
      await tester.tap(find.text('Already a music folder · 10 songs'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Already a music folder'),
            )
            .onPressed,
        isNull,
      );
    });

    testWidgets('theme opens a bottom sheet on a phone', (tester) async {
      await pumpFirstRun(tester, android: true, width: 400);
      await tester.tap(find.text('Theme'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
    });
  });
}
