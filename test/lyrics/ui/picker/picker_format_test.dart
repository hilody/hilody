import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/lyrics/domain/lyrics_facts.dart';
import 'package:kanaru/src/lyrics/domain/online/source_item.dart';
import 'package:kanaru/src/lyrics/ui/picker/picker_controller.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/lyrics/ui/picker/picker_format.dart';

import 'picker_harness.dart';

void main() {
  group('resultDelta', () {
    const song = Duration(minutes: 4, seconds: 12);
    ResultDelta? delta(int seconds) =>
        resultDelta(Duration(seconds: 252 + seconds), song);

    test('equal length is "±0 s"', () {
      expect(delta(0), const ResultDelta(ResultDeltaKind.equal, 0));
      expect(
        resultDelta(const Duration(milliseconds: 252400), song),
        const ResultDelta(ResultDeltaKind.equal, 0),
        reason: '0.4 s rounds to nothing',
      );
    });

    test('within 3 s it is the signed seconds, not a warning', () {
      expect(delta(-2), const ResultDelta(ResultDeltaKind.shorter, 2));
      expect(delta(1), const ResultDelta(ResultDeltaKind.longer, 1));
      expect(delta(3)!.beyond, isFalse);
      expect(delta(-3)!.beyond, isFalse);
    });

    test('beyond 3 s it is signed seconds and a warning', () {
      expect(
        delta(4),
        const ResultDelta(ResultDeltaKind.longer, 4, beyond: true),
      );
      expect(
        delta(-5),
        const ResultDelta(ResultDeltaKind.shorter, 5, beyond: true),
      );
    });

    test('a gap just over 3 s rounds up, never to a "+3 s"', () {
      expect(
        resultDelta(const Duration(milliseconds: 255400), song),
        const ResultDelta(ResultDeltaKind.longer, 4, beyond: true),
      );
    });

    test('boundaries follow the gate, on microseconds', () {
      ResultDelta? at(int micros) =>
          resultDelta(song + Duration(microseconds: micros), song);
      expect(at(2500000), const ResultDelta(ResultDeltaKind.longer, 3));
      expect(at(2400000), const ResultDelta(ResultDeltaKind.longer, 2));
      expect(at(3000000)!.beyond, isFalse);
      expect(at(3000500)!.beyond, isTrue);
      expect(at(3000500)!.seconds, 4);
    });

    test('unknown on either side: no difference', () {
      expect(resultDelta(null, song), isNull);
      expect(resultDelta(song, null), isNull);
    });
  });

  group('defaultQueryText', () {
    test('title and artist', () {
      expect(defaultQueryText(songFacts()), 'Song Singer');
    });

    test('video noise and an artist head are left out', () {
      final facts = LyricsFacts(
        trackId: const TrackId(1),
        trackRevision: null,
        lrcLocator: null,
        lrcRevision: null,
        off: false,
        title: 'Singer - Song (Official Video)',
        artist: 'Singer - Topic',
        artists: const ['Singer'],
      );
      expect(defaultQueryText(facts), 'Song Singer');
    });

    LyricsFacts videoFacts({SourceItem? item}) => LyricsFacts(
      trackId: const TrackId(1),
      trackRevision: null,
      lrcLocator: null,
      lrcRevision: null,
      off: false,
      title: 'Jah Cure ft. Phyllisia Ross - Risk It All | Official Audio',
      artist: 'VP Records',
      artists: const ['VP Records'],
      item: item,
    );

    test('a streamed video title gives the artist it names', () {
      final streamed = videoFacts(
        item: SourceItem(installId: 'yt', account: null, itemId: 'abc'),
      );
      expect(defaultQueryText(streamed), 'Risk It All Jah Cure');
    });

    test('a local track keeps its whole title', () {
      expect(
        defaultQueryText(videoFacts()),
        'Jah Cure ft. Phyllisia Ross - Risk It All VP Records',
      );
    });

    test('nothing known', () {
      expect(defaultQueryText(null), '');
    });
  });
}
