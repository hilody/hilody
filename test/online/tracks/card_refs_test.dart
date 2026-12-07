import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/domain/tags/extra_tags.dart';
import 'package:kanaru/src/online/data/tracks/card_refs.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';

RefEntry e(String id, [String? name]) => RefEntry(id: id, name: name ?? 'N$id');

String blob(Object? online, {Map<String, Object?> more = const {}}) =>
    jsonEncode({'v': 1, ...more, 'online': online});

int bytes(String? s) => utf8.encode(s!).length;

void main() {
  group('encode and decode', () {
    test('round trip keeps order and the album', () {
      final refs = CardRefs(
        artists: [e('a1', 'Ed Sheeran'), e('a2', 'Justin Bieber')],
        album: e('al1', 'Divide'),
      );
      final raw = encodeCardRefs(null, refs);
      expect(jsonDecode(raw!), {
        'v': 1,
        'online': {
          'artists': [
            {'id': 'a1', 'name': 'Ed Sheeran'},
            {'id': 'a2', 'name': 'Justin Bieber'},
          ],
          'album': {'id': 'al1', 'name': 'Divide'},
        },
      });
      expect(decodeCardRefs(raw), refs);
    });

    test('nothing to store is null; empty refs keep other keys only', () {
      expect(encodeCardRefs(null, CardRefs.empty), isNull);
      final existing = encodeExtraTags(releaseDate: '2017-03-03')!;
      expect(encodeCardRefs(existing, CardRefs.empty), existing);
      expect(
        encodeCardRefs(blob({'album': {}}), CardRefs.empty),
        isNull,
        reason: 'only refs were there',
      );
    });

    test('other keys of a v1 object stay, refs give way to them', () {
      final existing = encodeExtraTags(
        releaseDate: '2017-03-03',
        description: 'Note',
      )!;
      final raw = encodeCardRefs(existing, CardRefs(album: e('al', 'Divide')));
      final json = jsonDecode(raw!) as Map;
      expect(json['releaseDate'], '2017-03-03');
      expect(json['description'], 'Note');
      expect(decodeCardRefs(raw).album, e('al', 'Divide'));
      expect(decodeExtraTags(raw).description, 'Note');

      final big = encodeExtraTags(description: 'x' * 5000)!;
      expect(bytes(big), lessThanOrEqualTo(maxExtraTagsBytes));
      final cut = encodeCardRefs(big, CardRefs(artists: [e('a', 'A' * 100)]));
      expect(decodeExtraTags(cut).description, startsWith('xxx'));
      expect(bytes(cut), lessThanOrEqualTo(maxExtraTagsBytes));
    });

    test('unknown keys of the object are kept as they are', () {
      final raw = encodeCardRefs(
        '{"v":1,"future":{"a":[1,2]}}',
        CardRefs(album: e('al')),
      );
      expect((jsonDecode(raw!) as Map)['future'], {
        'a': [1, 2],
      });
    });

    test('broken JSON or a non-object counts as empty', () {
      for (final raw in ['{', 'nope', '[]', '"s"', '42', 'null', '', null]) {
        expect(canWriteCardRefs(raw), isTrue, reason: '$raw');
        expect(decodeCardRefs(raw), CardRefs.empty, reason: '$raw');
        final out = encodeCardRefs(raw, CardRefs(album: e('al')));
        expect(decodeCardRefs(out).album, e('al'), reason: '$raw');
      }
    });

    test('another version decodes as no refs and is not writable', () {
      final raw = jsonEncode({
        'v': 2,
        'online': {
          'album': {'id': 'x', 'name': 'y'},
        },
      });
      expect(decodeCardRefs(raw), CardRefs.empty);
      expect(canWriteCardRefs(raw), isFalse);
      expect(canWriteCardRefs('{"online":{}}'), isFalse);
      expect(canWriteCardRefs('{"v":"1"}'), isFalse);
      expect(canWriteCardRefs('{"v":1}'), isTrue);
      expect(canWriteCardRefs('{"v":1,"x":1e999}'), isFalse);
    });
  });

  group('hostile data is never stored or read', () {
    final badIds = <String>[
      'https://evil.example/x',
      '//evil.example/x',
      'a\u0000b',
      'a\nb',
      'a\u007fb',
      '.',
      '..',
      '',
      '\ud800',
      'ok\udc00',
      'x' * 201,
    ];

    test('the encoder drops entries with a bad id or name', () {
      for (final id in badIds) {
        final raw = encodeCardRefs(
          null,
          CardRefs(artists: [e(id), e('good')], album: e(id)),
        );
        final back = decodeCardRefs(raw);
        expect(back.artists, [e('good')], reason: 'id $id');
        expect(back.album, isNull, reason: 'id $id');
        expect(raw, isNot(contains('evil.example')));
      }
      expect(encodeCardRefs(null, CardRefs(album: e('a', ''))), isNull);
      expect(encodeCardRefs(null, CardRefs(album: e('a', '\ud800'))), isNull);
      expect(encodeCardRefs(null, CardRefs(album: e('a', 'n' * 301))), isNull);
      // A name at the limit is fine; an id at the limit as well.
      expect(
        decodeCardRefs(
          encodeCardRefs(null, CardRefs(album: e('x' * 200, 'n' * 300))),
        ).album,
        isNotNull,
      );
    });

    test('the decoder does not trust stored data either', () {
      for (final id in badIds) {
        final raw = blob({
          'artists': [
            {'id': id, 'name': 'Bad'},
            {'id': 'good', 'name': 'Good'},
          ],
          'album': {'id': id, 'name': 'Bad'},
        });
        final back = decodeCardRefs(raw);
        expect(back.artists, [e('good', 'Good')], reason: 'id $id');
        expect(back.album, isNull, reason: 'id $id');
      }
    });

    test('wrong types anywhere never throw and give no refs', () {
      final cases = <Object?>[
        1,
        'x',
        [],
        null,
        {'artists': 'x', 'album': 5},
        {'artists': {}, 'album': []},
        {
          'artists': [
            1,
            null,
            'a',
            [],
            {},
            {'id': 1, 'name': 'n'},
          ],
          'album': {'id': 'a'},
        },
        {
          'artists': [
            {'id': 'a', 'name': 1},
            {'id': null, 'name': 'n'},
          ],
          'album': {'name': 'n'},
        },
      ];
      for (final online in cases) {
        expect(decodeCardRefs(blob(online)), CardRefs.empty, reason: '$online');
      }
      expect(
        decodeCardRefs('{"v":1,"online":{"artists":[{"id":"a","name":'),
        CardRefs.empty,
      );
    });

    test('the decoder reads at most ten artists', () {
      final raw = blob({
        'artists': [
          for (var i = 0; i < 30; i++) {'id': 'a$i', 'name': 'N$i'},
        ],
      });
      expect(decodeCardRefs(raw).artists, hasLength(10));
    });
  });

  group('size cap', () {
    test('artists go from the end, then the album', () {
      final artists = [for (var i = 0; i < 10; i++) e('a$i' * 60, 'N' * 300)];
      final refs = CardRefs(artists: artists, album: e('al', 'Divide'));
      final raw = encodeCardRefs(null, refs);
      expect(bytes(raw), lessThanOrEqualTo(maxExtraTagsBytes));
      final back = decodeCardRefs(raw);
      expect(back.artists, artists.take(back.artists.length).toList());
      expect(back.artists.length, lessThan(10));
      expect(back.album, e('al', 'Divide'));
    });

    test('the album goes when not even one artist-free blob fits', () {
      final existing = encodeExtraTags(description: 'y' * 4040)!;
      final refs = CardRefs(
        artists: [e('a', 'Artist')],
        album: e('al', 'Album ' * 20),
      );
      final raw = encodeCardRefs(existing, refs);
      expect(bytes(raw), lessThanOrEqualTo(maxExtraTagsBytes));
      expect(decodeCardRefs(raw), CardRefs.empty);
      expect(decodeExtraTags(raw).description, startsWith('yyyy'));
    });

    test('JSON escapes that blow up the size are counted in bytes', () {
      // A quote or backslash takes two bytes; every 4-byte rune stays four.
      final name = '"\\' * 150;
      final emoji = '😀' * 150;
      final refs = CardRefs(
        artists: [
          for (var i = 0; i < 10; i++) e('i$i"\\', i.isEven ? name : emoji),
        ],
        album: e('al', name),
      );
      final raw = encodeCardRefs(null, refs);
      expect(bytes(raw), lessThanOrEqualTo(maxExtraTagsBytes));
      final back = decodeCardRefs(raw);
      expect(back.artists, isNotEmpty);
      expect(back.artists.length, lessThan(10));
      for (var i = 0; i < back.artists.length; i++) {
        expect(back.artists[i], refs.artists[i]);
      }
    });

    test('a blob at exactly the limit is kept, one byte over is cut', () {
      final refs = CardRefs(album: e('a', 'Divide'));
      String existing(int n) => jsonEncode({'v': 1, 'description': 'z' * n});
      var n = 3000;
      while (decodeCardRefs(encodeCardRefs(existing(n + 1), refs)).album !=
          null) {
        n++;
      }
      final fits = encodeCardRefs(existing(n), refs);
      expect(bytes(fits), maxExtraTagsBytes);
      expect(decodeCardRefs(fits).album, isNotNull);
      final over = encodeCardRefs(existing(n + 1), refs);
      expect(over, existing(n + 1));
    });
  });

  group('value type', () {
    test('equal by value; toString holds no names or ids', () {
      final a = CardRefs(artists: [e('id1', 'Secret Name')], album: e('id2'));
      final b = CardRefs(artists: [e('id1', 'Secret Name')], album: e('id2'));
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(CardRefs(artists: [e('id1', 'Other')], album: e('id2'))));
      expect('$a$b${e('id1', 'Secret Name')}', isNot(contains('Secret')));
      expect('$a', isNot(contains('id1')));
      expect('${e('id1')}', isNot(contains('id1')));
    });
  });

  group('SongRefsState', () {
    OnlineCard card({
      String? artist,
      List<CardRef> artists = const [],
      CardRef? album,
    }) => OnlineCard(
      kind: OnlineCardKind.track,
      id: 't',
      title: 'Shape of You',
      artist: artist,
      artists: artists,
      album: album,
    );

    SongRefsState stored({String? artist = 'Ed Sheeran', String? album}) {
      return SongRefsState(
        artist: artist,
        album: album ?? 'Divide',
        raw: encodeCardRefs(
          null,
          CardRefs(artists: [e('a1', 'Ed Sheeran')], album: e('al1', 'Divide')),
        ),
      );
    }

    test('artists with ids replace; without ids they stay', () {
      final s = stored();
      s.apply(
        card(
          artist: 'Ed Sheeran',
          artists: const [CardRef(name: 'Ed')],
        ),
      );
      expect(s.refs.artists, [e('a1', 'Ed Sheeran')]);
      s.apply(
        card(
          artist: 'Stormzy',
          artists: const [CardRef(id: 'a9', name: 'Stormzy')],
        ),
      );
      expect(s.refs.artists, [e('a9', 'Stormzy')]);
      expect(s.refs.album, e('al1', 'Divide'));
    });

    test('a changed artist text without ids clears; absent text keeps', () {
      final keep = stored()..apply(card());
      expect(keep.refs.artists, isNotEmpty);
      final same = stored()..apply(card(artist: 'Ed Sheeran'));
      expect(same.refs.artists, isNotEmpty);
      final changed = stored()..apply(card(artist: 'Stormzy'));
      expect(changed.refs.artists, isEmpty);
      expect(changed.refs.album, isNotNull);
    });

    test(
      'album: absent keeps, id replaces, same name keeps, new name clears',
      () {
        final absent = stored()..apply(card());
        expect(absent.refs.album, e('al1', 'Divide'));
        final replaced = stored()
          ..apply(
            card(
              album: const CardRef(id: 'al2', name: 'Multiply'),
            ),
          );
        expect(replaced.refs.album, e('al2', 'Multiply'));
        final same = stored()
          ..apply(card(album: const CardRef(name: 'Divide')));
        expect(same.refs.album, e('al1', 'Divide'));
        final renamed = stored()
          ..apply(card(album: const CardRef(name: 'Multiply')));
        expect(renamed.refs.album, isNull);
        expect(renamed.refs.artists, isNotEmpty);
      },
    );

    test('a repeated card follows the text the earlier card left', () {
      final s = stored();
      s.apply(card(album: const CardRef(name: 'Multiply')));
      expect(s.refs.album, isNull);
      s.apply(
        card(
          album: const CardRef(id: 'al2', name: 'Multiply'),
        ),
      );
      s.apply(card(album: const CardRef(name: 'Multiply')));
      expect(s.refs.album, e('al2', 'Multiply'));
    });
  });

  group('SongRefsState without artist text', () {
    OnlineCard ids(String id, String name) => OnlineCard(
      kind: OnlineCardKind.track,
      id: 't',
      title: 'Shape of You',
      artists: [CardRef(id: id, name: name)],
    );

    test('a mismatch is never stored', () {
      final s = SongRefsState(
        artist: 'Ed Sheeran',
        raw: encodeCardRefs(null, CardRefs(artists: [e('a1', 'Ed Sheeran')])),
      )..apply(ids('st', 'Stormzy'));
      expect(s.refs.artists, [e('a1', 'Ed Sheeran')]);
    });

    test('the same names refresh the ids', () {
      final s = SongRefsState(
        artist: 'Ed Sheeran',
        raw: encodeCardRefs(null, CardRefs(artists: [e('a1', 'Ed Sheeran')])),
      )..apply(ids('a2', 'Ed Sheeran'));
      expect(s.refs.artists, [e('a2', 'Ed Sheeran')]);
    });

    test('names are compared one by one, not as joined text', () {
      final s =
          SongRefsState(
            artist: 'A, B, C',
            raw: encodeCardRefs(
              null,
              CardRefs(artists: [e('a', 'A, B'), e('c', 'C')]),
            ),
          )..apply(
            OnlineCard(
              kind: OnlineCardKind.track,
              id: 't',
              title: 'x',
              artists: const [
                CardRef(id: 'a2', name: 'A'),
                CardRef(id: 'b2', name: 'B, C'),
              ],
            ),
          );
      expect(s.refs.artists, [e('a', 'A, B'), e('c', 'C')]);
    });

    test('no text anywhere: replaced', () {
      final s = SongRefsState()..apply(ids('st', 'Stormzy'));
      expect(s.refs.artists, [e('st', 'Stormzy')]);
    });

    test('stored text but no stored refs: kept empty', () {
      final s = SongRefsState(artist: 'Ed Sheeran')
        ..apply(ids('st', 'Stormzy'));
      expect(s.refs.artists, isEmpty);
    });
  });

  group('fit against a simple reference', () {
    // The old rule, written the slow obvious way.
    CardRefs reference(String? existing, CardRefs refs) {
      var artists = [...refs.artists];
      var album = refs.album;
      while (true) {
        final c = CardRefs(artists: artists, album: album);
        if (c.isEmpty) return c;
        final others = jsonDecode(existing ?? '{"v":1}') as Map;
        final blob = jsonEncode({
          ...others,
          'online': {
            if (artists.isNotEmpty)
              'artists': [
                for (final a in artists) {'id': a.id, 'name': a.name},
              ],
            if (album != null) 'album': {'id': album.id, 'name': album.name},
          },
        });
        if (bytes(blob) <= maxExtraTagsBytes) return c;
        if (artists.isNotEmpty) {
          artists = artists.sublist(0, artists.length - 1);
        } else {
          album = null;
        }
      }
    }

    test('equals the reference at the boundary, escapes and multi-byte', () {
      final pieces = ['a', '"', '\\', 'é', '€', '😀', '\n\t'];
      var checked = 0;
      for (var seed = 0; seed < 300; seed++) {
        String name(int n) =>
            [for (var i = 0; i < n; i++) pieces[(seed * 7 + i * 3) % 7]].join();
        final count = 1 + seed % 10;
        final unit = 60 + (seed * 13) % 140;
        final refs = CardRefs(
          artists: [
            for (var i = 0; i < count; i++)
              e('i$i${'x€😀"\\' * (unit % 9)}', name(unit + i)),
          ],
          album: seed.isEven ? e('al$seed', name(1 + seed % 90)) : null,
        );
        final existing = seed % 5 == 0
            ? jsonEncode({'v': 1, 'description': 'd' * (seed * 9 % 2500)})
            : null;
        final got = fitCardRefs(existing, refs);
        expect(got.refs, reference(existing, refs), reason: 'seed $seed');
        if (got.blob != null) {
          expect(bytes(got.blob), lessThanOrEqualTo(maxExtraTagsBytes));
          expect(decodeCardRefs(got.blob), got.refs);
        }
        checked++;
      }
      expect(checked, 300);
    });
  });

  group('decodeExtraTags next to the new key', () {
    test('the song details still read the other fields', () {
      final raw = encodeCardRefs(
        encodeExtraTags(releaseDate: '2017', description: 'About'),
        CardRefs(artists: [e('a', 'Ed Sheeran')]),
      );
      expect(
        decodeExtraTags(raw),
        const ExtraTags(releaseDate: '2017', description: 'About'),
      );
      expect(
        decodeExtraTags(encodeCardRefs(null, CardRefs(album: e('a')))).isEmpty,
        isTrue,
      );
    });
  });
}
