import 'package:drift/drift.dart' show Variable;
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderContainer;
import 'package:kanaru/src/database/state/database_providers.dart';
import 'package:kanaru/src/library/state/history/history_providers.dart';
import 'package:kanaru/src/playback/state/playback_data_providers.dart';

import 'library_rows_rig.dart';

/// Plays written by this test (and found again by their device id).
const _deviceId = 'rows-selfcheck';

/// Enough plays that the three songs are ranked 1-3 on a library with a
/// short history; on a long history they still appear, lower in the list.
Future<void> seedPlays(ProviderContainer container, RowsRig r) async {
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
Future<void> removeSeededPlays(ProviderContainer container, RowsRig r) async {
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
