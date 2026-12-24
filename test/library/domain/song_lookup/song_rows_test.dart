import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/song_lookup/song_candidate.dart';
import 'package:hilody/src/library/domain/song_lookup/song_match.dart';
import 'package:hilody/src/library/domain/song_lookup/song_rows.dart';

SongCandidate song({
  String id = '1',
  String title = 'Hello',
  List<String> artists = const ['Band'],
  int? ms = 200000,
  String version = '',
  List<SongRelease> releases = const [SongRelease(album: 'Home', trackNo: 1)],
}) => SongCandidate(
  id: id,
  title: title,
  artists: artists,
  durationMs: ms,
  version: version,
  releases: releases,
);

SongResults results({List<String> albums = const []}) => SongResults(
  query: const SongQuery(title: 'Hello', artist: 'Band'),
  sourceOrder: const ['a', 'b', 'c'],
  albums: albums,
  durationMs: 200000,
);

/// `album/sources`, `?` for another version, `-` for another song.
List<String> shown(List<SongRow> rows) => [
  for (final r in rows)
    '${const ['', '?', '-'][r.group.index]}'
        '${r.entries.first.release?.album ?? ''}/'
        '${r.entries.map((e) => e.sourceId).join()}',
];

void main() {
  test('which picture a result shows', () {
    const with_ = SongRelease(album: 'Home', artworkUrl: 'album');
    const without = SongRelease(album: 'Home');
    String? pick(String? own, List<SongRelease> releases) => songArtworkUrl(
      SongCandidate(
        id: '1',
        title: 'Hello',
        artists: const ['Band'],
        artworkUrl: own,
        releases: releases,
      ),
      releases.firstOrNull,
    );
    // One release or none: the recording's picture first.
    expect(pick('song', const [with_]), 'song');
    expect(pick(null, const [with_]), 'album');
    expect(pick('song', const []), 'song');
    expect(pick(null, const [without]), isNull);
    // Several: the row's album first.
    expect(pick('song', const [with_, without]), 'album');
    expect(pick('song', const [without, with_]), 'song');
    expect(pick(null, const [without, with_]), isNull);
  });

  test('a merged row borrows the picture, and links never split rows', () {
    SongCandidate at(String? url) => song(
      releases: [SongRelease(album: 'Home', artworkUrl: url)],
    );
    final row =
        (results()..add({
              'a': [at(null)],
              'b': [at('b.jpg')],
            }))
            .rows
            .single;
    expect(row.artworks, [(sourceId: 'b', url: 'b.jpg')]);
    final two =
        (results()..add({
              'a': [at('a.jpg')],
              'b': [at('b.jpg')],
            }))
            .rows
            .single;
    expect(two.artworks, [
      (sourceId: 'a', url: 'a.jpg'),
      (sourceId: 'b', url: 'b.jpg'),
    ]);
  });

  int merged(SongCandidate b, {SongCandidate? a}) =>
      (results()..add({
            'a': [a ?? song()],
            'b': [b],
          }))
          .rows
          .length;

  test('the same recording and release of two sources is one row', () {
    expect(merged(song(title: 'hello!')), 1);
    expect(merged(song(ms: 203000)), 1);
    expect(merged(song(ms: null)), 1);
    expect(
      merged(song(releases: const [SongRelease(album: 'Home - Single')])),
      1,
    );
    expect(
      merged(
        song(releases: const []),
        a: song(releases: const []),
      ),
      1,
    );
  });

  test('any difference keeps two rows', () {
    for (final other in [
      song(title: 'Hallo'),
      song(artists: const ['Band', 'Guest']),
      song(releases: const [SongRelease(album: 'Away', trackNo: 1)]),
      song(releases: const [SongRelease(album: 'Home', trackNo: 2)]),
      song(releases: const []),
      song(version: 'clean'),
      song(ms: 203001),
    ]) {
      expect(merged(other), 2, reason: '${other.title} ${other.version}');
    }
  });

  test('lengths do not drift along a chain', () {
    final r = results()
      ..add({
        'a': [song(ms: 197000)],
        'b': [song(ms: 200000)],
        'c': [song(ms: 203000)],
      });
    expect(shown(r.rows), ['Home/ab', 'Home/c']);
  });

  test('every entry of a row is compared, not only the first', () {
    final r = results()
      ..add({
        'a': [song(ms: 200000)],
        'b': [song(ms: 197000)],
        'c': [song(ms: 203000)],
      });
    expect(shown(r.rows), ['Home/ab', 'Home/c']);
  });

  test('a take of another length or a live one keeps its own row', () {
    final r = results()
      ..add({
        'a': [song(ms: 260000)],
        'b': [song(ms: null)],
      });
    expect(shown(r.rows), ['Home/b', '?Home/a']);
    const live = SongRelease(album: 'Live at Home');
    const studio = SongRelease(album: 'Studio');
    final takes = results()
      ..add({
        'a': [
          song(releases: const [live]),
        ],
        'b': [
          song(releases: const [live, studio]),
        ],
      });
    expect(takes.rows, hasLength(3));
  });

  test('two releases of one source never merge', () {
    final r = results()
      ..add({
        'a': [
          song(
            releases: const [
              SongRelease(album: 'Home', date: '2000'),
              SongRelease(album: 'Home', date: '2001'),
            ],
          ),
        ],
      });
    expect(r.rows, hasLength(2));
  });

  test('the groups', () {
    final r = results()
      ..add({
        'a': [
          song(id: 'other', title: 'Bye'),
          song(id: 'live', version: 'live'),
          song(id: 'long', ms: 260000),
          song(id: 'unknown', ms: null),
        ],
      });
    expect(r.rows.map((e) => e.entries.first.match.candidate.id), [
      'unknown',
      'live',
      'long',
      'other',
    ]);
    expect(r.rows.map((e) => e.group), [
      SongRowGroup.main,
      SongRowGroup.otherVersion,
      SongRowGroup.otherVersion,
      SongRowGroup.other,
    ]);
  });

  SongCandidate on(String id, String album, {bool compilation = false}) => song(
    id: id,
    releases: [SongRelease(album: album, compilation: compilation)],
  );

  test('own album, then albums before compilations, then source order', () {
    final r = results(albums: ['Mine'])
      ..add({
        'b': [on('1', 'B one'), on('2', 'Mine - EP')],
        'a': [on('1', 'Hits', compilation: true), on('2', 'A one')],
      });
    expect(shown(r.rows), ['Mine - EP/b', 'A one/a', 'B one/b', 'Hits/a']);
  });

  test('a late source changes no row; its new rows go last', () {
    final r = results()
      ..add({
        'b': [on('1', 'One'), on('2', 'Two')],
      })
      ..add({
        'a': [on('1', 'New'), on('2', 'Two')],
      });
    expect(shown(r.rows), ['One/b', 'Two/ba', 'New/a']);
    expect(r.rows.map((e) => e.more), [false, false, true]);
    // Alone, the late source lists and fills all of its own.
    expect(shown(r.of('a')), ['New/a', 'Two/a']);
    // Again: ignored.
    r.add({
      'a': [on('3', 'Three')],
    });
    expect(r.rows, hasLength(3));
  });

  test('late rows go below every group, as they arrive', () {
    final r = results()
      ..add({
        'b': [song(title: 'Bye')],
      })
      ..add({
        'c': [on('1', 'C')],
        'a': [song(id: '2', version: 'live'), on('1', 'A')],
      });
    expect(shown(r.rows), ['-Home/b', 'A/a', 'C/c', '?Home/a']);
    r.add({
      'd': [on('1', 'D')],
    });
    expect(shown(r.rows).last, 'D/d');
  });

  test('rows of one late call still lead with the first source', () {
    final r = results()
      ..add({
        'b': [on('1', 'One')],
      })
      ..add({
        'c': [on('1', 'New')],
        'a': [on('1', 'New')],
      });
    expect(shown(r.rows), ['One/b', 'New/ac']);
  });

  test('with no row yet the answers are ranked as usual', () {
    final r = results()
      ..add({'b': const []})
      ..add({
        'a': [song(title: 'Bye'), on('2', 'A')],
      });
    expect(shown(r.rows), ['A/a', '-Home/a']);
    expect(r.rows.any((e) => e.more), isFalse);
  });

  test('five releases a recording together, all of them alone', () {
    final many = song(
      releases: [for (var i = 0; i < 8; i++) SongRelease(album: 'A$i')],
    );
    final r = results()
      ..add({
        'a': [many],
        'b': [song(id: '2', releases: many.releases)],
      });
    expect(shown(r.rows), ['A0/ab', 'A1/ab', 'A2/ab', 'A3/ab', 'A4/ab']);
    expect(r.of('a'), hasLength(8));
    expect(shown(r.of('b')).first, 'A0/b');
    expect(r.of('c'), isEmpty);
  });
}
