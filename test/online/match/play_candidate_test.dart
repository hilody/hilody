import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/song_lookup/song_match.dart';
import 'package:hilody/src/online/domain/match/play_candidate.dart';

typedef _Card = ({String id, PlayListing listing});

_Card _card(
  String title, {
  String artist = 'Adele',
  List<String>? artists,
  String album = '',
  int? ms = 200000,
  String id = 'a',
}) => (
  id: id,
  listing: PlayListing(
    title: title,
    artists: artists ?? [artist],
    album: album,
    durationMs: ms,
  ),
);

const _hello = WantedSong(title: 'Hello', artist: 'Adele', durationMs: 200000);

PlayMatch<_Card> _judge(_Card card, {WantedSong wanted = _hello}) =>
    rankPlayVersions(wanted, [card], (c) => c.listing).single;

void main() {
  test('what real sources answered: only the reviewed versions are sure', () {
    final cases = jsonDecode(
      File('test/online/match/fixtures/play_search_answers.json')
          .readAsStringSync(),
    ) as List<Object?>;
    for (final raw in cases.cast<Map<String, Object?>>()) {
      final w = raw['wanted']! as Map<String, Object?>;
      final ranked = rankPlayVersions(
        WantedSong(
          title: w['title']! as String,
          artist: w['artist']! as String,
          album: w['album']! as String,
          durationMs: w['durationMs'] as int?,
        ),
        (raw['cards']! as List<Object?>).cast<Map<String, Object?>>(),
        wholeAnswer: true,
        (c) => PlayListing(
          title: c['title']! as String,
          artists: (c['artists']! as List<Object?>).cast<String>(),
          album: c['album'] as String? ?? '',
          durationMs: c['ms'] as int?,
        ),
      );
      expect(
        {for (final m in ranked.where((m) => m.sure)) m.item['id']},
        (raw['sure']! as List<Object?>).toSet(),
        reason: '${w['artist']} - ${w['title']}',
      );
    }
  });

  group('never sure', () {
    for (final (name, card) in [
      ('live in the title', _card('Hello (Live)')),
      ('live only in the album', _card('Hello', album: 'Live at the Hall')),
      ('karaoke in the title', _card('Hello (Karaoke)')),
      ('karaoke only in the channel', _card('Hello', artist: 'Adele Karaoke')),
      ('a remix', _card('Hello (Remix)')),
      ('sped up', _card('Hello (sped-up)')),
      ('another singer', _card('Hello', artist: 'Lionel Richie')),
      ('another channel', _card('Adele - Hello', artist: 'Some Uploader')),
      ('4 seconds off', _card('Hello', ms: 204000)),
      ('no length', _card('Hello', ms: null)),
      ('a note that says more', _card('Hello (Official Fan Edit)')),
    ]) {
      test(name, () {
        final match = _judge(card);
        expect(match.sure, isFalse);
        expect(match.sameSong, isTrue);
      });
    }

    test('the wanted song without a length', () {
      const wanted = WantedSong(title: 'Hello', artist: 'Adele');
      expect(_judge(_card('Hello'), wanted: wanted).sure, isFalse);
    });

    test('a take the wanted song has and the result does not', () {
      const wanted = WantedSong(
        title: 'Hello',
        artist: 'Adele',
        album: 'Live at the Hall',
        durationMs: 200000,
      );
      expect(_judge(_card('Hello'), wanted: wanted).sure, isFalse);
    });
  });

  group('sure', () {
    for (final (name, card) in [
      ('the song', _card('Hello')),
      ('the artist in the title', _card('Adele - Hello')),
      ('a video title', _card('Hello (Official Music Video) [4K]')),
      ('a title ending in a harmless bar', _card('Hello | Official M/V')),
      ('a topic channel', _card('Hello', artist: 'Adele - Topic')),
      ('a VEVO channel', _card('Hello', artist: 'AdeleVEVO')),
      ('an official channel', _card('Hello', artist: 'Adele Official')),
    ]) {
      test(name, () => expect(_judge(card).sure, isTrue));
    }

    test('a live version of a song that is live', () {
      const wanted = WantedSong(
        title: 'Hello (Live)',
        artist: 'Adele',
        durationMs: 200000,
      );
      expect(_judge(_card('Hello (Live)'), wanted: wanted).sure, isTrue);
    });
  });

  test('more than advertising after the bar is another title', () {
    final match = _judge(_card('Hello | Cover by me'));
    expect(match.sure, isFalse);
    expect(match.sameSong, isFalse);
  });

  // Title and artist are clean: only the word in the album tells the takes
  // apart, so each case guards its own word.
  group('a word for another take, in the album only', () {
    for (final album in [
      'Live!',
      'Liveshow 2020',
      'In Concert',
      'MTV Unplugged',
      'Ao Vivo em Lisboa',
      'En Vivo',
      'Karaoke Hits',
      'Karaokê',
      'Instrumentals',
      'Beats',
      'Remixes',
      'Remixed',
      'Mashups',
      'Acoustic Sessions',
      'Hello (Piano Version)',
      'Lo-Fi Nights',
      'Demos',
      'Covers',
      'Speed Up Hits',
      'Sped-Up Hits',
      'Slowed',
      'Nightcore',
      '8D Audio',
      'Tuyển Tập Hát Lại',
      'Nhạc Sống Quê Hương',
      'ライブ盤',
      '라이브',
      'カラオケ集',
    ]) {
      test(album, () {
        final match = _judge(_card('Hello', album: album));
        expect(match.sure, isFalse);
        expect(match.match.reasons, contains(SongMatchReason.otherVersion));
      });
    }
  });

  test('a take word in the name of the song hides no other take', () {
    const wanted = WantedSong(
      title: 'Live Forever',
      artist: 'Adele',
      album: 'Live Forever - Single',
      durationMs: 200000,
    );
    bool sure(String album) =>
        _judge(_card('Live Forever', album: album), wanted: wanted).sure;
    expect(sure('Live at the Hall'), isFalse);
    expect(sure('Live Forever (Single)'), isTrue);
    expect(sure(''), isTrue);
  });

  group('a word inside another word says nothing', () {
    for (final album in [
      'Alive',
      'Delivery',
      'Discovery',
      'ドライブ',
      'ライブラリ',
      '드라이브',
      '라이브러리',
    ]) {
      test(album, () {
        expect(_judge(_card('Hello', album: album)).sure, isTrue);
      });
    }
  });

  test('a take word in the channel name counts', () {
    final match = _judge(_card('Hello', artist: 'Adele Karaoke'));
    expect(match.match.reasons, contains(SongMatchReason.otherVersion));
  });

  group('a guest only one side names is never sure', () {
    const featured = WantedSong(
      title: 'Hello (feat. X)',
      artist: 'Adele',
      durationMs: 200000,
    );
    const duet = WantedSong(
      title: 'Hello',
      artist: 'Adele & X',
      durationMs: 200000,
    );
    for (final (name, wanted, card) in [
      ('in brackets, the result', _hello, _card('Hello (feat. X)')),
      ('in wide brackets', _hello, _card('Hello （feat. X）')),
      ('without brackets', _hello, _card('Hello ft. X')),
      ('in brackets, the wanted song', featured, _card('Hello')),
      ('in the artists', _hello, _card('Hello', artists: ['Adele', 'X'])),
      ('before the singer', _hello, _card('Hello', artists: ['X', 'Adele'])),
      ('a singer is missing', duet, _card('Hello')),
      ('more after the guest', featured, _card('Hello ft. X (Radio Edit)')),
    ]) {
      test(name, () {
        final match = _judge(card, wanted: wanted);
        expect(match.sure, isFalse);
        expect(match.sameSong, isTrue);
      });
    }
  });

  group('the same guests written elsewhere are sure', () {
    const featured = WantedSong(
      title: 'Hello (feat. X)',
      artist: 'Adele',
      durationMs: 200000,
    );
    const duet = WantedSong(
      title: 'Hello',
      artist: 'Adele & X',
      durationMs: 200000,
    );
    for (final (name, wanted, card) in [
      ('title to artists', featured, _card('Hello', artists: ['Adele', 'X'])),
      ('artists to title', duet, _card('Hello (feat. X)')),
      ('both in the title', featured, _card('Hello ft. X')),
      ('before the title', duet, _card('Adele, X - Hello')),
    ]) {
      test(name, () => expect(_judge(card, wanted: wanted).sure, isTrue));
    }
  });

  group('a title picked out of its parts is never sure', () {
    for (final title in [
      'Hello | OFFICIAL MV | Adele',
      'HELLO ｜ Adele',
      'Adele | Hello | Official M/V',
    ]) {
      test(title, () {
        final match = _judge(_card(title));
        expect(match.sure, isFalse);
        expect(match.sameSong, isTrue);
      });
    }

    test('a karaoke part keeps it another title', () {
      final match = _judge(_card('Karaoke | Hello | Adele'));
      expect(match.sure, isFalse);
      expect(match.sameSong, isFalse);
    });
  });

  group('"with" in brackets names a guest', () {
    const featured = WantedSong(
      title: 'Hello (with X)',
      artist: 'Adele',
      durationMs: 200000,
    );
    for (final (name, card) in [
      ('feat. in the title', _card('Hello (feat. X)')),
      ('with in wide brackets', _card('Hello （With X）')),
      ('in the artists', _card('Hello', artists: ['Adele', 'X'])),
    ]) {
      test(name, () => expect(_judge(card, wanted: featured).sure, isTrue));
    }

    test('a result without the guest stays unsure', () {
      expect(_judge(_card('Hello'), wanted: featured).sure, isFalse);
      expect(_judge(_card('Hello (with X)')).sure, isFalse);
    });

    test('outside brackets it is a word of the name', () {
      final match = _judge(_card('Hello with X'));
      expect(match.sure, isFalse);
      expect(match.sameSong, isFalse);
    });
  });

  group('a guest only the artist list of a result names', () {
    final duet = _card('Hello', artists: ['Adele', 'X'], id: 'duet');
    List<String> sure(
      List<_Card> cards, {
      WantedSong wanted = _hello,
      bool wholeAnswer = true,
    }) => [
      for (final m in rankPlayVersions(
        wanted,
        cards,
        (c) => c.listing,
        wholeAnswer: wholeAnswer,
      ))
        if (m.sure) m.item.id,
    ];

    test('is sure when the answer has no other lineup', () {
      expect(sure([duet]), ['duet']);
      // Covers by others say nothing about who the wanted artist sang with.
      expect(sure([duet, _card('Hello', artist: 'Y', id: 'cover')]), ['duet']);
    });

    test('is not sure outside a whole answer', () {
      expect(sure([duet], wholeAnswer: false), isEmpty);
    });

    for (final (name, rival) in [
      ('the song without the guest', _card('Hello', id: 'b')),
      ('the guest in a title', _card('Hello (feat. Z)', id: 'b')),
      ('another guest', _card('Hello', artists: ['Adele', 'Z'], id: 'b')),
      ('one guest more', _card('Hello', artists: ['Adele', 'X', 'Z'], id: 'b')),
      ('a longer video of it', _card('Adele - Hello', ms: 290000, id: 'b')),
      ('a take of it', _card('Hello (Live)', id: 'b')),
      (
        'a video with more in its title',
        _card('Hello Official Video', id: 'b'),
      ),
      ('a dash the rules do not cut at', _card('Adele – Hello', id: 'b')),
    ]) {
      test('is not sure beside $name', () {
        expect(sure([duet, rival]), isNot(contains('duet')));
      });
    }

    for (final (name, card) in [
      ('read out of one channel name', _card('Hello', artist: 'Adele & X')),
      ('before the wanted artist', _card('Hello', artists: ['X', 'Adele'])),
      ('in the title too', _card('Hello (feat. X)', artists: ['Adele', 'X'])),
      (
        'named by the album too',
        _card('Hello', artists: ['Adele', 'X'], album: 'Hello (with X)'),
      ),
      (
        'when the album names a guest the list does not',
        _card('Hello', artists: ['Adele', 'X'], album: 'Hello (with Y)'),
      ),
      (
        'named by the album without "feat."',
        _card('Hello', artists: ['Adele', 'DJ X'], album: 'Hello (DJ X Edit)'),
      ),
      ('on a remix', _card('Hello (Remix)', artists: ['Adele', 'X'])),
      ('4 seconds off', _card('Hello', artists: ['Adele', 'X'], ms: 204000)),
    ]) {
      test('is not sure $name', () => expect(sure([card]), isEmpty));
    }

    test('is sure beside a take with more in its title', () {
      expect(sure([duet, _card('Hello Live on TV', id: 'b')]), ['duet']);
    });

    test('is not sure when the wanted song names two', () {
      const wanted = WantedSong(
        title: 'Hello',
        artist: 'Adele & W',
        durationMs: 200000,
      );
      expect(
        sure([
          _card('Hello', artists: ['Adele', 'W', 'X']),
        ], wanted: wanted),
        isEmpty,
      );
    });
  });

  test('another song is not the same song', () {
    expect(_judge(_card('Skyfall')).sameSong, isFalse);
  });
}
