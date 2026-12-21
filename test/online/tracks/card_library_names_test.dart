import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/data/scan/title_language.dart';
import 'package:logging/logging.dart';
import 'package:hilody/src/library/data/scan/track_row_builder.dart';
import 'package:hilody/src/library/domain/scan/album_grouping.dart';
import 'package:hilody/src/library/domain/scan/read_rules.dart';
import 'package:hilody/src/library/domain/scan/scan_versions.dart';
import 'package:hilody/src/library/domain/scan/tag_read.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/online/data/tracks/card_library_names.dart';
import 'package:hilody/src/online/data/tracks/card_track_row.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';

import 'tracks_test_support.dart';

void main() {
  test('Bellyache uses the local album key without an album artist tag', () {
    const fields = TagFields(
      title: 'Bellyache',
      artists: ['Billie Eilish'],
      album: 'dont smile at me',
    );
    final local = buildSnapshotRow(
      sourceId: 1,
      sourceUid: 'local',
      locator: 'song',
      relPath: 'song',
      mtimeMs: 1,
      sizeBytes: 2,
      revision: '1',
      read: const TagRead(path: 'song', fields: fields),
      now: 1,
      tagsVersion: tagsPassVersion,
    ).row;
    final result = cardLibraryNames(
      track(
        'b',
        title: 'Bellyache',
        artist: 'Billie Eilish',
        album: const CardRef(name: 'dont smile at me'),
      ),
    );
    expect(result.albumKey!.artistKey, local.albumArtistKey.value);
    expect(result.albumKey!.titleKey, local.albumTitleKey.value);
    expect(result.owners.single.name, 'Billie Eilish');
  });
  test('structured credits stay whole and only the first owns the album', () {
    final result = cardLibraryNames(
      track(
        'a',
        artist: 'unstructured',
        artists: const [
          CardRef(name: 'A; B'),
          CardRef(name: 'Solo'),
          CardRef(name: 'SOLO'),
        ],
        album: const CardRef(name: 'Record'),
      ),
    );
    expect(result.names.map((a) => a.name), ['A; B', 'Solo']);
    expect(result.owners.single.name, 'A; B');
    expect(result.albumKey!.artistKey, result.names.first.key);
  });
  test(
    'free-form credit follows custom separators and no album has no owner',
    () {
      final result = cardLibraryNames(
        track('b', artist: 'East ~ West'),
        rules: LibraryReadRules(separators: ['~']).artistSplit,
      );
      expect(result.names.map((a) => a.name), ['East', 'West']);
      expect(result.albumKey, isNull);
      expect(result.owners, isEmpty);
    },
  );
  test(
    'a failed native batch leaves only that range unknown and logs type only',
    () async {
      final logs = <LogRecord>[];
      final sub = Logger.root.onRecord.listen(logs.add);
      addTearDown(sub.cancel);
      final calls = <int>[];
      final detector = RustTitleLanguageDetector(
        batch: ({required titles}) async {
          calls.add(titles.length);
          if (titles.first == '500') throw const FormatException('secret-msg');
          return List.filled(
            titles.length,
            titles.first == '0' ? 'eng' : 'vie',
          );
        },
      );
      final out = await detector.detect(List.generate(1001, (i) => '$i'));
      expect(calls, [500, 500, 1]);
      expect(out, [
        ...List.filled(500, 'eng'),
        ...List.filled(500, null),
        'vie',
      ]);
      expect(
        logs.any(
          (r) =>
              r.message.contains('FormatException') &&
              !r.message.contains('secret-msg'),
        ),
        isTrue,
      );
    },
  );
  test('RustTitleLanguageDetector rethrows programming errors', () async {
    final detector = RustTitleLanguageDetector(
      batch: ({required titles}) async => throw StateError('bug'),
    );
    await expectLater(detector.detect(['Hello']), throwsStateError);
  });
  test('cardTrackRow writes base keys and applies AlbumGrouping switches', () {
    final card = track(
      'g',
      artist: 'Billie Eilish',
      album: const CardRef(name: 'Record'),
    );
    final merged = cardTrackRow(
      card,
      sourceId: 1,
      sourceUid: 'plugin:x',
      coverUrl: null,
      webUrl: const Value.absent(),
      now: 1,
      grouping: const AlbumGrouping(byAlbumArtist: false, byYear: true),
    );
    expect(merged.albumBaseArtistKey.value, 'billie eilish');
    expect(merged.albumBaseTitleKey.value, 'record');
    expect(merged.albumArtistKey.value, '');
    expect(
      merged.albumTitleKey.value,
      albumTitleKeyWith(baseTitleKey: 'record', byYear: true),
    );

    final noAlbum = cardAlbumColumns(
      null,
      null,
      grouping: const AlbumGrouping(byAlbumArtist: false, byYear: true),
    );
    expect(noAlbum.album.present, isFalse);
    expect(noAlbum.albumTitleKey.present, isFalse);
    expect(noAlbum.albumBaseTitleKey.present, isFalse);
  });
}
