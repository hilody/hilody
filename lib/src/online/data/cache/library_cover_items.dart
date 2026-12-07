import 'package:drift/drift.dart' show Variable;

import '../../../database/app_database.dart';
import '../../../media/domain/remote_covers.dart';

/// A plugin `sources` row: the install id and the account of its tracks.
typedef PluginSourceKey = ({String root, String? account});

/// The item keys (`remoteCoverItemKey`) of every remote track row of the
/// plugin source [installId] / [account]: the covers the library still needs.
/// Throws when the database cannot be read; the caller then deletes nothing.
Future<Set<String>> libraryCoverItems(
  AppDatabase db, {
  required String installId,
  required String? account,
}) async {
  final rows = await db
      .customSelect(
        'SELECT t.locator AS locator FROM tracks t '
        'JOIN sources s ON s.id = t.source_id '
        "WHERE t.status = 'remote' AND s.kind = 'plugin' AND s.root = ? "
        'AND s.account IS ?',
        variables: [Variable<String>(installId), Variable<String>(account)],
      )
      .get();
  // Hashing every row in one go would hold the UI isolate: work in chunks.
  final keys = <String>{};
  for (final (i, r) in rows.indexed) {
    keys.add(
      remoteCoverItemKey(
        RemoteCoverRef(
          installId: installId,
          kind: RemoteCoverKind.track,
          itemId: r.read<String>('locator'),
        ),
      ),
    );
    if (i % _chunk == _chunk - 1) await Future<void>.delayed(Duration.zero);
  }
  return keys;
}

/// Rows hashed between two breaks.
const _chunk = 1000;

/// Every plugin source that still has remote track rows. Throws when the
/// database cannot be read.
Future<List<PluginSourceKey>> pluginSourcesWithTracks(AppDatabase db) async {
  final rows = await db
      .customSelect(
        'SELECT s.root AS root, s.account AS account FROM sources s '
        "WHERE s.kind = 'plugin' AND s.root IS NOT NULL AND EXISTS "
        "(SELECT 1 FROM tracks t WHERE t.source_id = s.id "
        "AND t.status = 'remote')",
      )
      .get();
  return [
    for (final r in rows)
      (root: r.read<String>('root'), account: r.read<String?>('account')),
  ];
}
