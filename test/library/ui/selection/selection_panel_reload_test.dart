import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/state/browse/song_list_providers.dart';
import 'package:hilody/src/library/ui/selection/selection_bar.dart';
import 'package:hilody/src/library/ui/selection/selection_row.dart';
import 'package:hilody/src/library/ui/songs/song_row_placeholder.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/data/track_info_rows.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/icon_button_finders.dart';
import '../add_to_playlist/support/picker_host.dart' show l10nOf;
import '../support/detail_fixture.dart';
import '../support/library_harness.dart';
import '../support/ui_harness.dart';
import 'selection_support.dart';

Finder _inPanel(Finder matching) =>
    find.descendant(of: find.byType(KSelectionPanel), matching: matching);

Future<List<TrackId>> _select(
  WidgetTester tester,
  LibraryHarness h,
  int n,
) async {
  final ids = (await allIds(h)).take(n).toList();
  h.selection.addRange(ids);
  await tester.pump();
  await tester.tap(byIconButton('Show the selected songs'));
  await h.settle(tester, rounds: 3);
  return ids;
}

void main() {
  testWidgets('rows that fail to read say so and Retry reads them', (
    tester,
  ) async {
    var broken = true;
    final h = await pumpLibrary(
      tester,
      initial: '/library/songs',
      selectionBar: const LibrarySelectionBar(),
      overrides: [
        trackRowLoaderProvider.overrideWith((ref) {
          final db = ref.watch(appDatabaseProvider);
          return (ids) async =>
              broken ? throw StateError('rows') : await loadTrackInfos(db, ids);
        }),
      ],
    );
    await addAlbum(h, 'Album 1', 'Artist 1', year: 2001);
    await h.settle(tester);
    await _select(tester, h, 2);
    expect(_inPanel(find.byType(SongRowFailed)), findsNWidgets(2));
    expect(_inPanel(find.byType(SongRowPlaceholder)), findsNothing);

    broken = false;
    await tester.tap(_inPanel(find.text(l10nOf('en').libraryRetry)).first);
    await h.settle(tester, rounds: 3);
    expect(_inPanel(find.byType(SelectedSongRow)), findsNWidgets(2));
    await unmountApp(tester);
  });

  testWidgets('a song renamed by a rescan shows its new name', (tester) async {
    final h = await pumpSelection(tester);
    final ids = await _select(tester, h, 1);
    await tester.runAsync(
      () =>
          (h.db.update(h.db.tracks)
                ..where((t) => t.id.equals(ids.single.value)))
              .write(const TracksCompanion(title: Value('Ocean Eyes'))),
    );
    // The revision is throttled.
    await tester.pump(const Duration(seconds: 2));
    await h.settle(tester, rounds: 3);
    expect(_inPanel(find.text('Ocean Eyes')), findsOneWidget);
    await unmountApp(tester);
  });

  testWidgets('a row sliding out stays hidden when the list rebuilds', (
    tester,
  ) async {
    final h = await pumpSelection(tester);
    final ids = await _select(tester, h, 3);
    final row = find.byType(SelectedSongRow).at(1);
    final box = tester.getRect(row);
    final gesture = await tester.startGesture(
      Offset(box.left + box.width * 0.1, box.center.dy),
    );
    await gesture.moveBy(Offset(box.width * 0.72, 0));
    await gesture.up();
    await tester.pump();
    // The row moves up and is remounted while its slide-out still plays.
    h.selection.remove(ids[0]);
    await tester.pump();
    final opacity = tester.widget<AnimatedOpacity>(
      find
          .ancestor(
            of: find.byType(SelectedSongRow).first,
            matching: find.byType(AnimatedOpacity),
          )
          .first,
    );
    expect(opacity.opacity, 0);
    await tester.pump(KMotion.fast * 2);
    await tester.pump();
    expect(h.selected.ids, [ids[2]]);
    await unmountApp(tester);
  });
}
