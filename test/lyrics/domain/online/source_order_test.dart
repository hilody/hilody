import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/online/lyrics_source.dart';
import 'package:hilody/src/lyrics/domain/online/online_cache_pick.dart';
import 'package:hilody/src/lyrics/domain/online/online_lyrics_ref.dart';
import 'package:hilody/src/lyrics/domain/online/open_sources.dart';
import 'package:hilody/src/lyrics/domain/online/source_order.dart';

import '../../support/online_lookup_rig.dart';

SourceHistory _h(int answered, int synced, {int? timed}) =>
    (answered: answered, synced: synced, timed: timed ?? synced);

List<String> _order(List<String> installed, Map<String, SourceHistory> h) => [
  for (final s in orderSources([for (final id in installed) fakeSource(id)], h))
    s.id,
];

void main() {
  test('one new source goes first, the other new ones last', () {
    expect(
      _order(
        ['new1', 'new2', 'new3', 'a', 'b'],
        {'a': _h(10, 9), 'b': _h(10, 5)},
      ),
      ['new1', 'a', 'b', 'new2', 'new3'],
    );
  });

  test('one answer of one does not stand above 90 of 100', () {
    expect(
      _order(['once', 'often'], {'once': _h(1, 1), 'often': _h(100, 90)}),
      ['often', 'once'],
    );
  });

  test('a source with plain lyrics only sinks; equal ones keep their '
      'place', () {
    expect(
      _order(
        ['plain', 'x', 'y'],
        {'plain': _h(20, 0), 'x': _h(20, 10), 'y': _h(20, 10)},
      ),
      ['x', 'y', 'plain'],
    );
  });

  test('never timed: answered, and no synced lyrics with a length', () {
    final out = orderSources(
      [
        for (final id in ['new', 'plain', 'unsized', 'timed']) fakeSource(id),
      ],
      {'plain': _h(3, 0), 'unsized': _h(3, 3, timed: 0), 'timed': _h(3, 1)},
    );
    expect(
      {for (final s in out) s.id: s.neverTimed},
      {'new': false, 'plain': true, 'unsized': true, 'timed': false},
    );
  });

  group('a never timed source', () {
    final sources = [fakeSource('never').asNeverTimed(), fakeSource('other')];
    List<String> open(TrackLyrics? shown) => [
      for (final s in openSources(
        sources: sources,
        cache: const [],
        now: DateTime(2026),
        rejected: const RejectedResults(),
        searchable: true,
        shown: shown,
        trackDuration: const Duration(seconds: 200),
      ).open)
        s.id,
    ];
    OnlineLyricsRef ref(int? ms) => OnlineLyricsRef(
      providerId: 'shown',
      providerName: 'shown',
      remoteId: 'r',
      remoteDurationMs: ms,
      how: OnlineHow.auto,
      fromPlaying: false,
    );
    LyricsShown text({required bool synced, int? ms}) => LyricsShown(
      Lyrics(
        lines: const [],
        synced: synced,
        origin: LyricsOrigin.online,
        online: ref(ms),
      ),
    );

    test('is not asked to better synced lyrics of another or unknown '
        'length', () {
      expect(open(text(synced: true, ms: 202000)), ['other']);
      expect(open(text(synced: true)), ['other']);
    });

    test('is asked with nothing, plain lyrics or an instrumental flag on '
        'screen', () {
      expect(open(null), ['never', 'other']);
      expect(open(text(synced: false)), ['never', 'other']);
      expect(open(LyricsInstrumental(ref(202000))), ['never', 'other']);
    });
  });
}
