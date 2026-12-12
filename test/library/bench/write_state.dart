import 'package:drift/drift.dart' show Variable;
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/library/data/scan/library_counts.dart';

import 'library_scale_fixture.dart';

/// Reads the state a write path left behind and checks that the Library
/// counts follow the writes. Only columns every schema has are digested, so
/// the state of two commits compares; the expected visible count is computed
/// from the columns (and, when they exist, the user columns), not from the
/// predicate under test.
class StateChecker {
  StateChecker(this.db, this.hasLibraryColumns, this.problems);

  final AppDatabase db;
  final bool hasLibraryColumns;
  final List<String> problems;

  /// The statuses with their duplicate flag, and the three Library counts.
  Future<String> state() async {
    final rows = await db
        .customSelect(
          'SELECT status, dup_hidden, count(*) AS n, sum(id) AS s FROM tracks '
          'GROUP BY 1, 2 ORDER BY 1, 2',
        )
        .get();
    final counts = await countsForFinished(db);
    return '${[for (final r in rows) '${r.data['status']}/${r.data['dup_hidden']}/${r.data['n']}/${r.data['s']}'].join(';')}'
        '|${counts.tracks}/${counts.albums}/${counts.artists}';
  }

  /// Songs that should be in the Library: not a duplicate copy, and either
  /// `present` (and not taken out) or `remote` and put in.
  Future<int> expectedVisible() async {
    final present = hasLibraryColumns
        ? "status = 'present' AND excluded_at IS NULL"
        : "status = 'present'";
    final remote = hasLibraryColumns
        ? " OR (status = 'remote' AND in_library = 1)"
        : '';
    final row = await db
        .customSelect(
          'SELECT count(*) AS n FROM tracks WHERE dup_hidden = 0 '
          'AND (($present)$remote)',
        )
        .getSingle();
    return row.read<int>('n');
  }

  /// [state] after [label], and a problem when the Library count is not the
  /// expected one.
  Future<String> check(String label) async {
    final expected = await expectedVisible();
    final counts = await countsForFinished(db);
    if (counts.tracks != expected) {
      problems.add(
        '$label: library has ${counts.tracks} songs, '
        'expected $expected',
      );
    }
    return state();
  }

  /// Songs the Library counts say it holds.
  Future<int> visible() async => (await countsForFinished(db)).tracks;

  Future<int> count(String where) async {
    final row = await db
        .customSelect('SELECT count(*) AS n FROM tracks WHERE $where')
        .getSingle();
    return row.read<int>('n');
  }

  /// Ids of the rows matching [where], ascending.
  Future<List<int>> ids(String where) async => [
    for (final r
        in await db
            .customSelect('SELECT id FROM tracks WHERE $where ORDER BY id')
            .get())
      r.read<int>('id'),
  ];

  /// Entry count and track-id sum of each playlist in [playlistIds]; a problem
  /// when one does not hold [expected] entries.
  Future<String> entries(
    String label,
    List<int> playlistIds,
    int expected,
  ) async {
    final out = <String>[];
    for (final id in playlistIds) {
      final r = await db
          .customSelect(
            'SELECT count(*) AS n, coalesce(sum(track_id), 0) AS s FROM '
            'playlist_entries WHERE playlist_id = ?',
            variables: [Variable.withInt(id)],
          )
          .getSingle();
      if (r.read<int>('n') != expected) {
        problems.add(
          '$label: playlist $id has ${r.read<int>('n')} entries, '
          'expected $expected',
        );
      }
      out.add('${r.read<int>('n')}/${r.read<int>('s')}');
    }
    return out.join(';');
  }
}

/// A source's `in_library` filter for picking remote rows that are not yet in
/// the Library (all of them on a schema without the column).
String notInLibrary(SeededLibrary seeded) =>
    seeded.hasLibraryColumns ? ' AND in_library = 0' : '';
