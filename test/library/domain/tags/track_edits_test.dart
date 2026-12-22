import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/library/domain/scan/tag_read.dart';
import 'package:hilody/src/library/domain/tags/extra_tags.dart';
import 'package:hilody/src/library/domain/tags/track_edits.dart';

void main() {
  group('TrackEdits codec', () {
    test('rejects corrupt descriptions beyond the absolute cap but reads old edits', () {
      String raw(int count) => jsonEncode({'v': 1, 'description': 'x' * count});
      expect(decodeTrackEdits(raw(4060)), isA<TrackEditsDecoded>());
      expect(decodeTrackEdits(raw(4096)), isA<TrackEditsUnusable>());
      expect(
        encodeExtraTags(description: 'x' * 4096, editedDescription: true),
        isNull,
      );
    });

    test('description budget counts retained dates and online refs', () {
      final existing = jsonEncode({'v': 1, 'releaseDate': '2025-01-01'});
      final edits = TrackEdits({TrackEditField.description: 'x' * 3500});
      const rejected = Err<String, TrackEditsEncodeError>(
        TrackEditsEncodeError.descriptionTooLong,
      );
      expect(encodeTrackEdits(edits, existingExtraTags: existing), rejected);
      expect(
        encodeTrackEdits(
          TrackEdits({...edits.fields, TrackEditField.releaseDate: null}),
          existingExtraTags: existing,
        ),
        isA<Ok<String, TrackEditsEncodeError>>(),
      );
      final refs = jsonEncode({
        'v': 1,
        'online': {
          'album': {'id': '1', 'name': 'Album'},
        },
      });
      expect(encodeTrackEdits(edits, existingExtraTags: refs), rejected);
    });

    test('description budget reserves future ReplayGain and release date', () {
      expect(
        encodeTrackEdits(TrackEdits({TrackEditField.description: 'a' * 4060})),
        const Err<String, TrackEditsEncodeError>(
          TrackEditsEncodeError.descriptionTooLong,
        ),
      );
      final description = '原' * 1170;
      expect(
        encodeTrackEdits(TrackEdits({TrackEditField.description: description})),
        isA<Ok<String, TrackEditsEncodeError>>(),
      );
      final blob = mergeExtraTags(
        null,
        description: description,
        releaseDate: '2025-01-01',
        rgTrackGain: -5.5,
        rgAlbumGain: -4.5,
        rgTrackPeak: 0.95,
        rgAlbumPeak: 0.97,
      );
      expect(decodeExtraTags(blob).description, description);
      expect(utf8.encode(blob!).length, lessThanOrEqualTo(extraTagsMaxBytes));
    });

    test('round-trips edited fields including explicit null clears', () {
      final edits = TrackEdits({
        TrackEditField.title: 'New Title',
        TrackEditField.artist: 'Alice; Bob',
        TrackEditField.album: null,
        TrackEditField.releaseDate: '2024-05-10',
        TrackEditField.trackNo: '3',
        TrackEditField.language: 'vi',
        TrackEditField.comment: 'Note',
        TrackEditField.description: 'Desc',
      });
      final encoded = encodeTrackEdits(edits);
      expect(encoded, isA<Ok<String, TrackEditsEncodeError>>());
      final raw = (encoded as Ok<String, TrackEditsEncodeError>).value;

      final decoded = decodeTrackEdits(raw);
      expect(decoded, isA<TrackEditsDecoded>());
      final out = (decoded as TrackEditsDecoded).edits;
      expect(out, edits);
      expect(out.contains(TrackEditField.album), isTrue);
      expect(out[TrackEditField.album], isNull);
      expect(out.contains(TrackEditField.genre), isFalse);
    });

    test('ignores unknown keys in the same version', () {
      final raw = jsonEncode({
        'v': trackEditsCodecVersion,
        'title': 'Kept',
        'futureField': 'ignored',
        'anotherUnknown': 123,
      });
      final decoded = decodeTrackEdits(raw);
      expect(decoded, isA<TrackEditsDecoded>());
      expect(
        (decoded as TrackEditsDecoded).edits,
        TrackEdits({TrackEditField.title: 'Kept'}),
      );
    });

    test('rejects corrupt JSON, wrong version, non-object, wrong types, and oversize', () {
      expect(decodeTrackEdits('{broken'), isA<TrackEditsUnusable>());
      expect(decodeTrackEdits('[]'), isA<TrackEditsUnusable>());
      expect(decodeTrackEdits('{}'), isA<TrackEditsUnusable>());
      expect(decodeTrackEdits('{"v": 99}'), isA<TrackEditsUnusable>());
      expect(
        decodeTrackEdits('{"v": 1, "title": 42}'),
        isA<TrackEditsUnusable>(),
      );
      final oversized = jsonEncode({
        'v': 1,
        'comment': 'x' * (maxTrackEditsJsonBytes + 10),
      });
      expect(decodeTrackEdits(oversized), isA<TrackEditsUnusable>());
    });

    test('refuses edits exceeding 16 KiB or description overflowing extra_tags budget', () {
      final hugeComment = TrackEdits({
        TrackEditField.comment: 'a' * (maxTrackEditsJsonBytes + 100),
      });
      expect(
        encodeTrackEdits(hugeComment),
        const Err<String, TrackEditsEncodeError>(
          TrackEditsEncodeError.tooLarge,
        ),
      );

      // Existing extra_tags keys consume part of the 4 KiB budget.
      final existing = jsonEncode({
        'v': extraTagsVersion,
        'online': {'artistIds': List.filled(40, 'artist-id-1234567890')},
        'rgTrackGain': -6.25,
        'rgTrackKind': 'rg',
      });
      final remainingApprox = extraTagsMaxBytes - utf8.encode(existing).length;
      final tooLongDesc = TrackEdits({
        TrackEditField.description: 'd' * (remainingApprox + 20),
      });
      expect(
        encodeTrackEdits(tooLongDesc, existingExtraTags: existing),
        const Err<String, TrackEditsEncodeError>(
          TrackEditsEncodeError.descriptionTooLong,
        ),
      );

      final fitsDesc = TrackEdits({TrackEditField.description: 'd' * 100});
      expect(
        encodeTrackEdits(fitsDesc, existingExtraTags: existing),
        isA<Ok<String, TrackEditsEncodeError>>(),
      );
    });
  });

  group('album id override codec', () {
    TrackEdits decoded(String raw) =>
        (decodeTrackEdits(raw) as TrackEditsDecoded).edits;

    test('keeps no override apart from no id', () {
      for (final id in [null, '', 'm1']) {
        final edits = TrackEdits(const {}, albumId: id);
        final raw = (encodeTrackEdits(
          edits,
        ) as Ok<String, TrackEditsEncodeError>).value;
        expect(decoded(raw).albumId, id);
        expect(decoded(raw), edits);
        expect(edits.isEmpty, id == null);
      }
    });

    test('a blob written before the key has no override', () {
      expect(decoded('{"v":1,"album":"Al"}').albumId, isNull);
    });

    test('a value that is not text makes the blob unusable', () {
      expect(
        decodeTrackEdits('{"v":1,"albumId":3}'),
        isA<TrackEditsUnusable>(),
      );
    });
  });

  group('TrackSource codec', () {
    test('round-trips full raw tag snapshot including multi-value lists and titleFromFilename', () {
      const fields = TagFields(
        title: null,
        artists: ['Artist A', 'Artist B'],
        album: 'Album',
        albumArtists: ['Album Owner 1', 'Album Owner 2'],
        genres: ['Rock', 'Indie'],
        composers: ['Bach', 'Mozart'],
        year: 2021,
        releaseDate: '2021-07-15',
        trackNo: 4,
        trackTotal: 12,
        discNo: 1,
        discTotal: 2,
        titleSort: 'Sort Title',
        artistSort: 'Sort Artist',
        albumSort: 'Sort Album',
        languageTag: 'ja',
        detectedLanguage: 'en',
        comment: 'Original comment',
        description: 'Original desc',
        compilation: true,
        releaseTypes: ['album', 'live'],
        mbAlbumId: '11111111-2222-3333-4444-555555555555',
        rgTrackGain: -7.25,
        rgTrackKind: ReplayGainKind.r128,
        rgTrackPeak: 0.98,
        rgAlbumGain: -6.5,
        rgAlbumKind: ReplayGainKind.rg,
        rgAlbumPeak: 1.0,
      );
      final source = TrackSource.fromTagFields(fields);
      expect(source.titleFromFilename, isTrue);
      expect(source.artists, ['Artist A', 'Artist B']);

      final encoded = encodeTrackSource(source);
      expect(encoded, isA<Ok<String, TrackEditsEncodeError>>());
      final raw = (encoded as Ok<String, TrackEditsEncodeError>).value;

      final decoded = decodeTrackSource(raw);
      expect(decoded, isA<TrackSourceDecoded>());
      final out = (decoded as TrackSourceDecoded).source;
      expect(out, source);
      expect(out.titleFromFilename, isTrue);
      expect(out.toTagFields().artists, ['Artist A', 'Artist B']);
      expect(out.toTagFields().title, isNull);
    });

    test(
      'ignores unknown keys and rejects corrupt or wrong-version source',
      () {
        final validWithExtra = jsonEncode({
          'v': trackEditsCodecVersion,
          'title': 'Song',
          'unknownKey': [1, 2, 3],
        });
        final decoded = decodeTrackSource(validWithExtra);
        expect(decoded, isA<TrackSourceDecoded>());
        expect((decoded as TrackSourceDecoded).source.title, 'Song');
        expect(decoded.source.titleFromFilename, isFalse);

        expect(decodeTrackSource('{bad'), isA<TrackSourceUnusable>());
        expect(decodeTrackSource('{"v": 2}'), isA<TrackSourceUnusable>());
        expect(
          decodeTrackSource('{"v": 1, "artists": "not-a-list"}'),
          isA<TrackSourceUnusable>(),
        );
        expect(
          decodeTrackSource('{"v": 1, "year": "2020"}'),
          isA<TrackSourceUnusable>(),
        );
        final huge = TrackSource(comment: 'c' * (maxTrackEditsJsonBytes + 50));
        expect(
          encodeTrackSource(huge),
          const Err<String, TrackEditsEncodeError>(
            TrackEditsEncodeError.tooLarge,
          ),
        );
      },
    );
  });

  group('applyTrackEdits', () {
    const base = TagFields(
      title: 'Original Title',
      artists: ['Vorbis Artist 1', 'Vorbis Artist 2'],
      album: 'Original Album',
      albumArtists: ['Original AA'],
      genres: ['Rock', 'Pop'],
      composers: ['Composer A'],
      year: 2019,
      releaseDate: '2019-03-04',
      trackNo: 1,
      trackTotal: 10,
      discNo: 1,
      discTotal: 2,
      titleSort: 'Custom Title Sort',
      artistSort: 'Custom Artist Sort',
      albumSort: 'Custom Album Sort',
      languageTag: null,
      detectedLanguage: 'ja',
      comment: 'Old comment',
      description: 'Old desc',
      durationMs: 210000,
      bitrate: 320,
      codec: 'FLAC',
      compilation: false,
      releaseTypes: ['album'],
      mbAlbumId: 'mb-1',
      rgTrackGain: -5.5,
      rgTrackKind: ReplayGainKind.rg,
    );

    test('editing comment only preserves Vorbis lists, sort tags, language, and audio fields', () {
      final merged = applyTrackEdits(
        base,
        TrackEdits({TrackEditField.comment: 'New comment'}),
      );
      expect(merged.comment, 'New comment');
      expect(merged.artists, ['Vorbis Artist 1', 'Vorbis Artist 2']);
      expect(merged.titleSort, 'Custom Title Sort');
      expect(merged.artistSort, 'Custom Artist Sort');
      expect(merged.albumSort, 'Custom Album Sort');
      expect(merged.detectedLanguage, 'ja');
      expect(merged.durationMs, 210000);
      expect(merged.rgTrackGain, -5.5);
    });

    test('editing title, artist, album clears corresponding sort tags', () {
      final merged = applyTrackEdits(
        base,
        TrackEdits({
          TrackEditField.title: 'Renamed',
          TrackEditField.artist: 'Solo',
          TrackEditField.album: 'Fresh Album',
        }),
      );
      expect(merged.title, 'Renamed');
      expect(merged.titleSort, isNull);
      expect(merged.artists, ['Solo']);
      expect(merged.artistSort, isNull);
      expect(merged.album, 'Fresh Album');
      expect(merged.albumSort, isNull);
    });

    test('editing language sets languageTag and clears detectedLanguage; clearing blanks both', () {
      final setLang = applyTrackEdits(
        base,
        TrackEdits({TrackEditField.language: 'vi'}),
      );
      expect(setLang.languageTag, 'vi');
      expect(setLang.detectedLanguage, isNull);

      final cleared = applyTrackEdits(
        base,
        TrackEdits({TrackEditField.language: null}),
      );
      expect(cleared.languageTag, isNull);
      expect(cleared.detectedLanguage, isNull);
    });

    test('editing releaseDate sets both releaseDate and year; clearing clears both', () {
      final updated = applyTrackEdits(
        base,
        TrackEdits({TrackEditField.releaseDate: '2025-11-22'}),
      );
      expect(updated.releaseDate, '2025-11-22');
      expect(updated.year, 2025);

      final cleared = applyTrackEdits(
        base,
        TrackEdits({TrackEditField.releaseDate: null}),
      );
      expect(cleared.releaseDate, isNull);
      expect(cleared.year, isNull);
    });

    test(
      'numeric fields parse positive ints and clear on null or non-positive',
      () {
        final merged = applyTrackEdits(
          base,
          TrackEdits({
            TrackEditField.trackNo: '7',
            TrackEditField.trackTotal: null,
            TrackEditField.discNo: '0',
            TrackEditField.discTotal: '3',
          }),
        );
        expect(merged.trackNo, 7);
        expect(merged.trackTotal, isNull);
        expect(merged.discNo, isNull);
        expect(merged.discTotal, 3);
      },
    );
  });
}
