import 'package:drift/drift.dart'
    show ApplyInterceptor, QueryExecutor, QueryInterceptor, Variable;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/database/state/database_providers.dart';
import 'package:kanaru/src/library/domain/browse/list_sections.dart';
import 'package:kanaru/src/library/domain/browse/list_sort.dart';
import 'package:kanaru/src/library/domain/browse/sort_order.dart';
import 'package:kanaru/src/library/domain/browse/song_scope.dart';
import 'package:kanaru/src/library/state/browse/song_list_providers.dart';
import 'package:kanaru/src/media/domain/track_id.dart';

import '../../database/support/test_db.dart';
import '../../support/async_settle.dart';
import 'support/library_fixture.dart';
import 'support/query_counter.dart';
import 'support/wait.dart';

const _tick = Duration(milliseconds: 15);

void main() {
  late AppDatabase db;
  late QueryCounter counter;
  late ProviderContainer c;
  late int src;

  setUp(() async {
    counter = QueryCounter();
    db = openCountingDb(counter);
    addTearDown(db.close);
    src = await addSource(db);
    c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        browseRefreshIntervalProvider.overrideWithValue(_tick),
      ],
    );
    addTearDown(c.dispose);
  });

  Future<int> add(String name, {int? year}) => addLibraryTrack(
    db,
    source: src,
    locator: '$name.flac',
    title: name,
    year: year,
  );

  SongListKey key(SortCriterion by) =>
      (scope: const SongScope.all(), sort: SortOrder.by(by), filter: '');

  List<T> collect<T>(ProviderListenable<AsyncValue<T>> provider) {
    final seen = <T>[];
    c.listen<AsyncValue<T>>(provider, (_, next) {
      final v = next.value;
      if (v != null) seen.add(v);
    }, fireImmediately: true);
    return seen;
  }

  test(
    'emits ids and groups together, then the new ones after a write',
    () async {
      final a = await add('apple');
      final seen = collect(songListDataProvider(key(SortCriterion.title)));
      await until(() => seen.isNotEmpty);
      expect(seen.single.ids, [TrackId(a)]);
      expect(seen.single.sections.runs.single.key, SectionKey.letter('A'));
      await add('banana');
      await until(() => seen.length == 2);
      expect(seen.last.ids, hasLength(2));
      expect(seen.last.sections.total, 2);
      expect(seen.last.sections.runs, hasLength(2));
    },
  );

  test('ids re-emit only when the ids change, groups alone do not', () async {
    final a = await add('a', year: 2000);
    final b = await add('b', year: 2001);
    final k = key(SortCriterion.year);
    final data = collect(songListDataProvider(k));
    final ids = collect(songIdsProvider(k));
    await until(() => data.isNotEmpty && ids.isNotEmpty);
    expect(ids.single, [TrackId(a), TrackId(b)]);
    // Same order, but the second song leaves 2001 for 2002.
    await db.customUpdate(
      'UPDATE tracks SET year = 2002 WHERE id = ?',
      variables: [Variable.withInt(b)],
      updates: {db.tracks},
    );
    await until(() => data.length == 2);
    expect(data.last.sections, isNot(data.first.sections));
    await pumpEventQueue();
    expect(ids, hasLength(1));
  });

  test(
    'a page that reads ids and groups runs one id query per reload',
    () async {
      await add('a');
      final k = key(SortCriterion.title);
      final data = collect(songListDataProvider(k));
      final ids = collect(songIdsProvider(k));
      int loads() => counter.loads('SELECT t.id FROM tracks t');
      await until(() => data.isNotEmpty && ids.isNotEmpty);
      expect(loads(), 1);
      final before = loads();
      await add('b');
      await afterLoad(loads, after: before);
      await until(() => ids.length == 2);
      expect(loads(), before + 1);
      expect(counter.loads('GROUP BY'), loads());
    },
  );

  test('the ids provider is released with its last listener', () async {
    final k = key(SortCriterion.title);
    final sub = c.listen(songIdsProvider(k), (_, _) {});
    await until(() => c.read(songListDataProvider(k).exists));
    sub.close();
    await until(
      () =>
          !c.read(songIdsProvider(k).exists) &&
          !c.read(songListDataProvider(k).exists),
    );
  });

  test(
    'a read error reaches the ids provider, a later success recovers',
    () async {
      final failing = _FailingReads();
      final flaky = AppDatabase(
        NativeDatabase.memory(setup: configureConnection)
            .interceptWith(failing),
      );
      addTearDown(flaky.close);
      final id = await addLibraryTrack(
        flaky,
        source: await addSource(flaky),
        locator: 'a.flac',
        title: 'a',
      );
      final box = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(flaky),
          browseRefreshIntervalProvider.overrideWithValue(_tick),
        ],
      );
      addTearDown(box.dispose);
      final k = key(SortCriterion.title);
      final errors = <Object>[];
      final ids = <List<TrackId>>[];
      box.listen<AsyncValue<List<TrackId>>>(songIdsProvider(k), (_, next) {
        if (next.hasError) errors.add(next.error!);
        if (next.hasValue && !next.hasError) ids.add(next.requireValue);
      }, fireImmediately: true);
      await until(() => ids.isNotEmpty);
      expect(ids.single, [TrackId(id)]);

      failing.fail = true;
      await flaky.customUpdate(
        'UPDATE tracks SET rating = 1',
        updates: {flaky.tracks},
      );
      await until(() => errors.isNotEmpty);

      failing.fail = false;
      await flaky.customUpdate(
        'UPDATE tracks SET rating = 2',
        updates: {flaky.tracks},
      );
      // The same ids after a failure are emitted again.
      await until(() => ids.length == 2);
      expect(ids.last, [TrackId(id)]);
    },
  );
}

/// Fails the group query while [fail] is set.
class _FailingReads extends QueryInterceptor {
  bool fail = false;

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    if (fail && statement.contains('GROUP BY')) {
      throw StateError('read failed');
    }
    return super.runSelect(executor, statement, args);
  }
}
