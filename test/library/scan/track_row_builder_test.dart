import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart' hide TrackEdits;
import 'package:hilody/src/library/data/scan/track_row_builder.dart';
import 'package:hilody/src/library/domain/cloud/cloud_versions.dart';
import 'package:hilody/src/library/domain/scan/lrc_match.dart';
import 'package:hilody/src/library/domain/scan/native_failure.dart';
import 'package:hilody/src/library/domain/scan/read_rules.dart';
import 'package:hilody/src/library/domain/scan/scan_diff.dart';
import 'package:hilody/src/library/domain/scan/scan_folder.dart';
import 'package:hilody/src/library/domain/scan/scan_versions.dart';
import 'package:hilody/src/library/domain/scan/tag_read.dart';
import 'package:hilody/src/library/domain/tags/extra_tags.dart';
import 'package:hilody/src/library/domain/tags/track_edits.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/storage/domain/local_folder_listing.dart';

const _folder = ScanFolder(sourceId: 7, sourceUid: 'src-7', root: '/music');
const _file = ListedFile(
  locator: 'Album/01 Hà Nội.mp3',
  sizeBytes: 123,
  mtimeMs: 456,
);

TagRead _ok(TagFields f) => TagRead(path: '/music/${_file.locator}', fields: f);

TagRead _err(String kind, bool transient) => TagRead(
  path: '/music/${_file.locator}',
  error: NativeFailure(kind: kind, transient: transient),
);

BuiltTrack _build(
  TagRead read, {
  StoredTrackRow? stored,
  LrcMatch? lrc,
  ListedFile file = _file,
  LibraryReadRules? readRules,
}) => buildTrackRow(
  readRules: readRules,
  folder: _folder,
  file: file,
  read: read,
  now: 9000,
  stored: stored,
  lrc: lrc,
);

T _v<T>(Value<T> v) => v.value;

extension on BuiltTrack {
  List<String> get ownerKeys => [
    for (final o in names.lists[TrackNameTable.albumArtists]!) o.key,
  ];

  List<({String key, String name})> get artistList =>
      names.lists[TrackNameTable.artists]!;
}

void main() {
  test(
    'stored-column rule: every derived column comes from the key functions',
    () {
      final b = _build(
        _ok(
          const TagFields(
            title: 'Hà Nội',
            artists: ['Hà Anh Tuấn; Đen Vâu'],
            album: 'Album Tên',
            albumArtists: ['Various'],
            genres: ['Pop', 'Rock'],
            composers: ['Nhạc sĩ'],
            titleSort: 'Ha Noi',
            artistSort: 'Tuan, Ha Anh',
            albumSort: 'Album Ten',
            year: 2020,
            trackNo: 1,
            trackTotal: 12,
            discNo: 1,
            discTotal: 2,
            durationMs: 200000,
            bitrate: 320,
            sampleRate: 44100,
            bitDepth: 16,
            channels: 2,
            codec: 'MP3',
          ),
        ),
      );
      final r = b.row;
      expect(_v(r.title), 'Hà Nội');
      expect(_v(r.titleSearch), searchForm('Hà Nội'));
      expect(_v(r.titleSearch), 'ha noi');
      expect(_v(r.titleSort), sortForm('Ha Noi'));
      expect(_v(r.artist), 'Hà Anh Tuấn; Đen Vâu');
      expect(_v(r.artistSearch), searchForm('Hà Anh Tuấn Đen Vâu'));
      expect(_v(r.album), 'Album Tên');
      expect(_v(r.albumSearch), searchForm('Album Tên'));
      expect(_v(r.albumArtist), 'Various');
      expect(_v(r.albumArtistSearch), searchForm('Various'));
      final key = albumKeyFor(
        album: 'Album Tên',
        albumArtist: 'Various',
        artists: ['Hà Anh Tuấn', 'Đen Vâu'],
      )!;
      expect(_v(r.albumArtistKey), key.artistKey);
      expect(_v(r.albumTitleKey), key.titleKey);
      expect(_v(r.genre), 'Pop; Rock');
      expect(_v(r.genreSearch), searchForm('Pop; Rock'));
      expect(_v(r.songKey), songKey(title: 'Hà Nội', artists: ['Hà Anh Tuấn']));
      expect(_v(r.artistSort), sortForm('Tuan, Ha Anh'));
      expect(_v(r.albumSort), sortForm('Album Ten'));
      expect(_v(r.composer), 'Nhạc sĩ');
      expect(_v(r.codec), 'MP3');
      expect(_v(r.year), 2020);
      expect(_v(r.durationMs), 200000);
      expect(_v(r.trackNo), 1);
      expect(_v(r.discTotal), 2);
      expect(_v(r.scanError), isNull);
      expect(
        [for (final a in b.artistList) a.name],
        ['Hà Anh Tuấn', 'Đen Vâu'],
      );
      expect(b.artistList.first.key, groupKey('Hà Anh Tuấn'));
    },
  );

  test('identity and file columns', () {
    final b = _build(_ok(const TagFields(title: 'T')));
    final r = b.row;
    expect(_v(r.uid), trackUid('src-7', _file.locator));
    expect(_v(r.sourceId), 7);
    expect(_v(r.locator), _file.locator);
    expect(_v(r.relPath), _file.locator);
    expect(_v(r.mtimeMs), 456);
    expect(_v(r.sizeBytes), 123);
    expect(_v(r.revision), '456:123');
    expect(_v(r.addedAt), 9000);
    expect(_v(r.updatedAt), 9000);
    expect(_v(r.tagsVersion), tagsPassVersion);
    expect(_v(r.keysVersion), libraryKeysVersion);
    expect(_v(r.coverScanVersion), 0);
    expect(r.status.present, isFalse);
  });

  test('an empty album stores both keys and the album as NULL', () {
    final b = _build(_ok(const TagFields(title: 'T', album: '  ')));
    expect(_v(b.row.album), isNull);
    expect(_v(b.row.albumArtistKey), isNull);
    expect(_v(b.row.albumTitleKey), isNull);
    expect(_v(b.row.albumSearch), isNull);
  });

  test('the album artist key falls back to the first split artist', () {
    final b = _build(
      _ok(const TagFields(title: 'T', album: 'X', artists: ['A feat. B'])),
    );
    expect(_v(b.row.albumArtistKey), 'a');
    expect(_v(b.row.albumArtistSearch), 'a');
  });

  test(
    'album owners: split album-artist tag joined with U+001F in album key',
    () {
      final b = _build(
        _ok(
          const TagFields(
            title: 'T',
            album: 'X',
            artists: ['Q'],
            albumArtists: ['Calvin Harris; Dua Lipa'],
          ),
        ),
      );
      expect(b.ownerKeys, ['calvin harris', 'dua lipa']);
      expect(
        _v(b.row.albumArtistKey),
        'calvin harris${albumKeySeparator}dua lipa',
      );
      expect(
        _v(b.row.albumBaseArtistKey),
        'calvin harris${albumKeySeparator}dua lipa',
      );
      expect(_v(b.row.albumBaseTitleKey), 'x');
    },
  );

  test(
    'a separator rule edit updates both owners and the composite album key',
    () {
      const f = TagFields(title: 'T', album: 'X', albumArtists: ['A & B']);
      final plain = _build(_ok(f));
      final split = _build(
        _ok(f),
        readRules: LibraryReadRules(
          separators: [...defaultArtistSeparators, '&'],
        ),
      );
      expect(plain.ownerKeys, ['a & b']);
      expect(split.ownerKeys, ['a', 'b']);
      expect(_v(plain.row.albumArtistKey), 'a & b');
      expect(_v(split.row.albumArtistKey), 'a${albumKeySeparator}b');
      expect(_v(split.row.albumBaseArtistKey), 'a${albumKeySeparator}b');
      expect(_v(split.row.albumTitleKey), _v(plain.row.albumTitleKey));
    },
  );

  test('A;B and A; B produce the same composite album artist key', () {
    final compact = _build(
      _ok(const TagFields(title: 'T', album: 'X', albumArtists: ['A;B'])),
    );
    final spaced = _build(
      _ok(const TagFields(title: 'T', album: 'X', albumArtists: ['A; B'])),
    );
    final multi = _build(
      _ok(const TagFields(title: 'T', album: 'X', albumArtists: ['A', 'B'])),
    );
    expect(_v(compact.row.albumBaseArtistKey), 'a${albumKeySeparator}b');
    expect(
      _v(spaced.row.albumBaseArtistKey),
      _v(compact.row.albumBaseArtistKey),
    );
    expect(
      _v(multi.row.albumBaseArtistKey),
      _v(compact.row.albumBaseArtistKey),
    );
  });

  test('VA album-artist tag produces VA key and no owner rows (D8)', () {
    for (final vaName in [
      'Various Artists',
      'various',
      'VA',
      'Nhiều nghệ sĩ',
      'Nhiều ca sĩ',
    ]) {
      final b = _build(
        _ok(
          TagFields(
            title: 'T',
            album: 'Comp',
            artists: const ['Singer'],
            albumArtists: [vaName],
          ),
        ),
      );
      expect(_v(b.row.albumBaseArtistKey), vaArtistKey(), reason: vaName);
      expect(_v(b.row.albumArtistKey), vaArtistKey(), reason: vaName);
      expect(b.ownerKeys, isEmpty, reason: vaName);
    }
  });

  test('compilation flag: VA only when album-artist tag is absent (R2)', () {
    final noTag = _build(
      _ok(
        const TagFields(
          title: 'T',
          album: 'Hits',
          artists: ['Queen'],
          compilation: true,
        ),
      ),
    );
    expect(_v(noTag.row.albumBaseArtistKey), vaArtistKey());
    expect(noTag.ownerKeys, isEmpty);

    final withTag = _build(
      _ok(
        const TagFields(
          title: 'T',
          album: 'Hits',
          artists: ['Queen'],
          albumArtists: ['Queen'],
          compilation: true,
        ),
      ),
    );
    expect(_v(withTag.row.albumBaseArtistKey), 'queen');
    expect(withTag.ownerKeys, ['queen']);
  });

  test(
    'album owners: first track artist without the tag, none without album',
    () {
      final noTag = _build(
        _ok(const TagFields(title: 'T', album: 'X', artists: ['A feat. B'])),
      );
      expect(noTag.ownerKeys, ['a']);
      final noAlbum = _build(
        _ok(const TagFields(title: 'T', artists: ['A'], albumArtists: ['A'])),
      );
      expect(noAlbum.ownerKeys, isEmpty);
    },
  );

  test('an album-artist tag that splits to nothing falls back to the first '
      'track artist', () {
    final b = _build(
      _ok(
        const TagFields(
          title: 'T',
          album: 'X',
          artists: ['A feat. B'],
          albumArtists: ['; ;'],
        ),
      ),
    );
    expect(b.ownerKeys, ['a']);
  });

  test('a row without genre writes genre as explicit NULL', () {
    final b = _build(_ok(const TagFields(title: 'T')));
    expect(b.row.genre.present, isTrue);
    expect(_v(b.row.genre), isNull);
  });

  test('a blank title falls back to the file stem', () {
    final b = _build(_ok(const TagFields(title: '  ')));
    expect(_v(b.row.title), '01 Hà Nội');
    expect(_v(b.row.titleSearch), searchForm('01 Hà Nội'));
    expect(_v(b.row.titleSort), searchForm('01 Hà Nội'));
  });

  test('language: tag vi gives vie, detection is only a fallback', () {
    final tagged = _build(
      _ok(
        const TagFields(title: 'T', languageTag: 'vi', detectedLanguage: 'eng'),
      ),
    );
    expect(_v(tagged.row.language), 'vie');
    expect(_v(tagged.row.languageDetected), 0);

    final detected = _build(
      _ok(const TagFields(title: 'T', detectedLanguage: 'zho')),
    );
    expect(_v(detected.row.language), 'zho');
    expect(_v(detected.row.languageDetected), 1);

    final none = _build(_ok(const TagFields(title: 'T', languageTag: 'und')));
    expect(_v(none.row.language), isNull);
    expect(_v(none.row.languageDetected), 0);
  });

  test('language source: tag only, detected only', () {
    const both = TagFields(
      title: 'T',
      languageTag: 'vi',
      detectedLanguage: 'eng',
    );
    const onlyDetected = TagFields(title: 'T', detectedLanguage: 'zho');
    const onlyTag = TagFields(title: 'T', languageTag: 'vi');
    LibraryReadRules rules(LanguageSource s) =>
        LibraryReadRules(languageSource: s);

    final tagOnly = rules(LanguageSource.tagOnly);
    expect(_v(_build(_ok(both), readRules: tagOnly).row.language), 'vie');
    final noTag = _build(_ok(onlyDetected), readRules: tagOnly);
    expect(_v(noTag.row.language), isNull);
    expect(_v(noTag.row.languageDetected), 0);

    // "Detection only" is not available: it never blanks a tagged file and
    // behaves as the default (tag, else detected).
    final detectedOnly = rules(LanguageSource.detectedOnly);
    final d = _build(_ok(onlyTag), readRules: detectedOnly);
    expect(_v(d.row.language), 'vie');
    expect(_v(d.row.languageDetected), 0);
    final detected = _build(_ok(onlyDetected), readRules: detectedOnly);
    expect(_v(detected.row.language), 'zho');
    expect(_v(detected.row.languageDetected), 1);
  });

  test('artist rules from the read rules split and key the row', () {
    final b = _build(
      _ok(const TagFields(title: 'T', artists: ['A, B'], album: 'X')),
      readRules: LibraryReadRules(separators: [',']),
    );
    expect(b.artistList.map((a) => a.name), ['A', 'B']);
    expect(_v(b.row.albumArtistKey), isNotNull);
    final plain = _build(_ok(const TagFields(title: 'T', artists: ['A, B'])));
    expect(plain.artistList.map((a) => a.name), ['A, B']);
  });

  group('cover_scan_version', () {
    final stored = StoredTrackRow(
      id: 1,
      locator: _file.locator,
      status: 'present',
      revision: '456:123',
    );

    test('reset for a new row', () {
      expect(
        _v(_build(_ok(const TagFields(title: 'T'))).row.coverScanVersion),
        0,
      );
    });

    test('reset when the revision changed', () {
      final b = _build(
        _ok(const TagFields(title: 'T')),
        stored: StoredTrackRow(
          id: 1,
          locator: _file.locator,
          status: 'present',
          revision: '1:1',
        ),
      );
      expect(_v(b.row.coverScanVersion), 0);
    });

    test('reset when the row recorded an error', () {
      final b = _build(
        _ok(const TagFields(title: 'T')),
        stored: StoredTrackRow(
          id: 1,
          locator: _file.locator,
          status: 'present',
          revision: '456:123',
          hasError: true,
        ),
      );
      expect(_v(b.row.coverScanVersion), 0);
      expect(_v(b.row.coverError), isNull);
    });

    test('kept by a keys-only re-read', () {
      final b = _build(_ok(const TagFields(title: 'T')), stored: stored);
      expect(b.row.coverScanVersion.present, isFalse);
    });
  });

  group('errors', () {
    test(
      'a permanent error gives a filename-only row with current versions',
      () {
        final b = _build(_err('corrupt', false));
        final r = b.row;
        expect(_v(r.title), '01 Hà Nội');
        expect(_v(r.scanError), 'corrupt');
        expect(_v(r.tagsVersion), tagsPassVersion);
        expect(_v(r.mtimeMs), 456);
        expect(_v(r.sizeBytes), 123);
        expect(_v(r.revision), '456:123');
        expect(_v(r.artist), isNull);
        expect(b.artistList, isEmpty);
      },
    );

    test(
      'a transient error on a new file leaves version 0 and no file columns',
      () {
        final b = _build(_err('timeout', true));
        final r = b.row;
        expect(_v(r.title), '01 Hà Nội');
        expect(_v(r.scanError), 'timeout');
        expect(_v(r.tagsVersion), 0);
        expect(r.mtimeMs.present, isTrue);
        expect(_v(r.mtimeMs), isNull);
        expect(_v(r.sizeBytes), isNull);
        expect(_v(r.revision), isNull);
        expect(_v(r.keysVersion), libraryKeysVersion);
      },
    );

    test('a transient error on an existing row is never built', () {
      final stored = StoredTrackRow(
        id: 1,
        locator: _file.locator,
        status: 'present',
      );
      expect(
        () => _build(_err('io', true), stored: stored),
        throwsArgumentError,
      );
    });

    test('a permanent error on an existing row rewrites it filename-only', () {
      final stored = StoredTrackRow(
        id: 1,
        locator: _file.locator,
        status: 'present',
        revision: '1:1',
      );
      final b = _build(_err('unsupported', false), stored: stored);
      expect(_v(b.row.tagsVersion), tagsPassVersion);
      expect(_v(b.row.revision), '456:123');
      expect(_v(b.row.coverScanVersion), 0);
    });
  });

  group('details', () {
    test('none without a comment or sidecar', () {
      expect(_build(_ok(const TagFields(title: 'T'))).details, isNull);
    });

    test('sidecar and comment are written together', () {
      final b = _build(
        _ok(const TagFields(title: 'T', comment: 'hi')),
        lrc: const LrcMatch(locator: 'Album/01 Hà Nội.lrc', revision: '1:2'),
      );
      expect(_v(b.details!.comment), 'hi');
      expect(b.details!.lrcLocator, 'Album/01 Hà Nội.lrc');
      expect(b.details!.lrcRevision, '1:2');
    });

    test('an existing details row is cleared when the sidecar is gone', () {
      final b = _build(
        _ok(const TagFields(title: 'T')),
        stored: StoredTrackRow(
          id: 1,
          locator: _file.locator,
          status: 'present',
          revision: '456:123',
          hasDetails: true,
        ),
      );
      expect(b.details!.lrcLocator, isNull);
      expect(_v(b.details!.comment), isNull);
    });
  });

  group('extra tags', () {
    test('release date and description are encoded together', () {
      final b = _build(
        _ok(
          const TagFields(
            title: 'T',
            releaseDate: '2018-03-15',
            description: 'About',
          ),
        ),
      );
      expect(
        decodeExtraTags(_v(b.details!.extraTags)),
        const ExtraTags(releaseDate: '2018-03-15', description: 'About'),
      );
    });

    test('a date-only file has no description key', () {
      final b = _build(
        _ok(const TagFields(title: 'T', releaseDate: '2018-03-15')),
      );
      final json = jsonDecode(_v(b.details!.extraTags)!) as Map;
      expect(json.containsKey('description'), isFalse);
      expect(json['releaseDate'], '2018-03-15');
    });

    test('without either field and no details row nothing is written', () {
      expect(_build(_ok(const TagFields(title: 'T'))).details, isNull);
    });

    test(
      'an existing details row gets an explicit NULL when both are gone',
      () {
        final b = _build(
          _ok(const TagFields(title: 'T')),
          stored: StoredTrackRow(
            id: 1,
            locator: _file.locator,
            status: 'present',
            revision: '456:123',
            hasDetails: true,
          ),
        );
        expect(b.details!.extraTags.present, isTrue);
        expect(_v(b.details!.extraTags), isNull);
      },
    );
  });

  test('the companion passes the snapshot helper pairing checks', () {
    // Every pair is written together, with and without values.
    for (final f in const [
      TagFields(),
      TagFields(title: 'T', album: 'A', genres: ['G']),
      TagFields(album: '\u0001'),
    ]) {
      final cols = _build(_ok(f)).row.toColumns(false);
      expect(cols.containsKey('title'), cols.containsKey('title_search'));
      expect(cols.containsKey('album'), cols.containsKey('album_title_key'));
      expect(cols.containsKey('album'), cols.containsKey('album_artist_key'));
    }
  });

  test('composers are split by the artist rules, display keeps raw values', () {
    final b = _build(
      _ok(const TagFields(title: 'T', composers: ['A; B; C; a'])),
    );
    expect(_v(b.row.composer), 'A; B; C; a');
    expect(_v(b.row.composerSearch), searchForm('A B C'));
    final list = b.names.lists[TrackNameTable.composers]!;
    expect(list.map((c) => c.name), ['A', 'B', 'C']);
    expect(list.map((c) => c.key), ['a', 'b', 'c']);
  });

  test(
    'multi-value artists, album artists, composers, genres trust the list',
    () {
      final b = _build(
        _ok(
          const TagFields(
            title: 'T',
            album: 'X',
            artists: ['AC/DC', 'B (feat. C)'],
            albumArtists: ['AC/DC', 'Queen'],
            composers: ['A/B', 'C'],
            genres: ['Rock/Roll', 'Pop'],
          ),
        ),
        readRules: LibraryReadRules(
          separators: const ['/'],
          keepWhole: const [],
          genreSeparators: const ['/'],
          genreKeepWhole: const [],
        ),
      );
      expect(b.artistList.map((a) => a.name), ['AC/DC', 'B', 'C']);
      expect(b.ownerKeys, ['ac/dc', 'queen']);
      expect(b.names.lists[TrackNameTable.composers]!.map((c) => c.name), [
        'A/B',
        'C',
      ]);
      expect(b.names.lists[TrackNameTable.genres]!.map((g) => g.name), [
        'Rock/Roll',
        'Pop',
      ]);
    },
  );

  test('genres split by genre rules and keep default genres whole', () {
    final b = _build(
      _ok(
        const TagFields(
          title: 'T',
          genres: ['Rock; Pop / R&B/Soul, Folk, World, & Country, pop'],
        ),
      ),
    );
    expect(_v(b.row.genre), 'Rock; Pop; R&B/Soul; Folk, World, & Country');
    expect(b.names.lists[TrackNameTable.genres]!.map((g) => g.name), [
      'Rock',
      'Pop',
      'R&B/Soul',
      'Folk, World, & Country',
    ]);
  });

  test('custom genre rules from LibraryReadRules split genres', () {
    final b = _build(
      _ok(const TagFields(title: 'T', genres: ['A|B; C'])),
      readRules: LibraryReadRules(
        genreSeparators: const ['|'],
        genreKeepWhole: const [],
      ),
    );
    expect(b.names.lists[TrackNameTable.genres]!.map((g) => g.name), [
      'A',
      'B; C',
    ]);
  });

  test('a genre of separators and blanks gives no row', () {
    final b = _build(_ok(const TagFields(title: 'T', genres: [' ; ;'])));
    expect(b.names.lists[TrackNameTable.genres], isEmpty);
    expect(_v(b.row.genre), isNull);
  });

  test('a genre of an invisible character gives no row', () {
    final b = _build(_ok(const TagFields(title: 'T', genres: ['\u200b'])));
    expect(b.names.lists[TrackNameTable.genres], isEmpty);
    expect(_v(b.row.genre), isNull);
  });

  test('an artist of an invisible character never aborts the row', () {
    final b = _build(
      _ok(const TagFields(title: 'T', artists: ['\u200b'], album: 'X')),
    );
    expect(b.names.lists[TrackNameTable.artists], isEmpty);
  });

  test('an invisible-only title falls back to the file name', () {
    final b = _build(_ok(const TagFields(title: '\u200b')));
    expect(_v(b.row.title), isNot('\u200b'));
    expect(_v(b.row.title), isNotEmpty);
  });

  test('an invisible-only album artist behaves like no tag', () {
    final b = _build(
      _ok(
        const TagFields(
          title: 'T',
          artists: ['Foo'],
          album: 'X',
          albumArtists: ['\u200b'],
        ),
      ),
    );
    expect(_v(b.row.albumArtist), isNull);
  });

  test('no composer and no genre give no rows and null columns', () {
    final b = _build(_ok(const TagFields(title: 'T')));
    expect(b.names.lists[TrackNameTable.composers], isEmpty);
    expect(b.names.lists[TrackNameTable.genres], isEmpty);
    expect(_v(b.row.composer), isNull);
    expect(_v(b.row.composerSearch), isNull);
  });

  group('release tags', () {
    test('writes compilation, normalized release_type, and mb_album_id', () {
      final b = _build(
        _ok(
          const TagFields(
            title: 'T',
            compilation: true,
            releaseTypes: ['album/compilation'],
            mbAlbumId: ' 12345678-1234-1234-1234-1234567890ab ',
          ),
        ),
      );
      expect(_v(b.row.compilation), isTrue);
      expect(_v(b.row.releaseType), 'compilation');
      expect(_v(b.row.mbAlbumId), '12345678-1234-1234-1234-1234567890ab');
    });

    test('empty or blank release tags write explicit NULL', () {
      final b = _build(
        _ok(
          const TagFields(
            title: 'T',
            compilation: false,
            releaseTypes: [''],
            mbAlbumId: '   ',
          ),
        ),
      );
      expect(b.row.compilation.present, isTrue);
      expect(_v(b.row.compilation), isFalse);
      expect(b.row.releaseType.present, isTrue);
      expect(_v(b.row.releaseType), isNull);
      expect(b.row.mbAlbumId.present, isTrue);
      expect(_v(b.row.mbAlbumId), isNull);
    });
  });

  group('ReplayGain and scan versions', () {
    test('writes ReplayGain values and tag kinds into extra_tags', () {
      final b = _build(
        _ok(
          const TagFields(
            title: 'T',
            rgTrackGain: -7.21,
            rgTrackKind: ReplayGainKind.rg,
            rgTrackPeak: 0.988542,
            rgAlbumGain: -9.38,
            rgAlbumKind: ReplayGainKind.r128,
          ),
        ),
      );
      expect(b.details, isNotNull);
      final decoded = decodeExtraTags(b.details!.extraTags.value);
      expect(decoded.rgTrackGain, -7.21);
      expect(decoded.rgTrackKind, ReplayGainKind.rg);
      expect(decoded.rgTrackPeak, 0.988542);
      expect(decoded.rgAlbumGain, -9.38);
      expect(decoded.rgAlbumKind, ReplayGainKind.r128);
      expect(decoded.rgAlbumPeak, isNull);
    });

    test('local uses tagsPassVersion 6 while cloud callers can pass cloudTagsVersion 6', () {
      expect(tagsPassVersion, 6);
      expect(cloudTagsVersion, 6);
      final local = _build(_ok(const TagFields(title: 'Local')));
      expect(_v(local.row.tagsVersion), 6);

      final cloud = buildSnapshotRow(
        sourceId: 9,
        sourceUid: 'cloud-9',
        locator: 'song.flac',
        relPath: 'song.flac',
        mtimeMs: 1,
        sizeBytes: 2,
        revision: '1:2',
        read: _ok(const TagFields(title: 'Cloud')),
        now: 9000,
        tagsVersion: cloudTagsVersion,
      );
      expect(_v(cloud.row.tagsVersion), 6);

      // A local row scanned under v5 is scheduled for re-read under v6.
      final diff = diffScan(
        const SourceListing(reachable: true, files: [_file]),
        [
          StoredTrackRow(
            id: 1,
            locator: _file.locator,
            status: TrackStatus.present,
            mtimeMs: _file.mtimeMs,
            sizeBytes: _file.sizeBytes,
            revision: revisionOf(_file.mtimeMs, _file.sizeBytes),
            tagsVersion: 5,
            keysVersion: libraryKeysVersion,
          ),
        ],
        tagsVersion: tagsPassVersion,
        keysVersion: libraryKeysVersion,
      );
      expect(diff.toRead, hasLength(1));
      expect(diff.toRead.single.file.locator, _file.locator);
    });
  });

  group('buildTrackRow with applied TrackEdits', () {
    test('editing artist splits by read rules and updates albumKey, songKey, search, and names', () {
      const source = TagFields(
        title: 'Sunset',
        artists: ['Old Artist'],
        album: 'Horizon',
      );
      final customRules = LibraryReadRules(
        separators: const [';', '&'],
        keepWhole: const [],
      );
      final before = _build(_ok(source), readRules: customRules);
      final merged = applyTrackEdits(
        source,
        TrackEdits({TrackEditField.artist: 'Alice & Bob'}),
      );
      final after = buildTrackRow(
        folder: _folder,
        file: _file,
        read: _ok(source),
        now: 9000,
        readRules: customRules,
        overrideFields: merged,
      );

      expect(
        after.names.lists[TrackNameTable.artists]!.map((n) => n.name).toList(),
        ['Alice', 'Bob'],
      );
      expect(_v(after.row.artist), 'Alice & Bob');
      expect(_v(after.row.artistSearch), searchForm('Alice Bob'));
      expect(_v(after.row.songKey), isNot(_v(before.row.songKey)));
      expect(
        _v(after.row.songKey),
        songKey(title: 'Sunset', artists: const ['Alice', 'Bob']),
      );
      expect(
        _v(after.row.albumArtistKey),
        isNot(_v(before.row.albumArtistKey)),
      );
      expect(_v(after.row.albumBaseArtistKey), _v(after.row.albumArtistKey));
      expect(
        after.names.lists[TrackNameTable.albumArtists]!
            .map((n) => n.name)
            .toList(),
        ['Alice'],
      );
    });

    test('editing title derives title_sort from the new title even when source had titleSort', () {
      const source = TagFields(
        title: 'The Beginning',
        titleSort: 'Beginning, The',
      );
      final merged = applyTrackEdits(
        source,
        TrackEdits({TrackEditField.title: 'Zebra Song'}),
      );
      final built = buildTrackRow(
        folder: _folder,
        file: _file,
        read: _ok(source),
        now: 9000,
        overrideFields: merged,
      );
      expect(_v(built.row.title), 'Zebra Song');
      expect(_v(built.row.titleSort), sortForm('Zebra Song'));
      expect(_v(built.row.titleSearch), searchForm('Zebra Song'));
    });

    test('editing comment only preserves exact Vorbis multi-value artists and titleSort', () {
      const source = TagFields(
        title: 'The Song',
        titleSort: 'Song, The',
        artists: ['Simon & Garfunkel', 'Guest'],
        comment: 'Old note',
      );
      final rules = LibraryReadRules(
        separators: const [';'],
        keepWhole: const [],
      );
      final merged = applyTrackEdits(
        source,
        TrackEdits({TrackEditField.comment: 'My note'}),
      );
      final built = buildTrackRow(
        folder: _folder,
        file: _file,
        read: _ok(source),
        now: 9000,
        readRules: rules,
        overrideFields: merged,
      );
      expect(
        built.names.lists[TrackNameTable.artists]!.map((n) => n.name).toList(),
        ['Simon & Garfunkel', 'Guest'],
      );
      expect(_v(built.row.titleSort), sortForm('Song, The'));
      expect(_v(built.details!.comment), 'My note');
    });

    test('editing language marks language_detected as 0 and editing releaseDate updates year', () {
      const source = TagFields(
        title: 'Track',
        detectedLanguage: 'ja',
        year: 2010,
        releaseDate: '2010-01-01',
      );
      final merged = applyTrackEdits(
        source,
        TrackEdits({
          TrackEditField.language: 'vi',
          TrackEditField.releaseDate: '2024-09-12',
        }),
      );
      final built = buildTrackRow(
        folder: _folder,
        file: _file,
        read: _ok(source),
        now: 9000,
        overrideFields: merged,
      );
      expect(_v(built.row.language), languageKey('vi'));
      expect(_v(built.row.languageDetected), 0);
      expect(_v(built.row.year), 2024);
      final extra = decodeExtraTags(_v(built.details!.extraTags));
      expect(extra.releaseDate, '2024-09-12');
    });
  });
}
