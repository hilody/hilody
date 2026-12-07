import 'dart:io';
import 'dart:ui' show Size;

import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kanaru/src/database/state/database_providers.dart';
import 'package:kanaru/src/library/domain/browse/list_sort.dart';
import 'package:kanaru/src/library/state/browse/list_prefs_providers.dart';
import 'package:kanaru/src/library/state/history/history_providers.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/playback/domain/repeat_mode.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderContainer;
import 'package:kanaru/src/playback/state/playback_data_providers.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:kanaru/src/playback/state/playback_settings_providers.dart';
import 'package:kanaru/src/database/tables/library_track_tables.dart'
    show TrackStatus;
import 'package:kanaru/src/router/state/router_provider.dart';
import 'package:kanaru/src/screens/settings/state/appearance_settings.dart';

import 'support/harness.dart';
import 'support/library_rows_column.dart';
import 'support/library_rows_lines.dart';
import 'support/library_rows_playing.dart';
import 'support/library_rows_rig.dart';

/// Self-check of the library rows (row lines and number style): album page numbers and empty third line (also at
/// 200 % text), Most played ranks, a song without artist tag in Songs /
/// queue / selection panel / History, an album without artist and year, the
/// AI chat song row, the white playing mark in the queue, the current row
/// while selecting (queue, Songs list and grid), and the column style through
/// a `KRowNumberStyleScope` set here. Each state is asserted (semantics, row
/// params, line texts) next to its screenshot
/// `rowslib-<platform>-<light|dark>-<state>.png` in `$SHOT_DIR` (Android: the
/// app's external files dir, `rowslib-shots/`).
///
/// Needs the fixtures `row_*.flac` of `tool/make_fixtures.sh`. Plays for
/// Most played / History are written through the app's own play log
/// (device id `rows-selfcheck`) and removed at the end. Repeat is set to
/// "one" so the 3 s fixtures keep playing, and the stored repeat mode is put
/// back (a counted repeat is stored too, and `setRepeat` resets it to 0).
/// The queue is replaced and playback paused: the previous queue is not restored, and the
/// replaced queue goes into the saved queues, which keep the newest 20, so
/// with 20 already saved the oldest one is dropped.
///
/// Run (build lock for the compile only, device lock for the run):
/// ```
/// .claude/scripts/it-prepare.sh <ref> <linux|android> library_rows_selfcheck_test.dart
/// SHOT_DIR=<dir> .claude/scripts/it-run.sh <artifact dir>
/// ```
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('library rows: lines, numbers, playing mark, column style', (
    tester,
  ) async {
    if (!Platform.isAndroid) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1400, 900);
      addTearDown(tester.view.reset);
    }
    final semantics = tester.ensureSemantics();
    final app = await startKanaru(tester);
    final r = RowsRig(
      tester,
      app,
      platform: Platform.isAndroid ? 'android' : 'linux',
    );
    final container = app.container;
    final player = container.read(playerControllerProvider);
    final views = container.read(libraryListViewsProvider.notifier);
    final theme0 = container.read(themeChoiceProvider);
    final view0 = container
        .read(libraryListViewsProvider)
        .of(BrowseList.songs)
        .view;
    final repeat0 = container.read(repeatSettingProvider);
    var seeded = false;

    /// Runs every restore step, even when an earlier one throws, then
    /// rethrows the first error.
    Future<void> restore() async {
      Object? first;
      StackTrace? firstTrace;
      Future<void> step(Future<void> Function() body) async {
        try {
          await body();
        } on Object catch (e, st) {
          r.log('restore step failed: $e');
          first ??= e;
          firstTrace ??= st;
        }
      }

      r.selection.clear();
      await step(r.unpinTextScale);
      await step(() async {
        await player.pause();
        await tester.pump(const Duration(milliseconds: 500));
      });
      if (seeded) {
        await step(() async {
          await _removeSeededPlays(container, r);
          seeded = false;
        });
      }
      await step(
        () => container.read(themeChoiceProvider.notifier).set(theme0),
      );
      await step(() => views.setView(BrowseList.songs, view0));
      await step(() => player.setRepeat(repeat0));
      await step(() async {
        container.read(routerProvider).go('/library/songs');
        await tester.pump(const Duration(milliseconds: 300));
      });
      semantics.dispose();
      if (first != null) Error.throwWithStackTrace(first!, firstTrace!);
    }

    addTearDown(() async {
      // Runs after a failure too; the happy path has restored already.
      if (seeded) await _removeSeededPlays(container, r);
    });

    try {
      await r.pinTextScale();
      // The scan may still be running, or older rows of the same files may be
      // marked missing: wait for every fixture to be present.
      final wanted = [...rowsAlbumTracks, rowsNoArtist];
      Map<String, int> present = {};
      await app.pumpUntil(
        () async {
          final rows = await container
              .read(appDatabaseProvider)
              .customSelect(
                'SELECT id, title FROM tracks WHERE status = ?',
                variables: [Variable.withString(TrackStatus.present)],
              )
              .get();
          present = {
            for (final row in rows)
              row.read<String>('title'): row.read<int>('id'),
          };
          return wanted.every(present.containsKey);
        },
        what: 'the row_* fixtures of tool/make_fixtures.sh present in the library',
        timeout: const Duration(seconds: 120),
      );
      for (final t in wanted) {
        r.ids[t] = TrackId(present[t]!);
      }
      await player.setRepeat(RepeatMode.one);
      seeded = true;
      await _seedPlays(container, r);
      await startQueue(r);

      for (final choice in [ThemeChoice.light, ThemeChoice.dark]) {
        await container.read(themeChoiceProvider.notifier).set(choice);
        r.theme = choice.name;
        await r.settle();
        await albumPageStates(r);
        await mostPlayedStates(r);
        await unknownArtistStates(r);
        await chatRowStates(r);
        await queueStates(r);
        await songsViewStates(r);
        await columnStates(r);
      }
    } on Object catch (e, st) {
      // The body's error stays the reported one; a cleanup error is only
      // logged next to it.
      try {
        await restore();
      } on Object catch (cleanup) {
        r.log('cleanup failed after the test failed: $cleanup');
      }
      Error.throwWithStackTrace(e, st);
    }
    await restore();
    // Long phone libraries make the scrolling slow; it must stay under the
    // 30 minute default of it-run.sh so the cleanup above still runs.
  }, timeout: const Timeout(Duration(minutes: 28)));
}

/// Plays written by this test (and found again by their device id).
const _deviceId = 'rows-selfcheck';

/// Enough plays that the three songs are ranked 1-3 on a library with a
/// short history; on a long history they still appear, lower in the list.
Future<void> _seedPlays(ProviderContainer container, RowsRig r) async {
  final writer = container.read(playLogWriterProvider);
  final now = DateTime.now().millisecondsSinceEpoch;
  final counts = {
    rowsAlbumTracks.first: 300,
    rowsAlbumTracks[1]: 200,
    rowsNoArtist: 100,
  };
  for (final e in counts.entries) {
    for (var i = 0; i < e.value; i++) {
      await writer.insertListen(
        trackId: r.ids[e.key]!,
        playedAt: now - i * 1000,
        listenedMs: 60000,
        deviceId: _deviceId,
        now: now,
      );
    }
  }
}

/// Tombstones, then commits, every play this test wrote and every play the
/// app counted for the synthetic fixtures while they played here (they are
/// not the user's music).
Future<void> _removeSeededPlays(ProviderContainer container, RowsRig r) async {
  final db = container.read(appDatabaseProvider);
  final fixtureIds = [for (final id in r.ids.values) id.value].join(',');
  final rows = await db
      .customSelect(
        'SELECT uid FROM play_log WHERE deleted_at IS NULL '
        'AND (device_id = ? OR track_id IN ($fixtureIds))',
        variables: [Variable.withString(_deviceId)],
      )
      .get();
  if (rows.isEmpty) return;
  final store = container.read(historyStoreProvider);
  final batch = await store.removePlays([
    for (final row in rows) row.read<String>('uid'),
  ]);
  if (batch != null) await store.commitBatches([batch]);
}
