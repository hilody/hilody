import 'package:flutter/foundation.dart' show listEquals;

import '../../../database/database.dart';
import '../../domain/info/unreadable_file.dart';
import '../browse/throttled_query.dart';
import '../track_path_sql.dart';

/// Local files in the library whose tags or cover could not be read, ordered
/// by folder and name. A row with a tag error and no revision was never read:
/// its error was a passing one.
///
/// Throttled: it reads every track row, and a scan writes them all along.
Stream<List<UnreadableFile>> watchUnreadableFiles(AppDatabase db) =>
    throttledQuery(
      db,
      {db.tracks, db.sources, db.sourceMounts},
      () => _unreadableFiles(db),
      equals: listEquals,
      interval: Duration.zero,
    );

Future<List<UnreadableFile>> _unreadableFiles(AppDatabase db) => db
    .customSelect(
      'SELECT t.locator, m.root, t.scan_error, t.revision FROM tracks t '
      'JOIN sources s ON s.id = t.source_id '
      'JOIN source_mounts m ON m.source_id = t.source_id '
      "WHERE s.kind = '${SourceKind.local}' "
      "AND t.status = '${TrackStatus.present}' AND t.excluded_at IS NULL "
      'AND (t.scan_error IS NOT NULL OR t.cover_error IS NOT NULL) '
      'ORDER BY m.root, t.locator',
      readsFrom: {db.tracks, db.sources, db.sourceMounts},
    )
    .get()
    .then(
      (rows) => [
        for (final r in rows)
          if (trackFilePath(
                r.readNullable<String>('root'),
                r.read<String>('locator'),
              )
              case final path?)
            (
              path: path,
              reason: r.readNullable<String>('scan_error') == null
                  ? UnreadableReason.cover
                  : r.readNullable<String>('revision') == null
                  ? UnreadableReason.transient
                  : UnreadableReason.broken,
            ),
      ],
    );
