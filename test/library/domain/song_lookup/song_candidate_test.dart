import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/song_lookup/song_candidate.dart';
import 'package:hilody/src/library/domain/tags/track_edits.dart';

Map<String, Object?> song([Map<String, Object?> extra = const {}]) => {
  'id': 'a',
  'title': 'Yesterday',
  'artists': ['The Beatles'],
  ...extra,
};

List<SongCandidate> read(List<Object?> items) =>
    readSongCandidates(jsonEncode(items)).candidates;

SongCandidate one(Map<String, Object?> extra) => read([song(extra)]).single;

SongRelease release(Map<String, Object?> extra) => one({
  'releases': [
    {'album': 'Help!', ...extra},
  ],
}).releases.single;

/// The item is dropped and the good one next to it stays.
void dropped(Map<String, Object?> extra) => expect(
  read([
    song(extra),
    song({'id': 'good'}),
  ]).map((c) => c.id),
  ['good'],
  reason: '$extra',
);

void main() {
  test('a picture link is https with a host and no user, at most 2048', () {
    const ok = 'https://img.example/a.jpg';
    final longest = 'https://img.example/'.padRight(2048, 'a');
    expect(one({'artworkUrl': ok}).artworkUrl, ok);
    expect(one({'artworkUrl': longest}).artworkUrl, longest);
    expect(release({'artworkUrl': ok}).artworkUrl, ok);
    for (final bad in <Object>[
      7,
      'http://img.example/a.jpg',
      'https:///a.jpg',
      'img.example/a.jpg',
      'https://me:pw@img.example/a.jpg',
      'https://[',
      '${longest}a',
    ]) {
      final answer = readSongCandidates(
        jsonEncode([
          song({
            'artworkUrl': bad,
            'releases': [
              {'album': 'Help!', 'artworkUrl': bad},
            ],
          }),
        ]),
      );
      final c = answer.candidates.single;
      expect(c.artworkUrl, isNull, reason: '$bad');
      expect(c.releases.single.artworkUrl, isNull, reason: '$bad');
      expect(c.releases.single.wrong, isEmpty, reason: '$bad');
      expect(answer.dropped, isEmpty, reason: '$bad');
    }
  });

  test('a whole candidate', () {
    final c = one({
      'durationMs': 125000,
      'version': 'mono',
      'releases': [
        {
          'album': 'Help!',
          'albumArtists': ['The Beatles'],
          'date': '1965-08-06',
          'trackNo': 13,
          'trackTotal': 14.0,
          'discNo': 1,
          'discTotal': 1,
          'compilation': false,
        },
      ],
    });
    expect(
      (c.title, c.artists.single, c.durationMs, c.version),
      ('Yesterday', 'The Beatles', 125000, 'mono'),
    );
    final r = c.releases.single;
    expect(
      (r.album, r.albumArtists.single, r.date, r.trackNo, r.trackTotal),
      ('Help!', 'The Beatles', '1965-08-06', 13, 14),
    );
    expect((r.discNo, r.discTotal, r.compilation), (1, 1, false));
    expect(r.wrong, isEmpty);
  });

  test('the answer as a whole', () {
    final fault = throwsA(isA<SongOutputException>());
    expect(() => readSongCandidates('{}'), fault);
    expect(() => readSongCandidates('nope'), fault);
    expect(
      () => read([
        song({'title': ''}),
      ]),
      fault,
    );
    expect(read([]), isEmpty);
    // 257 KiB of a valid array, in two-byte characters.
    final big = jsonEncode([
      song({'x': 'é' * (129 * 1024)}),
    ]);
    expect(big.length, lessThan(maxSongAnswerBytes));
    expect(() => readSongCandidates(big), fault);
  });

  test('candidates past the 10th and repeated ids are dropped', () {
    final ids = read([
      for (var i = 0; i < 11; i++) song({'id': '$i'}),
    ]);
    expect(ids.map((c) => c.id), [for (var i = 0; i < 10; i++) '$i']);
    expect(
      read([
        song(),
        song({'title': 'Other'}),
      ]).single.title,
      'Yesterday',
    );
  });

  test('a broken id, title or artist list drops the item', () {
    dropped({'id': null});
    dropped({'id': 'a\u0007'});
    dropped({'id': 'a' * 257});
    dropped({'title': 3});
    dropped({'title': 'a' * 301});
    dropped({'title': '\u200b '});
    dropped({'title': 'a\ud800'});
    dropped({'artists': <String>[]});
    dropped({'artists': 'The Beatles'});
    dropped({
      'artists': ['a', 3],
    });
    dropped({'artists': List.filled(21, 'a')});
    dropped({'artists': List.filled(20, '漢' * 300)});
  });

  test('text loses controls, hidden and direction characters', () {
    final c = one({'title': ' Yes\u202eter\u200bday\n\t now \u0000'});
    expect(c.title, 'Yesterday now');
    // Cleaned first, measured after.
    expect(one({'title': '${'a' * 300}\u200b'}).title.length, 300);
  });

  test('duration', () {
    for (final bad in <Object>[0, -1, 1.5, '9', 24 * 3600 * 1000 + 1]) {
      expect(one({'durationMs': bad}).durationMs, isNull, reason: '$bad');
    }
    const day = 24 * 3600 * 1000;
    expect(one({'durationMs': day}).durationMs, day);
    expect(one({'id': 'a' * 256}).id.length, 256);
  });

  test('a bad or long version drops the whole candidate', () {
    dropped({'version': 3});
    dropped({'version': 'v' * 201});
    expect(one({'version': 'v' * 200}).version.length, 200);
  });

  test('releases: at most 50, a broken one dropped alone', () {
    final c = one({
      'releases': [
        3,
        {'album': ''},
        {
          'album': '漢' * 300,
          'albumArtists': ['漢' * 300, '漢' * 300],
        },
        for (var i = 0; i < 51; i++) {'album': '$i'},
      ],
    });
    expect(c.releases.map((r) => r.album), [for (var i = 0; i < 50; i++) '$i']);
  });

  test('compilation only when true', () {
    expect(release({'compilation': true}).compilation, isTrue);
    expect(release({'compilation': 'true'}).compilation, isFalse);
  });

  test('a wrong field is remembered, an absent one is not', () {
    expect(release({}).wrong, isEmpty);
    for (final date in ['2001-02-30', '2001-13', '999', '2101', '1/2/2001']) {
      final r = release({'date': date});
      expect(r.date, isNull, reason: date);
      expect(r.wrong, {TrackEditField.releaseDate}, reason: date);
    }
    for (final date in ['1965', '1965-08', '2000-02-29']) {
      expect(release({'date': date}).date, date);
    }
    for (final names in <Object>[
      <String>[],
      'x',
      [''],
      3,
    ]) {
      expect(release({'albumArtists': names}).wrong, {
        TrackEditField.albumArtist,
      });
    }
  });

  test('number pairs are kept or dropped whole', () {
    for (final (no, total) in <(Object?, Object?)>[
      (14, 13),
      (null, 13),
      (0, 13),
      (1000, null),
      ('A1', 13),
      (1, 1000),
      (1, 'x'),
    ]) {
      final r = release({'trackNo': no, 'trackTotal': total, 'discNo': 1});
      expect((r.trackNo, r.trackTotal, r.discNo), (null, null, 1));
      expect(r.wrong, {
        TrackEditField.trackNo,
        TrackEditField.trackTotal,
      }, reason: '$no/$total');
    }
    expect(release({'discNo': 3, 'discTotal': 2}).wrong, {
      TrackEditField.discNo,
      TrackEditField.discTotal,
    });
    final r = release({'trackNo': 999});
    expect((r.trackNo, r.trackTotal, r.wrong.length), (999, null, 0));
  });

  test('invisible characters outside the format group', () {
    for (final hidden in ['\u3164', '\u115f', '\u2800', '\u034f', '\ufe0f']) {
      dropped({'title': hidden});
      dropped({'version': hidden});
    }
    expect(one({'title': 'a\u3164b'}).title, 'ab');
    expect(one({'title': '\u2764\ufe0f'}).title, '\u2764\ufe0f');
  });

  test('a version with half a character drops the candidate', () {
    dropped({'version': 'live\ud800'});
  });

  test('only the first few reasons are kept', () {
    final answer = readSongCandidates(jsonEncode([0, 0, 0, 0, 0, song()]));
    expect(answer.dropped.length, maxSongDropReasons);
  });
}
