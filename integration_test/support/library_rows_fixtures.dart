import 'package:drift/drift.dart' show Variable;
import 'package:kanaru/src/database/state/database_providers.dart';
import 'package:kanaru/src/database/tables/library_track_tables.dart'
    show TrackStatus;
import 'package:kanaru/src/media/domain/track_id.dart';

import 'library_rows_rig.dart';

/// Waits until every `row_*` fixture of `tool/make_fixtures.sh` is a present
/// track and fills [RowsRig.ids] with their ids. The scan may still be
/// running, or older rows of the same files may be marked missing, so only
/// rows with the status `present` count.
Future<void> waitForRowFixtures(RowsRig r) async {
  final wanted = [...rowsAlbumTracks, rowsNoArtist];
  Map<String, int> present = {};
  await r.app.pumpUntil(
    () async {
      final rows = await r.container
          .read(appDatabaseProvider)
          .customSelect(
            'SELECT id, title FROM tracks WHERE status = ?',
            variables: [Variable.withString(TrackStatus.present)],
          )
          .get();
      present = {
        for (final row in rows) row.read<String>('title'): row.read<int>('id'),
      };
      return wanted.every(present.containsKey);
    },
    what: 'the row_* fixtures of tool/make_fixtures.sh present in the library',
    timeout: const Duration(seconds: 120),
  );
  for (final t in wanted) {
    r.ids[t] = TrackId(present[t]!);
  }
}
