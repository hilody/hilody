import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_content_hash.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/online/lookup_outcome.dart';
import 'package:hilody/src/lyrics/domain/online/lyrics_source.dart';
import 'package:hilody/src/lyrics/domain/online/online_cache_pick.dart';
import 'package:hilody/src/lyrics/domain/online/online_resolution.dart';
import 'package:hilody/src/lyrics/domain/online/online_rows.dart';
import 'package:hilody/src/lyrics/domain/online/online_text.dart';
import 'package:hilody/src/lyrics/domain/online/source_item.dart';

final _now = DateTime.utc(2026, 11, 23, 12);
final _later = _now.add(const Duration(minutes: 5));
const _item = SourceItem(installId: 'own', account: null, itemId: 'i1');
const _text = OnlineText([LyricLine(Duration.zero, 'x')], synced: true);
const _ownText = OnlineText([LyricLine(Duration.zero, 'own')], synced: true);

LyricsSource _plugin(
  String id, {
  bool on = true,
  SourceProblem? problem,
  DateTime? pausedUntil,
}) => LyricsSource(
  id: id,
  name: 'Plugin $id',
  version: 1,
  origin: LyricsSourceOrigin.repo,
  enabled: on,
  problem: problem,
  pausedUntil: pausedUntil,
);

LyricsSource _own({
  bool on = true,
  SourceProblem? problem,
  DateTime? pausedUntil,
}) => LyricsSource(
  id: 'own',
  name: 'Own',
  version: 1,
  origin: LyricsSourceOrigin.repo,
  enabled: on,
  problem: problem,
  pausedUntil: pausedUntil,
  item: _item,
);

OnlineCacheEntry _found(
  String id, {
  OnlineText? text = _text,
  int? durationMs,
}) => OnlineCacheEntry(
  remoteDurationMs: durationMs,
  providerId: id,
  fetchedAt: _now,
  found: true,
  remoteId: id == 'own' ? 'i1' : 'r-$id',
  text: text,
  instrumental: text == null,
);

OnlineCacheEntry _missed(String id) =>
    OnlineCacheEntry(providerId: id, fetchedAt: _now);

LyricsResolution _resolve(
  List<LyricsSource> sources, {
  List<OnlineCacheEntry> cache = const [],
  bool autoOn = true,
  bool searchable = true,
  bool started = true,
  Map<String, SourceBackoff> backoff = const {},
  LookupOutcome? lookup,
  RejectedResults rejected = const RejectedResults(),
  DateTime? now,
}) => resolveTrackLyrics(
  choice: null,
  pin: null,
  local: null,
  cache: cache,
  sources: sources,
  autoOn: autoOn,
  autoSearchable: searchable,
  now: now ?? _now,
  started: started,
  trackDuration: const Duration(seconds: 200),
  backoff: backoff,
  lookup: lookup,
  rejected: rejected,
);

String? _shownFrom(LyricsResolution r) => switch (r.state) {
  LyricsShown(:final lyrics) => lyrics.online?.providerId,
  _ => null,
};

void main() {
  group('the order when nothing is cached', () {
    test('the source is asked at its place, with the sources around it', () {
      for (final (list, ask) in [
        ([_own(), _plugin('a')], ['own', 'a']),
        ([_plugin('a'), _own(), _plugin('b')], ['a', 'own', 'b']),
        ([_plugin('a'), _own()], ['a', 'own']),
      ]) {
        final r = _resolve(list);
        expect(r.state, LyricsSearching(list.length));
        expect(r.sourcesToAsk, ask);
        expect(r.wakeAt, isNull);
      }
    });

    test('auto search off: no run at any source, the source included', () {
      final r = _resolve([_own(), _plugin('a')], autoOn: false);
      expect(r.state, const LyricsNone());
      expect(r.needsLookup, isFalse);
    });

    test('auto off still shows cached results, of the source too', () {
      final r = _resolve(
        [_plugin('a'), _own()],
        cache: [_found('own', text: _ownText)],
        autoOn: false,
      );
      expect(_shownFrom(r), 'own');
      expect(r.needsLookup, isFalse);
    });

    test('a source that is off is never asked, but its cache is used', () {
      final list = [_own(on: false), _plugin('a')];
      expect(_resolve(list).sourcesToAsk, ['a']);
      final r = _resolve(list, cache: [_found('own', text: _ownText)]);
      expect(_shownFrom(r), 'own');
      expect(r.needsLookup, isFalse);
    });

    test(
      'tags that cannot be searched: the plugins wait, the source is asked',
      () {
        final r = _resolve([_plugin('a'), _own()], searchable: false);
        expect(r.sourcesToAsk, ['own']);
        final none = _resolve([_plugin('a')], searchable: false);
        expect(
          none.state,
          const LyricsNone(reason: LyricsNoneReason.notSearchable),
        );
      },
    );

    test('a null, unsupported or gone answer is a cached miss', () {
      final r = _resolve([_own(), _plugin('a')], cache: [_missed('own')]);
      expect(r.sourcesToAsk, ['a']);
    });

    test(
      'a track the source refused: its text is not shown, the lookup goes on',
      () {
        final rejected = RejectedResults(
          refs: {(providerId: 'own', remoteId: 'i1')},
        );
        final r = _resolve(
          [_own(), _plugin('a')],
          cache: [_found('own', text: _ownText)],
          rejected: rejected,
        );
        expect(r.state, isNot(isA<LyricsShown>()));
        expect(r.sourcesToAsk, ['a'], reason: 'the source is closed');
      },
    );

    test(
      'a text the track refused closes the source through its found row',
      () {
        final r = _resolve(
          [_own(), _plugin('a')],
          cache: [_found('own', text: _ownText)],
          rejected: RejectedResults(hashes: {_hashOf(_ownText)}),
        );
        expect(r.sourcesToAsk, ['a']);
      },
    );
  });

  group('a cached result on screen', () {
    final lrclib = _found('a');

    test('the source above it, on: asked once, the result stays', () {
      final r = _resolve([_own(), _plugin('a')], cache: [lrclib]);
      expect(_shownFrom(r), 'a');
      expect(r.sourcesToAsk, ['own']);
      expect(r.wakeAt, isNull);
    });

    test('of unknown length: every source without a row, wherever it '
        'stands', () {
      final r = _resolve(
        [_plugin('a'), _own(), _plugin('b')],
        cache: [_found('b')],
      );
      expect(r.sourcesToAsk, ['a', 'own']);
      expect(_resolve([_plugin('a'), _own()], cache: [lrclib]).sourcesToAsk, [
        'own',
      ]);
    });

    test('of this recording: nothing is asked', () {
      final r = _resolve(
        [_own(), _plugin('a'), _plugin('b')],
        cache: [_found('a', durationMs: 200000)],
      );
      expect(r.sourcesToAsk, isEmpty);
      expect(r.wakeAt, isNull);
    });

    test('a source that is off or closed is not asked', () {
      expect(
        _resolve([_own(on: false), _plugin('a')], cache: [lrclib]).sourcesToAsk,
        isEmpty,
      );
      expect(
        _resolve(
          [_own(), _plugin('a')],
          cache: [lrclib, _missed('own')],
        ).sourcesToAsk,
        isEmpty,
      );
    });

    test('auto search off: nothing is asked', () {
      expect(
        _resolve(
          [_own(), _plugin('a')],
          cache: [lrclib],
          autoOn: false,
        ).sourcesToAsk,
        isEmpty,
      );
    });

    test('tags that cannot be searched: the source is still asked', () {
      final r = _resolve(
        [_own(), _plugin('a')],
        cache: [lrclib],
        searchable: false,
      );
      expect(r.sourcesToAsk, ['own']);
    });

    test('the source is paused or in backoff: not asked, a wake time', () {
      final paused = _resolve(
        [
          _own(problem: SourceProblem.paused, pausedUntil: _later),
          _plugin('a'),
        ],
        cache: [lrclib],
      );
      expect(paused.sourcesToAsk, isEmpty);
      expect(paused.wakeAt, _later);
      final backoff = _resolve(
        [_own(), _plugin('a')],
        cache: [lrclib],
        backoff: {'own': SourceBackoff(until: _later, network: true)},
      );
      expect(backoff.sourcesToAsk, isEmpty);
      expect(backoff.wakeAt, _later);
      final config = _resolve(
        [_own(problem: SourceProblem.needsConfig), _plugin('a')],
        cache: [lrclib],
      );
      expect(config.sourcesToAsk, isEmpty);
      expect(config.wakeAt, isNull);
    });

    test('a live end of the source keeps it quiet until its wake time', () {
      final end = LookupFailed(
        reason: LookupFailReason.network,
        asked: 1,
        retryAt: _later,
      );
      final r = _resolve([_own(), _plugin('a')], cache: [lrclib], lookup: end);
      expect(r.sourcesToAsk, isEmpty);
      expect(r.wakeAt, _later);
      final over = _resolve(
        [_own(), _plugin('a')],
        cache: [lrclib],
        lookup: end,
        now: _later,
      );
      expect(over.sourcesToAsk, ['own']);
    });

    test('text beats instrumental across the sources', () {
      final r = _resolve(
        [_plugin('a'), _own()],
        cache: [
          _found('a', text: null),
          _found('own', text: _ownText),
        ],
      );
      expect(_shownFrom(r), 'own');
    });

    test('the ref says whether it comes from the playing source', () {
      final fromSource = _resolve([_own()], cache: [_found('own')]).state;
      expect((fromSource as LyricsShown).lyrics.online!.fromPlaying, isTrue);
      final fromPlugin = _resolve([_plugin('a')], cache: [lrclib]).state;
      expect((fromPlugin as LyricsShown).lyrics.online!.fromPlaying, isFalse);
    });
  });

  group('the source could not answer', () {
    test('failed in backoff, plugins missed: not found with a wake time', () {
      final r = _resolve(
        [_own(), _plugin('a')],
        cache: [_missed('a')],
        backoff: {'own': SourceBackoff(until: _later, network: true)},
      );
      expect(r.state, const LyricsNotFound(asked: 1, off: 0));
      expect(r.wakeAt, _later);
      expect(r.needsLookup, isFalse);
    });

    test('failed and a plugin failed: the plugin\'s failure shows', () {
      final soon = _now.add(const Duration(minutes: 1));
      final r = _resolve(
        [_own(), _plugin('a')],
        backoff: {
          'own': SourceBackoff(until: _later, network: true),
          'a': SourceBackoff(until: soon, network: false),
        },
      );
      final state = r.state as LyricsLookupFailed;
      expect(state.reason, LookupFailReason.noAnswer);
      expect(state.asked, 1);
      expect(r.wakeAt, soon);
    });

    test('the source paused and a plugin open: the plugin is asked', () {
      final r = _resolve([
        _own(problem: SourceProblem.paused, pausedUntil: _later),
        _plugin('a'),
      ]);
      expect(r.sourcesToAsk, ['a']);
    });

    test('with no plugin eligible the end comes from the source', () {
      final failed = _resolve(
        [_own()],
        backoff: {'own': SourceBackoff(until: _later, network: true)},
      );
      expect(failed.state, isA<LyricsLookupFailed>());
      expect(failed.wakeAt, _later);
      final paused = _resolve([
        _own(problem: SourceProblem.paused, pausedUntil: _later),
      ]);
      expect(paused.state, LyricsLookupPaused(_later));
      final plugins = _resolve(
        [_own(), _plugin('a', on: false)],
        backoff: {'own': SourceBackoff(until: _later, network: true)},
      );
      expect(plugins.state, isA<LyricsLookupFailed>());
    });

    test('a live end is live until its wake time, not its display time', () {
      final end = LookupNotFound(wakeAt: _later);
      final live = _resolve(
        [_own(), _plugin('a')],
        lookup: end,
        cache: [_missed('a')],
      );
      expect(live.state, const LyricsNotFound(asked: 1, off: 0));
      final noPlugin = _resolve([_plugin('a')], lookup: end);
      expect(noPlugin.state, const LyricsNotFound(asked: 1, off: 0));
      expect(noPlugin.wakeAt, _later);
      final over = _resolve([_plugin('a')], lookup: end, now: _later);
      expect(over.sourcesToAsk, ['a']);
    });
  });

  group('no lyrics plugin installed', () {
    test('the source only, off or not eligible: no source', () {
      expect(_resolve([_own(on: false)]).state, const LyricsNoSource());
      expect(_resolve(const []).state, const LyricsNoSource());
    });

    test('the source answered "no lyrics": the miss is named', () {
      final r = _resolve([_own()], cache: [_missed('own')]);
      expect(r.state, const LyricsNoSource(missedAt: 'Own'));
    });

    test('closed by a refusal: no source, nothing named', () {
      final r = _resolve(
        [_own()],
        rejected: RejectedResults(refs: {(providerId: 'own', remoteId: 'i1')}),
      );
      expect(r.state, const LyricsNoSource());
    });
  });

  group('playback has not started', () {
    test('plugins eligible: exactly what the plugins give', () {
      final searching = _resolve([_own(), _plugin('a')], started: false);
      expect(searching.state, const LyricsSearching(1));
      expect(searching.sourcesToAsk, ['a']);
      final missed = _resolve(
        [_own(), _plugin('a')],
        cache: [_missed('a')],
        started: false,
      );
      expect(missed.state, const LyricsNotFound(asked: 1, off: 0));
      expect(missed.wakeAt, isNull, reason: 'a held source gives no wake');
    });

    test('no plugin eligible: not playing, never no-source or searching', () {
      for (final list in [
        [_own()],
        [_own(), _plugin('a', on: false)],
      ]) {
        final r = _resolve(list, started: false);
        expect(r.state, const LyricsNone(reason: LyricsNoneReason.notPlaying));
        expect(r.needsLookup, isFalse);
      }
      final unsearchable = _resolve(
        [_own(), _plugin('a')],
        searchable: false,
        started: false,
      );
      expect(
        unsearchable.state,
        const LyricsNone(reason: LyricsNoneReason.notPlaying),
      );
    });

    test('cached results are used as usual, the miss counts', () {
      final shown = _resolve(
        [_own(), _plugin('a')],
        cache: [_found('a')],
        started: false,
      );
      expect(_shownFrom(shown), 'a');
      expect(shown.sourcesToAsk, isEmpty);
      final missed = _resolve(
        [_own()],
        cache: [_missed('own')],
        started: false,
      );
      expect(missed.state, const LyricsNoSource(missedAt: 'Own'));
    });

    test('once started the source is asked', () {
      expect(_resolve([_own()]).sourcesToAsk, ['own']);
    });
  });

  test(
    'without a source nothing changes: a plugin list resolves as before',
    () {
      final r = _resolve([_plugin('a'), _plugin('b')]);
      expect(r.state, const LyricsSearching(2));
      expect(r.sourcesToAsk, ['a', 'b']);
      final all = _resolve(
        [_plugin('a'), _plugin('b')],
        cache: [_missed('a'), _missed('b')],
      );
      expect(all.state, const LyricsNotFound(asked: 2, off: 0));
    },
  );
}

String _hashOf(OnlineText text) => lyricsContentHash(text.lines);
