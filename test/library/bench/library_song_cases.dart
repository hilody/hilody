import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/library/data/browse/song_ids_query.dart';
import 'package:kanaru/src/library/data/browse/song_sections_query.dart';
import 'package:kanaru/src/library/data/browse/song_type_ahead_query.dart';
import 'package:kanaru/src/library/domain/browse/list_sort.dart';
import 'package:kanaru/src/library/domain/browse/sort_order.dart';

import 'bench_case.dart';

/// Songs of the list pages: ids, counts, sections, type-ahead. Every sort of
/// the Songs list on "all songs", then each detail scope with the title sort
/// and the sort its page opens with, with and without a text filter.
List<BenchCase> songListCases(AppDatabase db, CasePicks p) {
  const filter = 'love';
  final cases = <BenchCase>[];
  final scopes = p.scopes;
  final songCriteria = criteriaOf(BrowseList.songs);

  SortOrder by(SortCriterion c, {bool desc = false}) =>
      SortOrder.by(c, descending: desc);

  void ids(String id, String scope, SortOrder sort, [String text = '']) {
    cases.add(
      BenchCase(
        'songIds.$id',
        () async => (await songIds(db, scopes[scope]!, sort, text)).length,
      ),
    );
  }

  for (final c in songCriteria) {
    ids('all.${c.name}.asc', 'all', by(c));
    ids('all.${c.name}.desc', 'all', by(c, desc: true));
  }
  ids('all.title.filter', 'all', by(SortCriterion.title), filter);
  ids('all.artist.filter', 'all', by(SortCriterion.artist), filter);
  ids(
    'all.dateAdded.desc.filter',
    'all',
    by(SortCriterion.dateAdded, desc: true),
    filter,
  );
  ids(
    'all.two.criteria',
    'all',
    SortOrder([
      const SortSpec(SortCriterion.artist),
      const SortSpec(SortCriterion.album),
    ]),
  );
  for (final name in scopes.keys.where((k) => k != 'all')) {
    final album = name.startsWith('album.');
    final natural = album
        ? by(SortCriterion.trackNumber)
        : by(SortCriterion.playCount, desc: true);
    ids('$name.title', name, by(SortCriterion.title));
    ids('$name.${album ? 'trackNumber' : 'playCount'}', name, natural);
    ids('$name.title.filter', name, by(SortCriterion.title), filter);
  }

  for (final name in scopes.keys) {
    cases.add(
      BenchCase(
        'songCount.$name',
        () async => await songCount(db, scopes[name]!),
      ),
    );
  }

  void sections(String id, String scope, SortOrder sort, [String text = '']) {
    cases.add(
      BenchCase(
        'songSections.$id',
        () async =>
            (await songSections(db, scopes[scope]!, sort, text)).runs.length,
      ),
    );
  }

  for (final c in songCriteria) {
    sections('all.${c.name}', 'all', by(c));
  }
  sections('all.title.desc', 'all', by(SortCriterion.title, desc: true));
  sections('all.title.filter', 'all', by(SortCriterion.title), filter);
  sections('album.big.trackNumber', 'album.big', by(SortCriterion.trackNumber));
  for (final name in scopes.keys) {
    if (name == 'all' || name.startsWith('album.')) continue;
    sections('$name.title', name, by(SortCriterion.title));
  }

  void listData(String id, String scope, SortOrder sort, [String text = '']) {
    cases.add(
      BenchCase(
        'songListData.$id',
        () async =>
            (await songListData(db, scopes[scope]!, sort, text)).ids.length,
      ),
    );
  }

  listData('all.title', 'all', by(SortCriterion.title));
  listData('artist.big.title', 'artist.big', by(SortCriterion.title));
  listData('all.title.filter', 'all', by(SortCriterion.title), filter);

  void typeAhead(
    String id,
    String scope,
    SortOrder sort, {
    String text = '',
    String prefix = 'a',
  }) {
    cases.add(
      BenchCase(
        'songTypeAhead.$id',
        () async =>
            await songTypeAhead(db, scopes[scope]!, sort, text, prefix) == null
            ? 0
            : 1,
      ),
    );
  }

  typeAhead('all.title', 'all', by(SortCriterion.title));
  typeAhead('all.artist', 'all', by(SortCriterion.artist));
  typeAhead('all.album', 'all', by(SortCriterion.album));
  typeAhead('artist.big.title', 'artist.big', by(SortCriterion.title));
  // Genre 3 holds odd row numbers only, which never start with an `a`.
  typeAhead('genre.title', 'genre', by(SortCriterion.title), prefix: 'b');
  typeAhead('all.title.filter', 'all', by(SortCriterion.title), text: filter);
  return cases;
}
