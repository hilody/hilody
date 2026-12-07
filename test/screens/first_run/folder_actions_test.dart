import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/screens/first_run/ui/folder_actions.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:kanaru/src/platform/domain/media_permissions.dart';
import 'package:kanaru/src/platform/domain/local_audio_catalog.dart';

import '../../support/icon_button_finders.dart';
import 'support/first_run_host.dart';

/// Records which paths the editor had to resolve itself: a path that came
/// from the MediaStore sheet is already canonical and is not resolved.
class _ResolvingCatalog extends FakeCatalog {
  _ResolvingCatalog({super.android});

  final resolved = <String>[];

  @override
  Future<String> canonicalize(String path) async {
    resolved.add(path);
    return path;
  }
}

const _ok = MediaPermissionStatus.granted;
const _music = '/storage/emulated/0/Music';

void main() {
  test('baseName falls back to the path for /', () {
    expect(baseName('/'), '/');
    expect(baseName('/a/b/'), 'b');
    expect(baseName('/a/b'), 'b');
  });

  test('topLevelPicks puts parents first and drops nested picks', () {
    expect(
      topLevelPicks(['/m/Rock', '/m', '/x/y', '/x/y/z', '/mm']),
      unorderedEquals(['/m', '/x/y', '/mm']),
    );
    expect(topLevelPicks(['/m/Rock', '/m']).first, '/m');
    expect(topLevelPicks(const []), isEmpty);
  });

  test('English counts use plurals', () {
    final en = lookupAppLocalizations(const Locale('en'));
    expect(en.scanSetupFolderSongs(1), '1 song');
    expect(en.scanSetupFolderSongs(2), '2 songs');
    expect(
      en.scanSetupFoldersHintCount(1),
      'Hilody scans these folders · about 1 song',
    );
    expect(
      lookupAppLocalizations(const Locale('vi')).scanSetupFolderSongs(1),
      '1 bài',
    );
  });

  group('the editor checks a path only when it came from the dialog', () {
    testWidgets('add folder: dialog pick is resolved', (tester) async {
      final catalog = _ResolvingCatalog();
      await pumpFirstRun(tester, catalog: catalog);
      catalog.picks.add('/home/u/Music');
      await tester.tap(find.text('Add folder…'));
      await tester.pumpAndSettle();
      expect(catalog.resolved, ['/home/u/Music']);
      expect(find.text('~/Music'), findsWidgets);
    });

    testWidgets('add folder: sheet pick is taken as it is', (tester) async {
      final catalog = _ResolvingCatalog(android: true)
        ..folders = const [AudioFolderSummary(path: _music, audioCount: 10)];
      await pumpFirstRun(
        tester,
        android: true,
        permission: perms(_ok, _ok),
        catalog: catalog,
      );
      await tester.tap(find.text('Add folder'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Music').last);
      await tester.pump();
      await tester.tap(find.text('Add 1'));
      await tester.pumpAndSettle();
      expect(find.text('Internal storage › Music'), findsOneWidget);
      expect(catalog.resolved, isEmpty);
    });

    testWidgets('add exclusion: dialog pick is resolved', (tester) async {
      final catalog = _ResolvingCatalog()..suggestion = '/home/u/Music';
      await pumpFirstRun(tester, catalog: catalog);
      catalog.resolved.clear();
      catalog.picks.add('/home/u/Music/Live');
      await tester.tap(find.text('Add excluded folder…'));
      await tester.pumpAndSettle();
      expect(catalog.resolved, ['/home/u/Music']);
      expect(find.text('~/Music/Live'), findsOneWidget);
    });

    testWidgets('add exclusion: sheet pick is taken as it is', (tester) async {
      final catalog = _ResolvingCatalog(android: true)
        ..folders = const [
          AudioFolderSummary(path: _music, audioCount: 10),
          AudioFolderSummary(path: '$_music/Rock', audioCount: 4),
        ];
      final h = await pumpFirstRun(
        tester,
        android: true,
        permission: perms(_ok, _ok),
        catalog: catalog,
      );
      await h.editor.addFolder(_music, fromCatalog: true);
      await tester.pumpAndSettle();
      catalog.resolved.clear();
      await tester.tap(find.text('Add excluded folder'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rock'));
      await tester.pump();
      await tester.tap(find.text('Add 1'));
      await tester.pumpAndSettle();
      expect(find.text('Internal storage › Music › Rock'), findsOneWidget);
      expect(catalog.resolved, isEmpty);
    });
  });

  group('with one fixed folder (iOS)', () {
    const documents = '/home/u/Documents';

    testWidgets('a removed folder comes back with Add folder', (tester) async {
      final catalog = FakeCatalog(fixed: true)..suggestion = documents;
      await pumpFirstRun(tester, catalog: catalog, width: 400);
      expect(find.text('~/Documents'), findsOneWidget);
      await tester.tap(byIconButton('Remove Documents'));
      await tester.pumpAndSettle();
      expect(find.text('~/Documents'), findsNothing);
      await tester.tap(find.text('Add folder'));
      await tester.pumpAndSettle();
      expect(find.text('~/Documents'), findsOneWidget);
      expect(catalog.pickStarts, isEmpty);
    });

    testWidgets('Add excluded folder says it cannot', (tester) async {
      final catalog = FakeCatalog(fixed: true)..suggestion = documents;
      await pumpFirstRun(tester, catalog: catalog, width: 400);
      await tester.tap(find.text('Add excluded folder'));
      await tester.pump();
      expect(find.text('Could not load this section.'), findsOneWidget);
      expect(catalog.pickStarts, isEmpty);
      await tester.pumpAndSettle();
    });
  });
}
