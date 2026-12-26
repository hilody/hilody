import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/library/data/library_overview_query.dart';
import 'package:hilody/src/library/data/search/ai_source_filter_query.dart';
import 'package:hilody/src/library/data/search/track_lookup_query.dart';
import 'package:hilody/src/library/data/search/track_search_query.dart';

import '../../database/support/test_db.dart';

const _kinds = {'local', 'plugin'};

class _Selects extends QueryInterceptor {
  final seen = <({String sql, List<Object?> args})>[];

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    seen.add((sql: statement, args: args));
    return executor.runSelect(statement, args);
  }
}

/// While no source is kept from the AI, what the AI reads runs the statements
/// of the unfiltered readers, with their plans.
void main() {
  late AppDatabase db;
  late _Selects selects;

  setUp(() async {
    selects = _Selects();
    db = AppDatabase(
      NativeDatabase.memory(setup: configureConnection).interceptWith(selects),
    );
    addTearDown(db.close);
    await addSource(db);
  });

  /// The statements of [read], without the look at the sources.
  Future<List<({String sql, List<Object?> args})>> run(
    Future<Object?> Function() read,
  ) async {
    selects.seen.clear();
    await read();
    return [
      for (final s in selects.seen)
        if (!s.sql.startsWith('SELECT 1 FROM sources')) s,
    ];
  }

  Map<String, Future<Object?> Function(Set<String>?)> readers() => {
    'overview': (kinds) => LibraryOverviewQuery(db, kinds: kinds).read(),
    'search': (kinds) =>
        TrackSearchQuery(db, kinds: kinds).searchTracks('word'),
    'lookup': (kinds) => TrackLookupQuery(db, kinds: kinds).visibleOf([1, 2]),
  };

  test('no source kept from the AI: the unfiltered statements', () async {
    for (final MapEntry(:key, value: read) in readers().entries) {
      final own = await run(() => read(null));
      final ai = await run(() => read(_kinds));
      expect(
        [for (final s in ai) (s.sql, '${s.args}')],
        [for (final s in own) (s.sql, '${s.args}')],
        reason: key,
      );
    }
    final filter = AiSourceFilterQuery(db, _kinds);
    expect(await run(() => filter.blockedOf([1, 2])), isEmpty);
    expect(await run(filter.anyBlocked), isEmpty);
    expect(await run(filter.blockedPlaylistCounts), isEmpty);
  });

  test('the overview the AI reads keeps the covering index', () async {
    final statement = (await run(LibraryOverviewQuery(db, kinds: _kinds).read))
        .single;
    final rows = await db
        .customSelect(
          'EXPLAIN QUERY PLAN ${statement.sql}',
          variables: [for (final a in statement.args) Variable(a)],
        )
        .get();
    final plan = [for (final r in rows) r.read<String>('detail')];
    // The song count and the duration.
    expect(
      plan,
      contains('SCAN t USING COVERING INDEX tracks_visible'),
      reason: '$plan',
    );
    expect(
      plan.any((d) => d.contains('tracks_source')),
      isFalse,
      reason: '$plan',
    );
  });

  test('a source kept from the AI narrows every statement', () async {
    await addSource(db, kind: 'webdav');
    for (final MapEntry(:key, value: read) in readers().entries) {
      final ai = await run(() => read(_kinds));
      expect(
        ai.every((s) => s.sql.contains('SELECT id FROM sources')),
        isTrue,
        reason: key,
      );
    }
    final filter = AiSourceFilterQuery(db, _kinds);
    expect(await run(() => filter.blockedOf([1])), hasLength(1));
    expect(await run(filter.anyBlocked), hasLength(1));
    expect(await run(filter.blockedPlaylistCounts), hasLength(1));
  });
}
