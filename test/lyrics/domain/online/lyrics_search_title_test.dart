import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/lyrics/domain/online/lookup_target.dart';
import 'package:kanaru/src/lyrics/domain/online/lyrics_candidate.dart';
import 'package:kanaru/src/lyrics/domain/online/lyrics_match_keys.dart';
import 'package:kanaru/src/media/domain/track_id.dart';

void main() {
  group('searchTitle', () {
    // (title, artist) -> expected
    final table = <(String, String?), String>{
      ('Shape of You (Official Video)', 'Ed Sheeran'): 'Shape of You',
      ('Shape of You [MV]', null): 'Shape of You',
      ('Shape of You (Lyrics)', null): 'Shape of You',
      ('Shape of You (Lyric Video)', null): 'Shape of You',
      ('Shape of You (Official Audio)', null): 'Shape of You',
      ('Shape of You (ft. Stormzy)', null): 'Shape of You',
      ('Shape of You (feat. Stormzy)', null): 'Shape of You',
      ('Shape of You 【MV】', null): 'Shape of You',
      ('Shape of You (HD)', null): 'Shape of You',
      ('Shape of You (Remastered 2011)', null): 'Shape of You',
      ('Shape of You - Official Music Video', null): 'Shape of You',
      ('Shape of You - Lyrics', null): 'Shape of You',
      ('Shape of You ft. Stormzy', null): 'Shape of You',
      ('Shape of You feat. Stormzy', null): 'Shape of You',
      ('Shape of You featuring Stormzy', null): 'Shape of You',
      ('Ed Sheeran - Shape of You (Official Video)', 'Ed Sheeran'):
          'Shape of You',
      ('Ed Sheeran – Shape of You', 'Ed Sheeran'): 'Shape of You',
      ('Ed Sheeran — Shape of You', 'Ed Sheeran'): 'Shape of You',
      ('ed  sheeran - Shape of You', 'Ed Sheeran'): 'Shape of You',
      ('Queen - Bohemian Rhapsody', 'Queen'): 'Bohemian Rhapsody',
      ('Ed Sheeran - Shape of You', 'Ed Sheeran - Topic'): 'Shape of You',
      ('Ed Sheeran - Shape of You', 'Ed Sheeran; Stormzy'): 'Shape of You',
      // Head is not the artist: kept.
      ('Other Singer - Shape of You', 'Ed Sheeran'):
          'Other Singer - Shape of You',
      ('Ed Sheeran - Shape of You', 'EdSheeranVEVO'):
          'Ed Sheeran - Shape of You',
      ('Ed Sheeran - Shape of You (Official Video)', 'EdSheeranVEVO'):
          'Ed Sheeran - Shape of You',
      ('Ed Sheeran ft. Justin Bieber - I Don\'t Care', 'Ed Sheeran'):
          'I Don\'t Care',
      (
        'Ed Sheeran feat. Stormzy - Take Me Back (Official Video)',
        'Ed Sheeran',
      ): 'Take Me Back',
      (
        'Marshmello ft. Bastille - Happier (Official Music Video)',
        'Marshmello',
      ): 'Happier',
      ('Other ft. Someone - Song', 'Ed Sheeran'): 'Other ft. Someone - Song',
      ('Six Ft Under', null): 'Six Ft Under',
      ('A Feat of Strength', null): 'A Feat of Strength',
      ('Stay (With Me)', 'Ed Sheeran'): 'Stay (With Me)',
      // Other recordings stay.
      ('Shape of You - Live', 'Ed Sheeran'): 'Shape of You - Live',
      ('Shape of You (Live at Wembley)', null):
          'Shape of You (Live at Wembley)',
      ('Shape of You (Acoustic)', null): 'Shape of You (Acoustic)',
      ('Shape of You (Remix)', null): 'Shape of You (Remix)',
      ('Shape of You (Karaoke Version)', null):
          'Shape of You (Karaoke Version)',
      // Case and diacritics stay.
      ('Lạc Trôi (Official MV)', null): 'Lạc Trôi',
      ('Ế (Lyrics)', null): 'Ế',
      // Nothing but noise: the original.
      ('(Official Video)', null): '(Official Video)',
      ('  Plain Title  ', null): 'Plain Title',
      ('', null): '',
    };
    table.forEach((input, expected) {
      test('${input.$1} / ${input.$2}', () {
        expect(searchTitle(input.$1, artist: input.$2), expected);
      });
    });

    test('artists list names the head', () {
      expect(
        searchTitle(
          'Stormzy - Shape of You',
          artists: ['Ed Sheeran', 'Stormzy'],
        ),
        'Shape of You',
      );
    });

    test('a long run of dashes and brackets stays fast', () {
      final nasty = '${'(' * 2000}${' - ' * 2000}${')' * 2000}';
      final credit = '${' ft. ' * 3000}(';
      final watch = Stopwatch()..start();
      searchTitle(nasty, artist: 'Ed Sheeran');
      searchTitle(credit, artist: 'Ed Sheeran');
      expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
    });
  });

  group('searchArtist', () {
    test('channel suffixes only', () {
      expect(searchArtist('Ed Sheeran - Topic'), 'Ed Sheeran');
      expect(searchArtist('EdSheeranVEVO'), 'EdSheeran');
      expect(searchArtist('Ed Sheeran'), 'Ed Sheeran');
      expect(searchArtist('Vevo'), 'Vevo');
    });
  });

  group('LookupTarget', () {
    final query = const LyricsQuery(
      title: 'Ed Sheeran - Shape of You (Official Video)',
      artist: 'Ed Sheeran - Topic',
      album: 'Divide',
      duration: Duration(seconds: 233),
    );

    test('searchQuery is cleaned, the cache key stays on the raw tags', () {
      final target = LookupTarget(
        trackId: const TrackId(1),
        query: query,
        artists: const ['Ed Sheeran - Topic'],
      );
      expect(target.searchQuery.title, 'Shape of You');
      expect(target.searchQuery.artist, 'Ed Sheeran');
      expect(target.searchQuery.album, 'Divide');
      expect(target.searchQuery.duration, const Duration(seconds: 233));
      expect(target.cacheKey, onlineLyricsCacheKey(query));
    });

    test('the cache key of a clean title is the fixed digest', () {
      // sha256 of `v1|ed sheeran|shape of you||`, as origin/dev computes it.
      expect(
        onlineLyricsCacheKey(
          const LyricsQuery(title: 'Shape of You', artist: 'Ed Sheeran'),
        ),
        '2e20c16b7af4409289264c4a1005c050d24e6b54f2a2b93f032348dca4981d14',
      );
      expect(
        onlineLyricsCacheKey(query),
        isNot(onlineLyricsCacheKey(const LyricsQuery(title: 'Shape of You'))),
        reason: 'raw tags differ, so the rows differ (accepted)',
      );
    });
  });

  group('pipe segments and video titles', () {
    test('a trailing pipe noise segment is cut, the dash head kept', () {
      expect(
        searchTitle(
          'Jah Cure ft. Phyllisia Ross - Risk It All | Official Audio',
          artist: 'VP Records',
        ),
        'Jah Cure ft. Phyllisia Ross - Risk It All',
      );
      expect(searchTitle('Shape of You ｜ Official Video'), 'Shape of You');
      expect(
        searchTitle('Shape of You - Official Video | Lyrics'),
        'Shape of You',
      );
    });

    test('a pipe tail that is not noise stays', () {
      expect(searchTitle('Song | Artist'), 'Song | Artist');
      expect(searchTitle('Live | Remix'), 'Live | Remix');
      expect(searchTitle('Song|Official Audio'), 'Song|Official Audio');
    });

    LookupTarget target({required bool video, String? artist = 'VP Records'}) =>
        LookupTarget(
          trackId: const TrackId(1),
          query: LyricsQuery(
            title: 'Jah Cure ft. Phyllisia Ross - Risk It All | Official Audio',
            artist: artist,
          ),
          artists: [?artist],
          videoTitle: video,
        );

    test('a streamed title splits only in the fallback query', () {
      final t = target(video: true);
      expect(t.searchQuery.title, 'Jah Cure ft. Phyllisia Ross - Risk It All');
      expect(t.searchQuery.artist, 'VP Records');
      final q = t.fallbackQuery!;
      expect(q.title, 'Risk It All');
      expect(q.artist, 'Jah Cure');
      expect(q.artists, ['VP Records']);
    });

    test('a local track with the same tags has no fallback', () {
      final t = target(video: false);
      expect(t.fallbackQuery, isNull);
      expect(t.searchQuery.artist, 'VP Records');
    });

    LookupTarget streamed(String title, String artist) => LookupTarget(
      trackId: const TrackId(1),
      query: LyricsQuery(title: title, artist: artist),
      artists: [artist],
      videoTitle: true,
    );

    test('no split when the raw title names the channel artist', () {
      for (final title in [
        'Ed Sheeran - Shape of You',
        'Ed Sheeran - Shape of You - Acoustic',
      ]) {
        final t = streamed(title, 'Ed Sheeran');
        expect(t.fallbackQuery, isNull, reason: title);
      }
      expect(
        streamed(
          'Ed Sheeran - Shape of You - Acoustic',
          'Ed Sheeran',
        ).searchQuery.title,
        'Shape of You - Acoustic',
      );
    });

    test('a head that is a title splits when the artist is not named', () {
      final q = streamed('Blinding Lights - Remix', 'The Weeknd').fallbackQuery;
      expect(q?.artist, 'Blinding Lights');
    });

    test('the cache key does not change with the flag', () {
      expect(target(video: true).cacheKey, target(video: false).cacheKey);
    });
  });
}
