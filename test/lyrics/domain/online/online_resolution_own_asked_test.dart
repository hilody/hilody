import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/lyrics/domain/lyrics_status.dart';
import 'package:kanaru/src/lyrics/domain/online/lookup_outcome.dart';
import 'package:kanaru/src/lyrics/domain/online/lyrics_source.dart';
import 'package:kanaru/src/lyrics/domain/online/online_resolution.dart';
import 'package:kanaru/src/lyrics/domain/online/online_rows.dart';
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

final _own = LyricsSource(
  id: 'own',
  name: 'Own',
  version: 1,
  origin: LyricsSourceOrigin.repo,
  enabled: true,
  item: _item,
);

OnlineCacheEntry _missed(String id) =>
    OnlineCacheEntry(providerId: id, fetchedAt: _now);

LyricsResolution _resolve(
  List<LyricsSource> sources, {
  List<OnlineCacheEntry> cache = const [],
  bool askedBefore = false,
  LookupOutcome? lookup,
  Map<String, SourceBackoff> backoff = const {},
}) => resolveTrackLyrics(
  choice: null,
  pin: null,
  local: null,
  cache: cache,
  sources: sources,
  autoOn: true,
  autoSearchable: true,
  now: _now,
  trackDuration: const Duration(seconds: 200),
  ownAskedBefore: askedBefore,
  lookup: lookup,
  backoff: backoff,
);

void main() {
  group('a retry of the own source alone', () {
    test('plugins closed, own open, asked before: not found, still asked', () {
      final r = _resolve(
        [_plugin('a'), _own],
        cache: [_missed('a')],
        askedBefore: true,
      );
      expect(r.state, const LyricsNotFound(asked: 1, off: 0));
      expect(r.sourcesToAsk, ['own']);
      expect(r.needsLookup, isTrue);
    });

    test('the first ask still searches', () {
      final r = _resolve(
        [_plugin('a'), _own],
        cache: [_missed('a')],
        askedBefore: false,
      );
      expect(r.state, const LyricsSearching(2));
      expect(r.sourcesToAsk, ['own']);
    });

    test('a plugin still open: searching', () {
      final r = _resolve([_plugin('a'), _own], askedBefore: true);
      expect(r.state, const LyricsSearching(2));
      expect(r.sourcesToAsk, ['a', 'own']);
    });

    test('one of two plugins closed, the other open: searching', () {
      final r = _resolve(
        [_plugin('a'), _plugin('b'), _own],
        cache: [_missed('a')],
        askedBefore: true,
      );
      expect(r.state, const LyricsSearching(3));
    });

    test('no plugin eligible (off): nothing changes', () {
      final r = _resolve([_plugin('a', on: false), _own], askedBefore: true);
      expect(r.state, const LyricsSearching(1));
      expect(r.sourcesToAsk, ['own']);
    });

    test('the own source alone: nothing changes', () {
      final r = _resolve([_own], askedBefore: true);
      expect(r.state, const LyricsSearching(1));
    });
  });

  group('own passed over: "not found" shown while the own source is open', () {
    test('a recorded end', () {
      final r = _resolve(
        [_plugin('a'), _own],
        cache: [_missed('a')],
        lookup: LookupNotFound(wakeAt: _now.add(const Duration(seconds: 1))),
      );
      expect(r.state, isA<LyricsNotFound>());
      expect(r.ownPassedOver, isTrue);
    });

    test('a computed end: the own source is in its backoff', () {
      final r = _resolve(
        [_plugin('a'), _own],
        cache: [_missed('a')],
        backoff: {
          'own': SourceBackoff(
            until: _now.add(const Duration(seconds: 30)),
            network: true,
          ),
        },
      );
      expect(r.state, isA<LyricsNotFound>());
      expect(r.sourcesToAsk, isEmpty);
      expect(r.ownPassedOver, isTrue);
    });

    test('the ask without a spinner', () {
      final r = _resolve(
        [_plugin('a'), _own],
        cache: [_missed('a')],
        askedBefore: true,
      );
      expect(r.state, isA<LyricsNotFound>());
      expect(r.ownPassedOver, isTrue);
    });

    test('searching is not passed over', () {
      final r = _resolve([_plugin('a'), _own], cache: [_missed('a')]);
      expect(r.state, isA<LyricsSearching>());
      expect(r.ownPassedOver, isFalse);
    });

    test('not found with the own source closed is not passed over', () {
      final r = _resolve(
        [_plugin('a'), _own],
        cache: [_missed('a'), _missed('own')],
      );
      expect(r.state, isA<LyricsNotFound>());
      expect(r.ownPassedOver, isFalse);
    });

    test('a recorded end of plugins only, no own source: not passed over', () {
      final r = _resolve([
        _plugin('a'),
      ], lookup: LookupNotFound(wakeAt: _now.add(const Duration(seconds: 1))));
      expect(r.state, isA<LyricsNotFound>());
      expect(r.ownPassedOver, isFalse);
    });
  });
}
