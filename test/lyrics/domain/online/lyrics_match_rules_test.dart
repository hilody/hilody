import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/domain/scan/artist_split.dart';
import 'package:kanaru/src/lyrics/domain/online/lyrics_artist_match.dart';
import 'package:kanaru/src/lyrics/domain/online/lyrics_artist_names.dart';
import 'package:kanaru/src/lyrics/domain/online/lyrics_candidate.dart';
import 'package:kanaru/src/lyrics/domain/online/lyrics_match.dart';
import 'package:kanaru/src/lyrics/domain/online/lyrics_match_keys.dart';

const _body = LyricsBody(syncedLrc: '[00:01.00] a', plain: 'a');

LyricsCandidate _candidate(String artist, {Duration? duration}) =>
    LyricsCandidate(
      providerId: 'p',
      remoteId: artist,
      title: 'Như Một Người Rưng',
      artist: artist,
      duration: duration,
      body: _body,
    );

LyricsQuery _query(String artist, {List<String> artists = const []}) =>
    LyricsQuery(
      title: 'Như Một Người Rưng',
      artist: artist,
      artists: artists,
      duration: const Duration(minutes: 2, seconds: 59),
    );

void main() {
  group('artist cut on both sides', () {
    const tag = 'Hà An Huy & Osad';
    for (final remote in [
      'Osad, Hà An Huy',
      'OSAD và Hà An Huy',
      'Osad feat. Hà An Huy',
    ]) {
      test('"$tag" matches "$remote" (2:59 vs 2:57)', () {
        final m = matchCandidate(
          _query(tag),
          _candidate(remote, duration: const Duration(minutes: 2, seconds: 57)),
        );
        expect(m.goodMatch, isTrue);
      });
    }

    test('an unrelated artist is still rejected', () {
      expect(artistMatches(tag, 'Sơn Tùng M-TP'), isFalse);
      expect(artistMatches(tag, 'Sơn Tùng M-TP, Snoop Dogg'), isFalse);
    });

    test('the track artists list counts on the local side', () {
      expect(artistMatches('Various Artists', 'Osad'), isFalse);
      expect(
        artistMatches('Various Artists', 'Osad', localArtists: ['Osad']),
        isTrue,
      );
    });

    test('an x between names splits, a trailing X stays', () {
      expect(artistMatches('Skrillex x Diplo', 'Diplo'), isTrue);
      expect(artistMatches('Lil Nas X & Billy Ray Cyrus', 'Lil Nas X'), isTrue);
      expect(matchArtistNamesOf('Lil Nas X & Billy Ray Cyrus'), [
        'Lil Nas X',
        'Billy Ray Cyrus',
      ]);
    });
  });

  group('the user rules', () {
    final kept = ArtistSplitRules(
      separators: const [';', '/'],
      keepWhole: const ['Earth, Wind & Fire'],
    );

    test('a kept-whole name is not split by the extra separators', () {
      expect(matchArtistNamesOf('Earth, Wind & Fire', rules: kept), [
        'Earth, Wind & Fire',
      ]);
      expect(artistMatches('Earth, Wind & Fire', 'Earth, Wind & Fire'), isTrue);
      expect(
        artistMatches('Earth, Wind & Fire', 'Earth, Wind & Fire', rules: kept),
        isTrue,
      );
      // Cut into its parts, "Wind" must not match a lone "Fire" record.
      expect(artistMatches('Earth, Wind & Fire', 'Fire', rules: kept), isFalse);
    });

    test('a user-added separator is honoured on both sides', () {
      final plus = ArtistSplitRules(
        separators: const [';', '+'],
        keepWhole: const [],
      );
      expect(matchArtistNamesOf('Osad+Hà An Huy', rules: plus), [
        'Osad',
        'Hà An Huy',
      ]);
      expect(artistMatches('Osad+Hà An Huy', 'Hà An Huy', rules: plus), isTrue);
      expect(artistMatches('Hà An Huy', 'Osad+Hà An Huy', rules: plus), isTrue);
    });
  });

  group('strict form, for a result without a duration', () {
    test('the first tag artist must be the record or one of its names', () {
      expect(
        artistMatchesExactly('Hà An Huy & Osad', 'Osad, Hà An Huy'),
        isTrue,
      );
      expect(artistMatchesExactly('Hà An Huy & Osad', 'Osad'), isFalse);
      expect(
        artistMatchesExactly('Earth, Wind & Fire', 'Earth, Wind & Fire'),
        isTrue,
      );
      expect(artistMatchesExactly('Earth, Wind & Fire', 'Earth'), isFalse);
      expect(artistMatchesExactly('Unknown Artist', 'Unknown Artist'), isFalse);
    });

    test('a record with no duration needs an exact title and artist', () {
      expect(
        matchCandidate(
          _query('Hà An Huy & Osad'),
          _candidate('Osad'),
        ).goodMatch,
        isFalse,
      );
      expect(
        matchCandidate(
          _query('Hà An Huy & Osad'),
          _candidate('Osad, Hà An Huy'),
        ).goodMatch,
        isTrue,
      );
    });
  });

  test('a no-duration record by one band member is not accepted', () {
    bool good(String tag, String remote) =>
        matchCandidate(_query(tag), _candidate(remote)).goodMatch;
    expect(good('Earth, Wind & Fire', 'Earth'), isFalse);
    expect(good('Earth, Wind & Fire', 'Earth, Wind & Fire'), isTrue);
    expect(good('Hà An Huy & Osad', 'Osad, Hà An Huy'), isTrue);
  });

  test('kept-whole masking holds beside another separator', () {
    final kept = ArtistSplitRules(
      separators: const [';'],
      keepWhole: const ['Earth, Wind & Fire'],
    );
    const tag = 'Earth, Wind & Fire; Someone';
    expect(artistMatches(tag, 'Earth, Wind & Fire', rules: kept), isTrue);
    expect(artistMatches(tag, 'Wind', rules: kept), isFalse);
    expect(matchArtistNamesOf(tag, rules: kept), [
      'Earth, Wind & Fire',
      'Someone',
    ]);
  });

  test('the cache key keeps the raw tags (existing rows stay reachable)', () {
    final key = onlineLyricsCacheKey(
      const LyricsQuery(
        title: 'Như Một Người Rưng',
        artist: 'Hà An Huy & Osad',
        album: 'X',
        duration: Duration(minutes: 2, seconds: 59),
      ),
    );
    expect(
      key,
      'c9444ae3fabbbacd6e598d09759d1cac4e74f5b77544396a9231c72c1638619d',
    );
  });
}

List<String> matchArtistNamesOf(String value, {ArtistSplitRules? rules}) =>
    matchArtistNames(value, rules: rules);
