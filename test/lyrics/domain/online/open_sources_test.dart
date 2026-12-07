import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/lyrics/domain/online/lyrics_source.dart';
import 'package:kanaru/src/lyrics/domain/online/online_cache_pick.dart';
import 'package:kanaru/src/lyrics/domain/online/online_rows.dart';
import 'package:kanaru/src/lyrics/domain/online/open_sources.dart';
import 'package:kanaru/src/lyrics/domain/online/source_item.dart';

final _now = DateTime.utc(2026, 11, 23, 12);
const _item = SourceItem(installId: 'own', account: null, itemId: 'i1');

LyricsSource _plugin(String id, {bool on = true}) => LyricsSource(
  id: id,
  name: id,
  version: 1,
  origin: LyricsSourceOrigin.repo,
  enabled: on,
);

LyricsSource _own({bool on = true}) => LyricsSource(
  id: 'own',
  name: 'Own',
  version: 1,
  origin: LyricsSourceOrigin.repo,
  enabled: on,
  item: _item,
);

OnlineCacheEntry _miss(String id, {Duration age = Duration.zero}) =>
    OnlineCacheEntry(providerId: id, fetchedAt: _now.subtract(age));

OnlineCacheEntry _found(String id, {int? durationMs}) => OnlineCacheEntry(
  providerId: id,
  fetchedAt: _now,
  found: true,
  remoteId: 'r',
  instrumental: true,
  remoteDurationMs: durationMs,
);

OpenSources _open(
  List<LyricsSource> sources, {
  List<OnlineCacheEntry> cache = const [],
  RejectedResults rejected = const RejectedResults(),
  bool searchable = true,
  int? shownAt,
  bool started = true,
}) => openSources(
  sources: sources,
  cache: cache,
  now: _now,
  duration: const Duration(seconds: 200),
  rejected: rejected,
  searchable: searchable,
  shownAt: shownAt,
  started: started,
);

List<String> _ids(List<LyricsSource> l) => [for (final s in l) s.id];

void main() {
  group('eligible', () {
    test('enabled sources, in order', () {
      final o = _open([_plugin('a'), _own(), _plugin('b', on: false)]);
      expect(_ids(o.eligible), ['a', 'own']);
      expect(_ids(o.open), ['a', 'own']);
      expect(o.held, isFalse);
    });

    test('tags that cannot be searched leave only the own source', () {
      final o = _open([_plugin('a'), _own()], searchable: false);
      expect(_ids(o.eligible), ['own']);
    });

    test('a source switched off is not eligible', () {
      expect(_ids(_open([_own(on: false), _plugin('a')]).eligible), ['a']);
    });
  });

  group('a cached result on screen from index k', () {
    final sources = [_own(), _plugin('a'), _plugin('b')];

    test('only the own source, and only above the result', () {
      expect(_ids(_open(sources, shownAt: 1).open), ['own']);
      expect(_ids(_open(sources, shownAt: 2).open), ['own']);
      expect(_open([_plugin('a'), _own()], shownAt: 0).open, isEmpty);
      expect(_open([_plugin('a'), _own()], shownAt: 1).open, isEmpty);
      expect(
        _ids(_open([_plugin('a'), _own(), _plugin('b')], shownAt: 2).open),
        ['own'],
      );
    });

    test('plugins above the result are not asked', () {
      expect(_open([_plugin('a'), _plugin('b')], shownAt: 1).open, isEmpty);
    });

    test('a source that is off stays off', () {
      expect(_open([_own(on: false), _plugin('a')], shownAt: 1).open, isEmpty);
    });
  });

  group('closed sources', () {
    test('a plugin with a fresh miss is closed, an old miss is open', () {
      final fresh = _open([_plugin('a')], cache: [_miss('a')]);
      expect(fresh.eligible, hasLength(1));
      expect(fresh.open, isEmpty);
      final old = _open(
        [_plugin('a')],
        cache: [_miss('a', age: const Duration(days: 15))],
      );
      expect(_ids(old.open), ['a']);
    });

    test('the own source: a fresh miss closes it, an old one does not', () {
      expect(_open([_own()], cache: [_miss('own')]).open, isEmpty);
      expect(
        _open(
          [_own()],
          cache: [_miss('own', age: const Duration(days: 15))],
        ).open,
        hasLength(1),
      );
    });

    test('the own source: any found row closes it, even one with no fit', () {
      expect(_open([_own()], cache: [_found('own')]).open, isEmpty);
      expect(
        _open([_own()], cache: [_found('own', durationMs: 999000)]).open,
        isEmpty,
      );
    });

    test('the own source: a refused item closes it', () {
      final rejected = RejectedResults(
        refs: {(providerId: 'own', remoteId: 'i1')},
      );
      expect(_open([_own()], rejected: rejected).open, isEmpty);
      final other = RejectedResults(
        refs: {(providerId: 'own', remoteId: 'other')},
      );
      expect(_open([_own()], rejected: other).open, hasLength(1));
    });

    test('rows of other sources do not close it', () {
      expect(
        _open([_own()], cache: [_found('a'), _miss('b')]).open,
        hasLength(1),
      );
    });
  });

  group('playback not started', () {
    test('the open own source is held and in no list', () {
      final o = _open([_own(), _plugin('a')], started: false);
      expect(o.held, isTrue);
      expect(_ids(o.eligible), ['a']);
      expect(_ids(o.open), ['a']);
    });

    test('a closed own source is not held: its miss still counts', () {
      final o = _open(
        [_own(), _plugin('a')],
        cache: [_miss('own')],
        started: false,
      );
      expect(o.held, isFalse);
      expect(_ids(o.eligible), ['own', 'a']);
      expect(_ids(o.open), ['a']);
    });

    test('plugins are not held', () {
      final o = _open([_plugin('a')], started: false);
      expect(o.held, isFalse);
      expect(_ids(o.open), ['a']);
    });
  });
}
