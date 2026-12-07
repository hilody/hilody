import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/lyrics/domain/lyrics.dart';
import 'package:kanaru/src/lyrics/domain/lyrics_content_hash.dart';
import 'package:kanaru/src/lyrics/domain/lyrics_status.dart';
import 'package:kanaru/src/lyrics/domain/online/online_lyrics_ref.dart';
import 'package:kanaru/src/lyrics/domain/online/online_text.dart';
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

OnlineCacheEntry _foundText(String id, {required bool synced}) =>
    OnlineCacheEntry(
      providerId: id,
      fetchedAt: _now,
      found: true,
      remoteId: 'r-$id',
      text: OnlineText([LyricLine(Duration.zero, 'w-$id')], synced: synced),
    );

OnlineLyricsRef _ref(String id) => OnlineLyricsRef(
  providerId: id,
  providerName: id,
  remoteId: 'r-$id',
  how: OnlineHow.auto,
);

/// What `lyricsFromCache` returns for a result of [id].
TrackLyrics _synced(String id) => LyricsShown(
  Lyrics(
    lines: const [LyricLine(Duration.zero, 'w')],
    synced: true,
    origin: LyricsOrigin.online,
    online: _ref(id),
  ),
);

TrackLyrics _plain(String id) => LyricsShown(
  Lyrics(
    lines: const [LyricLine(Duration.zero, 'w')],
    synced: false,
    origin: LyricsOrigin.online,
    online: _ref(id),
  ),
);

TrackLyrics _instrumental(String id) => LyricsInstrumental(_ref(id));

OpenSources _open(
  List<LyricsSource> sources, {
  List<OnlineCacheEntry> cache = const [],
  RejectedResults rejected = const RejectedResults(),
  bool searchable = true,
  TrackLyrics? shown,
  Set<String> resting = const {},
  bool started = true,
}) => openSources(
  sources: sources,
  cache: cache,
  now: _now,
  rejected: rejected,
  searchable: searchable,
  shown: shown,
  resting: resting,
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

  group('synced lyrics on screen', () {
    final sources = [_own(), _plugin('a'), _plugin('b')];

    test('only the own source, and only above the result', () {
      expect(_ids(_open(sources, shown: _synced('a')).open), ['own']);
      expect(_ids(_open(sources, shown: _synced('b')).open), ['own']);
      expect(_open([_plugin('a'), _own()], shown: _synced('a')).open, isEmpty);
      expect(
        _open([_plugin('a'), _own()], shown: _synced('own')).open,
        isEmpty,
      );
      expect(
        _ids(
          _open([_plugin('a'), _own(), _plugin('b')], shown: _synced('b')).open,
        ),
        ['own'],
      );
    });

    test('plugins above the result are not asked', () {
      expect(
        _open([_plugin('a'), _plugin('b')], shown: _synced('b')).open,
        isEmpty,
      );
    });

    test('a source that is off stays off', () {
      expect(
        _open([_own(on: false), _plugin('a')], shown: _synced('a')).open,
        isEmpty,
      );
    });

    test('the instrumental flag is final like synced lyrics', () {
      expect(_ids(_open(sources, shown: _instrumental('a')).open), ['own']);
      expect(
        _open([_plugin('a'), _plugin('b')], shown: _instrumental('b')).open,
        isEmpty,
      );
    });

    test('a resting own source is left out and listed as resting', () {
      final o = _open(sources, shown: _synced('a'), resting: {'own'});
      expect(o.open, isEmpty);
      expect(o.eligible, isEmpty);
      expect(_ids(o.resting), ['own']);
    });
  });

  group('plain lyrics on screen', () {
    final sources = [_plugin('a'), _own(), _plugin('b'), _plugin('c')];
    final cache = [_foundText('b', synced: false)];

    test('every enabled source is asked, above and below the result', () {
      final o = _open(sources, cache: cache, shown: _plain('b'));
      expect(_ids(o.open), ['a', 'own', 'c']);
      expect(_ids(o.eligible), ['a', 'own', 'b', 'c']);
    });

    test('a source that is off stays off', () {
      final o = _open(
        [_plugin('a', on: false), _plugin('b'), _plugin('c')],
        cache: cache,
        shown: _plain('b'),
      );
      expect(_ids(o.open), ['c']);
    });

    test('tags that cannot be searched leave only the own source', () {
      final o = _open(
        sources,
        cache: cache,
        shown: _plain('b'),
        searchable: false,
      );
      expect(_ids(o.open), ['own']);
    });

    test('a resting source is left out, plugin or own', () {
      final o = _open(
        sources,
        cache: cache,
        shown: _plain('b'),
        resting: {'a', 'own'},
      );
      expect(_ids(o.open), ['c']);
      expect(_ids(o.eligible), ['b', 'c']);
      expect(_ids(o.resting), ['a', 'own']);
    });

    test('a source that rests but is closed is not listed as resting', () {
      final o = _open(
        sources,
        cache: [...cache, _miss('c')],
        shown: _plain('b'),
        resting: {'c'},
      );
      expect(o.resting, isEmpty);
      expect(_ids(o.open), ['a', 'own']);
    });

    test('any found row closes a plugin, one the track refused too', () {
      final refusing = RejectedResults(
        hashes: {lyricsContentHash(cache.single.text!.lines)},
      );
      final o = _open(
        [_plugin('a'), _plugin('b')],
        cache: [_foundText('a', synced: false), _foundText('b', synced: false)],
        rejected: refusing,
        shown: _plain('a'),
      );
      expect(o.open, isEmpty);
    });
  });

  group('nothing on screen', () {
    test('resting is ignored', () {
      final o = _open([_plugin('a'), _own()], resting: {'a', 'own'});
      expect(_ids(o.open), ['a', 'own']);
      expect(o.resting, isEmpty);
    });

    test('a found row the track refused does not close its plugin', () {
      final row = _foundText('a', synced: false);
      final refusing = RejectedResults(
        hashes: {lyricsContentHash(row.text!.lines)},
      );
      expect(
        _ids(_open([_plugin('a')], cache: [row], rejected: refusing).open),
        ['a'],
      );
    });

    test('a found row the track cannot use closes its plugin', () {
      // Nothing is shown, so the row is not usable (its duration does not
      // fit) and asking again would give the same.
      expect(
        _open([_plugin('a')], cache: [_found('a', durationMs: 999000)]).open,
        isEmpty,
      );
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
