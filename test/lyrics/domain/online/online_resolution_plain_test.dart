import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/online/lookup_outcome.dart';
import 'package:hilody/src/lyrics/domain/online/lyrics_source.dart';
import 'package:hilody/src/lyrics/domain/online/online_cache_pick.dart';
import 'package:hilody/src/lyrics/domain/online/online_resolution.dart';
import 'package:hilody/src/lyrics/domain/online/online_rows.dart';
import 'package:hilody/src/lyrics/domain/online/online_text.dart';
import 'package:hilody/src/lyrics/domain/online/source_item.dart';

final _now = DateTime.utc(2026, 11, 23, 12);
const _item = SourceItem(installId: 'own', account: null, itemId: 'i1');

LyricsSource _plugin(String id, {SourceProblem? problem, bool on = true}) =>
    LyricsSource(
      id: id,
      name: id,
      version: 1,
      origin: LyricsSourceOrigin.repo,
      enabled: on,
      problem: problem,
    );

final _own = const LyricsSource(
  id: 'own',
  name: 'Own',
  version: 1,
  origin: LyricsSourceOrigin.repo,
  enabled: true,
  item: _item,
);

OnlineCacheEntry _row(String id, {required bool synced, int? durationMs}) =>
    OnlineCacheEntry(
      remoteDurationMs: durationMs,
      providerId: id,
      fetchedAt: _now,
      found: true,
      remoteId: id == 'own' ? 'i1' : 'r-$id',
      text: OnlineText([LyricLine(Duration.zero, 'w-$id')], synced: synced),
    );

OnlineCacheEntry _miss(String id) =>
    OnlineCacheEntry(providerId: id, fetchedAt: _now);

LyricsResolution _resolve(
  List<LyricsSource> sources,
  List<OnlineCacheEntry> cache, {
  Map<String, SourceBackoff> backoff = const {},
  LookupOutcome? lookup,
  Set<String> resting = const {},
  RejectedResults rejected = const RejectedResults(),
  bool autoOn = true,
}) => resolveTrackLyrics(
  choice: null,
  pin: null,
  local: null,
  cache: cache,
  sources: sources,
  autoOn: autoOn,
  autoSearchable: true,
  now: _now,
  trackDuration: const Duration(seconds: 200),
  backoff: backoff,
  lookup: lookup,
  resting: resting,
  rejected: rejected,
);

String? _from(LyricsResolution r) => switch (r.state) {
  LyricsShown(:final lyrics) =>
    '${lyrics.online!.providerId}:${lyrics.synced ? 'synced' : 'plain'}',
  _ => null,
};

void main() {
  group('plain lyrics cached', () {
    test('they show at once and every source without a row is asked', () {
      final r = _resolve(
        [_plugin('a'), _plugin('b'), _plugin('c')],
        [_row('b', synced: false)],
      );
      expect(_from(r), 'b:plain');
      expect(r.sourcesToAsk, ['a', 'c']);
    });

    test('the own source is asked wherever it stands', () {
      final r = _resolve([_plugin('a'), _own], [_row('a', synced: false)]);
      expect(r.sourcesToAsk, ['own']);
      final below = _resolve([_own, _plugin('a')], [_row('a', synced: false)]);
      expect(below.sourcesToAsk, ['own']);
    });

    test('every source answered: nothing is asked, the first plain stays', () {
      final r = _resolve(
        [_plugin('a'), _plugin('b'), _plugin('c')],
        [_miss('a'), _row('b', synced: false), _row('c', synced: false)],
      );
      expect(_from(r), 'b:plain');
      expect(r.needsLookup, isFalse);
      expect(r.wakeAt, isNull);
    });

    test('a synced result below beats them and asks nothing more', () {
      final r = _resolve(
        [_plugin('a'), _plugin('b'), _plugin('c')],
        [_row('a', synced: false), _row('b', synced: true, durationMs: 200000)],
      );
      expect(_from(r), 'b:synced');
      expect(r.needsLookup, isFalse);
    });

    test(
      'synced lyrics from the source below the own one: only it is asked',
      () {
        final r = _resolve([_own, _plugin('a')], [_row('a', synced: true)]);
        expect(r.sourcesToAsk, ['own']);
      },
    );

    test('the state is never searching, whatever is left to ask', () {
      final sources = [_plugin('a'), _plugin('b'), _own];
      for (final cache in [
        [_row('a', synced: false)],
        [_row('b', synced: false)],
        [_row('own', synced: false)],
        [_row('a', synced: true)],
        [_row('b', synced: true), _miss('a')],
      ]) {
        for (final backoff in [
          const <String, SourceBackoff>{},
          {
            'b': SourceBackoff(
              until: _now.add(const Duration(minutes: 1)),
              network: true,
            ),
          },
        ]) {
          final r = _resolve(sources, cache, backoff: backoff);
          expect(r.state, isA<LyricsShown>(), reason: '$cache $backoff');
        }
      }
    });
  });

  group('what is left over plain lyrics', () {
    final sources = [_plugin('a'), _plugin('b'), _plugin('c')];
    final cache = [_row('a', synced: false)];

    test('a source in its backoff waits: its end is the wake time', () {
      final until = _now.add(const Duration(seconds: 70));
      final r = _resolve(
        sources,
        cache,
        backoff: {'b': SourceBackoff(until: until, network: true)},
      );
      expect(r.sourcesToAsk, ['c']);
      final both = _resolve(
        sources,
        cache,
        backoff: {
          'b': SourceBackoff(until: until, network: true),
          'c': SourceBackoff(until: until, network: true),
        },
      );
      expect(both.sourcesToAsk, isEmpty);
      expect(both.wakeAt, until);
    });

    test('a resting source is not asked and nothing waits for it', () {
      final r = _resolve(sources, cache, resting: {'b', 'c'});
      expect(_from(r), 'a:plain');
      expect(r.needsLookup, isFalse);
      expect(r.wakeAt, isNull);
    });

    test('a source that needs configuration is not asked and has no wake', () {
      final r = _resolve([
        _plugin('a'),
        _plugin('b', problem: SourceProblem.needsConfig),
      ], cache);
      expect(r.needsLookup, isFalse);
      expect(r.wakeAt, isNull);
    });

    test('a live end keeps the sources quiet until it expires', () {
      final wake = _now.add(const Duration(seconds: 70));
      final end = LookupNotFound(wakeAt: wake);
      expect(_resolve(sources, cache, lookup: end).needsLookup, isFalse);
      expect(_resolve(sources, cache, lookup: end).wakeAt, wake);
    });

    test('an end with no wake time ends with the rest it records', () {
      final live = LookupNotFound(
        restEnd: _now.add(const Duration(minutes: 5)),
      );
      expect(_resolve(sources, cache, lookup: live).needsLookup, isFalse);
      final over = LookupNotFound(
        restEnd: _now.subtract(const Duration(seconds: 1)),
      );
      expect(_resolve(sources, cache, lookup: over).sourcesToAsk, ['b', 'c']);
    });

    test('auto search off: they show and nothing is asked', () {
      final r = _resolve(sources, cache, autoOn: false);
      expect(_from(r), 'a:plain');
      expect(r.needsLookup, isFalse);
    });
  });
}
