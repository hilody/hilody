import 'package:drift/drift.dart' show Value, Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/library/data/cloud/browse/browse_track_writer.dart';
import 'package:hilody/src/library/data/cloud/subsonic/subsonic_row_builder.dart';
import 'package:hilody/src/library/data/cloud/subsonic/subsonic_song_refresh.dart';
import 'package:hilody/src/library/domain/cloud/cloud_versions.dart';
import 'package:hilody/src/library/domain/tags/extra_tags.dart';
import 'package:hilody/src/storage/data/subsonic/subsonic_mapping.dart';
import 'package:hilody/src/storage/domain/cloud/browse/cloud_cards.dart';

import '../../../database/support/test_db.dart';

void main() {
  test(
    'buildSubsonicTrackRow stores ReplayGain with rg kind and cloudTagsVersion',
    () {
      final built = buildSubsonicTrackRow(
        sourceId: 3,
        sourceUid: 'sub-1',
        locator: 'tr-1',
        sizeBytes: 100,
        revision: 'rev-1',
        now: 1000,
        title: 'Blinding Lights',
        rgTrackGain: -7.21,
        rgTrackPeak: 0.988542,
        rgAlbumGain: -6.83,
        rgAlbumPeak: 0.991234,
      );
      expect(built.row.tagsVersion.value, cloudTagsVersion);
      expect(built.details, isNotNull);
      final decoded = decodeExtraTags(built.details!.extraTags.value);
      expect(decoded.rgTrackGain, -7.21);
      expect(decoded.rgTrackKind, ReplayGainKind.rg);
      expect(decoded.rgTrackPeak, 0.988542);
      expect(decoded.rgAlbumGain, -6.83);
      expect(decoded.rgAlbumKind, ReplayGainKind.rg);
      expect(decoded.rgAlbumPeak, 0.991234);
    },
  );

  test(
    'buildSubsonicRow forwards parsed SubsonicSong ReplayGain into extra_tags',
    () {
      final song = SubsonicSong.fromJson({
        'id': 'tr-2',
        'title': 'Track Only',
        'replayGain': {'trackGain': 0.0, 'trackPeak': 0.9},
      }, detail: true);
      final built = buildSubsonicRow(
        song,
        sourceId: 3,
        sourceUid: 'sub-1',
        now: 1000,
      );
      final decoded = decodeExtraTags(built.details!.extraTags.value);
      expect(decoded.rgTrackGain, 0.0);
      expect(decoded.rgTrackKind, ReplayGainKind.rg);
      expect(decoded.rgTrackPeak, 0.9);
      expect(decoded.rgAlbumGain, isNull);
      expect(decoded.rgAlbumKind, isNull);
    },
  );

  test('BrowseTrackWriter persists ReplayGain on Subsonic insert and backfills existing rows', () async {
    final db = openTestDb();
    addTearDown(db.close);
    final sourceId = await addSource(
      db,
      uid: 'sub-uid',
      kind: SourceKind.subsonic,
      name: 'Navidrome',
    );
    await addMount(db, sourceId, root: 'https://navidrome.example');
    final writer = BrowseTrackWriter(db);

    Future<ExtraTags> readExtra(int trackId) async {
      final row = await db
          .customSelect(
            'SELECT extra_tags FROM track_details WHERE track_id = ?',
            variables: [Variable<int>(trackId)],
          )
          .getSingleOrNull();
      return decodeExtraTags(row?.readNullable<String>('extra_tags'));
    }

    // Fresh insert writes ReplayGain into track_details.extra_tags.
    final inserted = await writer.ensureTrack('sub-uid', [
      const CloudSongItem(
        accountUid: 'sub-uid',
        locator: 'tr-new',
        relPath: '',
        revision: 'rev-new',
        serverTags: CloudSongTags(
          title: 'Fresh',
          coverRef: 'cov-1',
          rgTrackGain: -7.21,
          rgAlbumGain: -6.83,
        ),
      ),
    ]);
    final freshExtra = await readExtra(inserted.single.value);
    expect(freshExtra.rgTrackGain, -7.21);
    expect(freshExtra.rgTrackKind, ReplayGainKind.rg);
    expect(freshExtra.rgAlbumGain, -6.83);
    expect(freshExtra.rgAlbumKind, ReplayGainKind.rg);

    // Pre-existing row without extra_tags gets backfilled on next browse with
    // matching revision.
    final oldId = await addTrack(
      db,
      sourceId,
      locator: 'tr-old',
      status: TrackStatus.remote,
    );
    await (db.update(db.tracks)..where((t) => t.id.equals(oldId))).write(
      const TracksCompanion(revision: Value('rev-old')),
    );
    await db
        .into(db.trackDetails)
        .insert(
          TrackDetailsCompanion.insert(
            trackId: Value(oldId),
            coverSrc: const Value('cov-old'),
          ),
        );
    await writer.ensureTrack('sub-uid', [
      const CloudSongItem(
        accountUid: 'sub-uid',
        locator: 'tr-old',
        relPath: '',
        revision: 'rev-old',
        serverTags: CloudSongTags(
          title: 'Old',
          coverRef: 'cov-old',
          rgTrackGain: -4.5,
        ),
      ),
    ]);
    final backfilled = await readExtra(oldId);
    expect(backfilled.rgTrackGain, -4.5);
    expect(backfilled.rgTrackKind, ReplayGainKind.rg);
    // Existing cover_src is preserved alongside the backfilled extra_tags.
    final coverRow = await db
        .customSelect(
          'SELECT cover_src FROM track_details WHERE track_id = ?',
          variables: [Variable<int>(oldId)],
        )
        .getSingle();
    expect(coverRow.readNullable<String>('cover_src'), 'cov-old');
  });
}
