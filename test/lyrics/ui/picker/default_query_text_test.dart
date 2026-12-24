import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics_facts.dart';
import 'package:hilody/src/lyrics/domain/online/source_item.dart';
import 'package:hilody/src/lyrics/ui/picker/picker_controller.dart';
import 'package:hilody/src/media/domain/track_id.dart';

import 'picker_harness.dart';

void main() {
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
