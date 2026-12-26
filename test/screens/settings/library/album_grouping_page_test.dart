import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/scan/album_grouping.dart';
import 'package:hilody/src/library/state/scan/album_grouping_settings.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../database/support/test_db.dart';
import '../../../support/icon_button_finders.dart';
import 'library_host.dart';

class _RecordingGroupingRunner extends AlbumGroupingRunner {
  _RecordingGroupingRunner({required super.db, required super.grouping});

  int runs = 0;

  @override
  Future<void> run({Set<String>? baseTitleKeys}) async {
    runs++;
  }
}

void main() {
  testWidgets('toggling switches updates settings and triggers grouping pass '
      'without re-reading tags', (tester) async {
    final db = openTestDb();
    addTearDown(db.close);
    late _RecordingGroupingRunner runner;
    final watcher = Provider<void>((ref) {
      listenAlbumGrouping(ref, ref.watch(albumGroupingRunnerProvider));
    });

    final h = await openLibrary(
      tester,
      location: SettingsPaths.albumGrouping,
      size: const Size(400, 1200),
      overrides: [
        albumGroupingRunnerProvider.overrideWith((ref) {
          runner = _RecordingGroupingRunner(
            db: db,
            grouping: () => ref.read(currentAlbumGroupingProvider),
          );
          return runner;
        }),
      ],
    );
    // Wire the same listener scanControllerProvider attaches in production.
    final sub = h.settings.container.listen(watcher, (_, _) {});
    addTearDown(sub.close);

    expect(find.text('Album grouping'), findsWidgets);
    expect(h.settings.container.read(albumByAlbumArtistProvider), isTrue);
    expect(h.settings.container.read(albumByYearProvider), isFalse);

    await tester.tap(find.text('Split by year'));
    await tester.pumpAndSettle();
    expect(h.settings.store.read('library.album_by_year'), isTrue);
    expect(runner.runs, 1);
    expect(h.scanner.rescans, 0);

    await tester.tap(find.text('Split by album artist'));
    await tester.pumpAndSettle();
    expect(h.settings.store.read('library.album_by_album_artist'), isFalse);
    expect(runner.runs, 2);
    expect(h.scanner.rescans, 0);
  });

  testWidgets('Regroup albums runs the grouping pass without re-reading tags', (
    tester,
  ) async {
    final db = openTestDb();
    addTearDown(db.close);
    late _RecordingGroupingRunner runner;
    final h = await openLibrary(
      tester,
      location: SettingsPaths.albumGrouping,
      size: const Size(400, 1200),
      overrides: [
        albumGroupingRunnerProvider.overrideWith((ref) {
          runner = _RecordingGroupingRunner(
            db: db,
            grouping: () => const AlbumGrouping(),
          );
          return runner;
        }),
      ],
    );

    await tester.tap(find.text('Regroup albums'));
    await tester.pump();
    expect(runner.runs, 1);
    expect(h.scanner.rescans, 0);
    expect(
      find.text(
        'Updating album grouping in the background (without re-reading tags)',
      ),
      findsOneWidget,
    );
  });

  testWidgets('the regroup row shows the focus ring', (tester) async {
    await openLibrary(
      tester,
      location: SettingsPaths.albumGrouping,
      size: const Size(400, 1200),
    );
    final ring = find.ancestor(
      of: find.text('Regroup albums'),
      matching: find.byType(KFocusRing),
    );
    bool focused() =>
        ring.evaluate().isNotEmpty &&
        tester.widget<KFocusRing>(ring.first).focused;
    for (var i = 0; i < 12 && !focused(); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(focused(), isTrue);
  });

  testWidgets('Library row shows active summary and opens Album grouping', (
    tester,
  ) async {
    final h = await openLibrary(tester);
    expect(find.text('Album artist'), findsOneWidget);

    await h.settings.store.write('library.album_by_year', true);
    await tester.pumpAndSettle();
    expect(find.text('Album artist · Year'), findsOneWidget);

    await h.settings.store.write('library.album_by_album_artist', false);
    await tester.pumpAndSettle();
    expect(find.text('Year'), findsOneWidget);

    await h.settings.store.write('library.album_by_year', false);
    await tester.pumpAndSettle();
    expect(find.text('Album title only'), findsOneWidget);

    await tester.tap(find.text('Album grouping'));
    await tester.pumpAndSettle();
    expect(h.settings.router.state.uri.toString(), SettingsPaths.albumGrouping);

    await tester.tap(byIconButton('Back'));
    await tester.pumpAndSettle();
    expect(h.settings.router.state.uri.toString(), SettingsPaths.library);
  });
}
