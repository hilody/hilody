import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/foundation/text/text_fold.dart';
import 'package:kanaru/src/media/domain/library_keys.dart';

void main() {
  group('groupKey', () {
    test('lower, trim, collapse whitespace, keep accents', () {
      expect(groupKey('  Hà   NỘI \t'), 'hà nội');
      expect(groupKey('Hà'), isNot(groupKey('Ha')));
    });
    test('NFC: decomposed equals precomposed', () {
      expect(groupKey('Vũ'), groupKey('Vũ'));
    });
  });

  group('searchForm / sortForm', () {
    test('folds accents', () {
      expect(searchForm(' Vũ  Cát Tường '), 'vu cat tuong');
      expect(sortForm('The Đen 2'), 'the den 2');
    });
    test('reader and writer agree on Vietnamese samples', () {
      for (final s in ['Vũ', 'Đen Vâu', 'Hồ Quang Hiếu', 'Trịnh Công Sơn']) {
        expect(searchForm(searchForm(s)), searchForm(s));
      }
    });
  });

  group('albumArtistKeyFor', () {
    test('album artist, first artist, unknown', () {
      expect(albumArtistKeyFor(albumArtist: 'A', artists: ['B']), 'A');
      expect(albumArtistKeyFor(albumArtist: ' ', artists: ['B', 'C']), 'B');
      expect(albumArtistKeyFor(artists: []), '');
    });
  });

  group('songKey', () {
    test('stable across case and spacing, differs by artist', () {
      expect(
        songKey(title: 'Hà  Nội', artists: ['X']),
        songKey(title: 'hà nội', artists: [' x']),
      );
      expect(
        songKey(title: 'a', artists: ['X']),
        isNot(songKey(title: 'a', artists: ['Y'])),
      );
      expect(songKey(title: 'a', artists: []).length, 16);
    });
  });

  group('encode / decode', () {
    test('album round trip incl. empty, emoji, slash', () {
      for (final k in [
        AlbumKey('', ''),
        AlbumKey('ac/dc', 'back in black'),
        AlbumKey('🎵', 'hà nội ✨'),
        AlbumKey('a', ''),
      ]) {
        final id = k.encode();
        expect(id, matches(RegExp(r'^[A-Za-z0-9_-]+$')));
        expect(AlbumKey.decode(id), k);
      }
    });
    test('artist round trip', () {
      final k = ArtistKey('đen vâu/💿');
      expect(ArtistKey.decode(k.encode()), k);
      expect(ArtistKey.decode(ArtistKey('').encode()), ArtistKey(''));
    });
    test('bad ids decode to null', () {
      expect(AlbumKey.decode('!!!'), isNull);
      expect(AlbumKey.decode(encodeKey('no separator')), isNull);
      expect(ArtistKey.decode('/+='), isNull);
      expect(decodeKey('_w'), isNull); // invalid UTF-8 (0xFF)
    });
  });

  group('invisible characters', () {
    test('are dropped, accents and letters kept', () {
      expect(groupKey('Na\u200bme'), 'name');
      expect(groupKey('\ufeffName'), 'name');
      expect(groupKey('Na\u00adme'), 'name');
      expect(groupKey('\u200b'), '');
      expect(groupKey('Ølsen'), 'ølsen');
      expect(groupKey('Łódź'), 'łódź');
      expect(groupKey('ＡＢＣ'), 'ａｂｃ');
    });
  });

  group('control characters', () {
    test('become spaces', () {
      expect(groupKey('a\u0000b\u001fc\u007fd'), 'a b c d');
      expect(groupKey('x\u001f'), 'x');
    });
    test('NUL in artist round-trips through the key', () {
      final k = ArtistKey(groupKey('Foo\u0000Bar'));
      expect(ArtistKey.decode(k.encode()), k);
      final a = AlbumKey(groupKey('A\u0000B'), groupKey('T\u001f1'));
      expect(AlbumKey.decode(a.encode()), a);
    });
    test('NUL in a part is rejected', () {
      expect(() => ArtistKey('a\u0000b'), throwsA(isA<AssertionError>()));
      expect(() => AlbumKey('a', 'b\u0000c'), throwsA(isA<AssertionError>()));
    });
  });

  group('decode strictness', () {
    test('non-canonical parts and ids are rejected', () {
      expect(ArtistKey.decode(encodeKey('Upper')), isNull);
      expect(ArtistKey.decode(encodeKey(' a')), isNull);
      expect(AlbumKey.decode(encodeKey('a\u0000B')), isNull);
      expect(AlbumKey.decode('${AlbumKey('a', 'b').encode()}='), isNull);
      expect(AlbumKey.decode(encodeKey('a\u0000b\u0000c')), isNull);
    });
  });

  group('albumKeyFor', () {
    test('groups both parts, null for empty album', () {
      expect(
        albumKeyFor(album: ' Hà  Nội ', albumArtist: 'ĐEN', artists: ['x']),
        AlbumKey('đen', 'hà nội'),
      );
      expect(albumKeyFor(album: 'T', artists: [' Vũ ']), AlbumKey('vũ', 't'));
      expect(albumKeyFor(album: 'T', artists: []), AlbumKey('', 't'));
      expect(albumKeyFor(album: '  ', artists: ['x']), isNull);
      expect(albumKeyFor(artists: ['x']), isNull);
    });
    test('songKey skips blank artists', () {
      expect(
        songKey(title: 't', artists: [' ', 'X']),
        songKey(title: 't', artists: ['X']),
      );
    });
    test('composite keys round-trip: multi-owner, VA, byYear, mbid, off', () {
      final cases = [
        albumKeyFor(album: 'Collab', albumArtists: ['A', 'B'], artists: ['X'])!,
        albumKeyFor(
          album: 'Comp',
          albumArtist: 'Various Artists',
          artists: ['X'],
        )!,
        albumKeyFor(
          album: 'Comp',
          albumArtist: 'Nhiều nghệ sĩ',
          artists: ['X'],
          vaScope: vaAlbumScope(1, 'Music/Comp'),
        )!,
        albumKeyFor(
          album: 'Album',
          albumArtist: 'Artist',
          artists: ['X'],
          byYear: true,
          year: 2024,
        )!,
        albumKeyFor(
          album: 'Album',
          albumArtist: 'Artist',
          artists: ['X'],
          byYear: true,
        )!,
        albumKeyFor(
          album: 'Album',
          albumArtist: 'Artist',
          artists: ['X'],
          mbAlbumId: 'mb-1234',
        )!,
        albumKeyFor(
          album: 'Album',
          albumArtist: 'Artist',
          artists: ['X'],
          byYear: true,
          year: 1999,
          mbAlbumId: 'mb-9999',
        )!,
        albumKeyFor(
          album: 'Album',
          albumArtist: 'Artist',
          artists: ['X'],
          byAlbumArtist: false,
        )!,
      ];
      for (final k in cases) {
        expect(AlbumKey.decode(k.encode()), k, reason: k.toString());
      }
      expect(cases[0].artistKey, 'a${albumKeySeparator}b');
      expect(cases[0].isVa, isFalse);
      expect(cases[1].isVa, isTrue);
      expect(cases[1].artistKey, '${albumKeySeparator}va$albumKeySeparator');
      expect(cases[2].isVa, isTrue);
      expect(cases[3].titleKey, 'album${albumKeySeparator}y2024');
      expect(cases[4].titleKey, 'album${albumKeySeparator}y');
      expect(cases[5].titleKey, 'album${albumKeySeparator}mmb-1234');
      expect(
        cases[6].titleKey,
        'album${albumKeySeparator}y1999${albumKeySeparator}mmb-9999',
      );
      expect(cases[7].artistKey, '');
      expect(cases[7].isVa, isFalse);
    });
    test('artist literally named VA does not collide with VA key', () {
      final literal = albumKeyFor(album: 'Self', artists: ['VA'])!;
      final va = albumKeyFor(
        album: 'Self',
        albumArtist: 'VA',
        artists: ['Someone'],
      )!;
      expect(literal.artistKey, 'va');
      expect(literal.isVa, isFalse);
      expect(va.isVa, isTrue);
      expect(literal, isNot(va));
      expect(AlbumKey.decode(literal.encode()), literal);
      expect(AlbumKey.decode(va.encode()), va);
    });
    test('compilation flag: album artist tag wins over compilation (R2)', () {
      final noTag = albumKeyFor(
        album: 'Hits',
        artists: ['Queen'],
        compilation: true,
      )!;
      expect(noTag.isVa, isTrue);

      final withTag = albumKeyFor(
        album: 'Hits',
        albumArtist: 'Queen',
        artists: ['Queen'],
        compilation: true,
      )!;
      expect(withTag.isVa, isFalse);
      expect(withTag.artistKey, 'queen');
    });
    test('A;B equals A; B when passed as split albumArtists', () {
      final a = albumKeyFor(album: 'X', albumArtists: ['A', 'B'], artists: []);
      final b = albumKeyFor(
        album: 'X',
        albumArtists: [' A ', ' B '],
        artists: [],
      );
      expect(a, b);
      expect(a!.artistKey, 'a${albumKeySeparator}b');
    });
    test('malformed composite AlbumKey segments are rejected by decode', () {
      for (final bad in [
        'a$albumKeySeparator\u0000t', // trailing empty artist segment
        'a$albumKeySeparator${albumKeySeparator}b\u0000t', // middle empty
        '${albumKeySeparator}foo$albumKeySeparator\u0000t', // non-va leading empty
        '${albumKeySeparator}va\u0000t', // missing scope separator
        '${albumKeySeparator}va${albumKeySeparator}1/a${albumKeySeparator}x\u0000t',
        'a\u0000${albumKeySeparator}y2020', // empty base title with suffix
        'a\u0000t${albumKeySeparator}yabc', // non-digit year
        'a\u0000t${albumKeySeparator}m', // empty mbid
        'a\u0000t${albumKeySeparator}m123${albumKeySeparator}y2020', // wrong order
        'a\u0000t${albumKeySeparator}x123', // unknown suffix
        'a\u0000t${albumKeySeparator}y2020${albumKeySeparator}y2021', // dup y
      ]) {
        expect(AlbumKey.decode(encodeKey(bad)), isNull, reason: bad);
      }
    });
  });

  group('fixed vectors', () {
    test('groupKey / searchForm / sortForm', () {
      const cases = {
        'Đen Vâu': ['đen vâu', 'den vau'],
        'Nguyễn  Văn\tƯu': ['nguyễn văn ưu', 'nguyen van uu'],
        '東京 事変': ['東京 事変', '東京 事変'],
        'Café ÅNGSTRÖM': ['café ångström', 'cafe angstrom'],
        'Track 01': ['track 01', 'track 01'],
      };
      cases.forEach((input, want) {
        expect(groupKey(input), want[0], reason: input);
        expect(searchForm(input), want[1], reason: input);
        expect(sortForm(input), want[1], reason: input);
      });
    });
    test('songKey is a fixed 16-hex value', () {
      final k = songKey(title: 'Hà Nội', artists: ['Vũ']);
      expect(k, matches(RegExp(r'^[0-9a-f]{16}$')));
      expect(k, '952d66741d7612ab');
    });
  });

  group('writer and reader agree', () {
    test('NFD upper-case padded writer vs NFC reader', () {
      final stored = '  VU\u0303   CA\u0301T  Tu\u031Bo\u031Bng ';
      const reader = 'vũ cát tương';
      expect(groupKey(stored), groupKey(reader));
      expect(searchForm(stored), searchForm(reader));
      expect(searchForm(stored), 'vu cat tuong');
      expect(foldedContains(searchForm(stored), 'vu'), isTrue);
      expect(foldedContains(stored, 'VŨ cát'), isTrue);
    });
  });

  group('languageKey', () {
    test('two-letter codes map to ISO 639-3', () {
      const expected = {
        'vi': 'vie',
        'en': 'eng',
        'ja': 'jpn',
        'ko': 'kor',
        'zh': 'zho',
        'fr': 'fra',
        'de': 'deu',
        'es': 'spa',
        'it': 'ita',
        'pt': 'por',
        'ru': 'rus',
        'th': 'tha',
        'id': 'ind',
        'ms': 'msa',
        'hi': 'hin',
        'ar': 'ara',
        'nl': 'nld',
        'pl': 'pol',
        'tr': 'tur',
        'sv': 'swe',
        'uk': 'ukr',
        'cs': 'ces',
        'el': 'ell',
        'fa': 'fas',
        'ro': 'ron',
        'sk': 'slk',
        'he': 'heb',
      };
      expected.forEach(
        (raw, key) => expect(languageKey(raw), key, reason: raw),
      );
    });
    test('bibliographic three-letter codes map to the ISO 639-3 code', () {
      const expected = {
        'chi': 'zho',
        'fre': 'fra',
        'ger': 'deu',
        'dut': 'nld',
        'cze': 'ces',
        'gre': 'ell',
        'per': 'fas',
        'rum': 'ron',
        'slo': 'slk',
      };
      expected.forEach(
        (raw, key) => expect(languageKey(raw), key, reason: raw),
      );
    });
    test('the table maps every key to a three-letter code', () {
      for (final key in languageCodeTable.keys) {
        expect(languageKey(key), matches(RegExp(r'^[a-z]{3}$')), reason: key);
      }
      expect(languageCodeTable.keys.where((k) => k.length == 2).length, 183);
    });
    test('more fixed vectors', () {
      expect(languageKey('sl'), 'slv');
      expect(languageKey('lt'), 'lit');
      expect(languageKey('ur'), 'urd');
      expect(languageKey('af'), 'afr');
      expect(languageKey('ga'), 'gle');
      expect(languageKey('no'), 'nor');
      expect(languageKey('sw'), 'swa');
      expect(languageKey('bh'), isNull);
    });
    test('trims and lower-cases', () {
      expect(languageKey(' VI '), 'vie');
      expect(languageKey('ENG'), 'eng');
      expect(languageKey('\tZho\n'), 'zho');
    });
    test('other three-letter codes are kept', () {
      expect(languageKey('vie'), 'vie');
      expect(languageKey('deu'), 'deu');
      expect(languageKey('yue'), 'yue');
    });
    test('undetermined, empty and malformed values are unknown', () {
      for (final raw in [
        null,
        '',
        '   ',
        'und',
        'UND',
        'zxx',
        'mul',
        'x',
        'xx',
        'abcd',
        'v1e',
        'en-US',
        'vi_VN',
        'ti\u1ebfng vi\u1ec7t',
        '123',
      ]) {
        expect(languageKey(raw), isNull, reason: '$raw');
      }
    });
  });
}
