import 'package:drift/drift.dart' show TableUpdate, Value, Variable;
import 'package:logging/logging.dart';

import '../../../../database/database.dart' hide TrackEdits;
import '../../../../foundation/async/cancel_token.dart';
import '../../../../storage/data/subsonic/subsonic_client.dart';
import '../../../../storage/data/subsonic/subsonic_mapping.dart';
import '../../../../storage/domain/cloud/source_error.dart';
import '../../../domain/scan/read_rules.dart';
import '../../../domain/scan/tag_read.dart';
import '../../../domain/tags/extra_tags.dart'
    show mergeExtraTags, replayGainEquals, updateExtraTagsReplayGain;
import '../../../domain/tags/track_edits.dart' show TrackSource;
import '../../edits/track_edits_store.dart';
import '../../scan/track_row_builder.dart';
import 'subsonic_cover_import.dart';
import 'subsonic_row_builder.dart';

TagFields _songTagFields(SubsonicSong song) => subsonicTagFields(
  title: song.title,
  artists: song.artists,
  album: song.album,
  albumArtists: song.albumArtists,
  genres: song.genres,
  composers: song.composers,
  year: song.year,
  trackNo: song.trackNo,
  discNo: song.discNo,
  durationMs: song.durationMs,
  bitrate: song.bitrate,
  codec: song.codec,
  rgTrackGain: song.rgTrackGain,
  rgTrackPeak: song.rgTrackPeak,
  rgAlbumGain: song.rgAlbumGain,
  rgAlbumPeak: song.rgAlbumPeak,
);

/// Builds a `tracks` snapshot row from a [SubsonicSong] via
/// [buildSubsonicTrackRow], keeping server paths out of `rel_path`.
BuiltTrack buildSubsonicRow(
  SubsonicSong song, {
  required int sourceId,
  required String sourceUid,
  required int now,
  LibraryReadRules? readRules,
  TagFields? overrideFields,
}) => buildSubsonicTrackRow(
  sourceId: sourceId,
  sourceUid: sourceUid,
  locator: song.locator,
  sizeBytes: song.size,
  revision: song.revision,
  now: now,
  readRules: readRules,
  overrideFields: overrideFields,
  title: song.title,
  artists: song.artists,
  album: song.album,
  albumArtists: song.albumArtists,
  genres: song.genres,
  composers: song.composers,
  year: song.year,
  trackNo: song.trackNo,
  discNo: song.discNo,
  durationMs: song.durationMs,
  bitrate: song.bitrate,
  codec: song.codec,
  rgTrackGain: song.rgTrackGain,
  rgTrackPeak: song.rgTrackPeak,
  rgAlbumGain: song.rgAlbumGain,
  rgAlbumPeak: song.rgAlbumPeak,
);

typedef _Target = ({
  int sourceId,
  String sourceUid,
  String trackUid,
  String locator,
  String? revision,
  String? error,
  String? coverRef,
  String? coverKey,
  String? albumBaseTitleKey,
  String? extraTags,
});

/// Explicit playback/detail refresh only. The first caller owns cancellation.
final class SubsonicSongRefresh {
  SubsonicSongRefresh(
    this.db, {
    required this.clientFor,
    required this.reportAuthFailed,
    required this.covers,
    this.readRules,
    this.runLibraryPasses,
  });
  final AppDatabase db;

  /// Return the current account client, or null for a disabled or signed-out source.
  final SubsonicClient? Function(String uid) clientFor;
  final Future<void> Function(String uid) reportAuthFailed;
  final SubsonicCoverImport covers;
  final LibraryReadRules Function()? readRules;
  final Future<void> Function(Set<String> baseTitleKeys)? runLibraryPasses;
  final _pending = <int, Future<void>>{};

  Future<void> refresh(int trackId, {CancelToken? cancel}) =>
      _pending.putIfAbsent(
        trackId,
        () => _refresh(trackId, cancel ?? CancelToken()).whenComplete(() {
          _pending.remove(trackId);
        }),
      );

  Future<_Target?> _target(int id) async {
    final row = await db
        .customSelect(
          '''
 SELECT t.source_id,s.uid AS source_uid,t.uid AS track_uid,t.locator,t.revision,t.scan_error,t.cover_key,t.album_base_title_key,d.cover_src,d.extra_tags
 FROM tracks t JOIN sources s ON s.id=t.source_id
 LEFT JOIN track_details d ON d.track_id=t.id
 WHERE t.id=? AND s.kind='subsonic' AND s.deleted_at IS NULL
 ''',
          variables: [Variable(id)],
        )
        .getSingleOrNull();
    if (row == null) return null;
    return (
      sourceId: row.read<int>('source_id'),
      sourceUid: row.read<String>('source_uid'),
      trackUid: row.read<String>('track_uid'),
      locator: row.read<String>('locator'),
      revision: row.readNullable<String>('revision'),
      error: row.readNullable<String>('scan_error'),
      coverRef: row.readNullable<String>('cover_src'),
      coverKey: row.readNullable<String>('cover_key'),
      albumBaseTitleKey: row.readNullable<String>('album_base_title_key'),
      extraTags: row.readNullable<String>('extra_tags'),
    );
  }

  bool _sameTrackVersion(_Target a, _Target b) =>
      a.sourceId == b.sourceId &&
      a.sourceUid == b.sourceUid &&
      a.trackUid == b.trackUid &&
      a.locator == b.locator &&
      a.revision == b.revision &&
      a.error == b.error &&
      a.albumBaseTitleKey == b.albumBaseTitleKey;

  Future<void> _refresh(int id, CancelToken cancel) async {
    final old = await _target(id);
    if (old == null || cancel.isCancelled) return;
    final client = clientFor(old.sourceUid);
    if (client == null) return;
    bool current() =>
        !cancel.isCancelled && identical(clientFor(old.sourceUid), client);
    late SubsonicSong song;
    try {
      song = SubsonicSong.fromJson(
        await client.getSong(old.locator, cancel),
        detail: true,
      );
    } on SourceError catch (e) {
      if (!current()) return;
      if (e.kind == SourceErrorKind.authFailed) {
        await reportAuthFailed(old.sourceUid);
      } else if (e.kind == SourceErrorKind.notFound &&
          e.statusCode == 70 &&
          old.error != 'cloud_gone') {
        await db.transaction(() async {
          final latest = await _target(id);
          if (latest != null && _sameTrackVersion(latest, old) && current()) {
            await (db.update(db.tracks)..where((t) => t.id.equals(id))).write(
              const TracksCompanion(scanError: Value('cloud_gone')),
            );
          }
        });
      }
      return;
    } on Exception {
      Logger('Subsonic').fine('getSong failed');
      return;
    }
    if (!current()) return;
    final ref = song.coverRef?.trim();
    final hasCoverRef = ref != null && ref.isNotEmpty;
    final nextCoverRef = hasCoverRef ? ref : null;
    if (song.revision == old.revision && old.error == null) {
      final needsCover = await db.transaction(() async {
        final latest = await _target(id);
        if (latest == null || !_sameTrackVersion(latest, old) || !current()) {
          return false;
        }
        final storedEdit = (await readTrackEditsByUids(db, [
          latest.trackUid,
        ]))[latest.trackUid];
        if (storedEdit is UsableTrackEdit) {
          final incomingSource = TrackSource.fromTagFields(
            _songTagFields(song),
          );
          if (storedEdit.source != incomingSource) {
            await updateTrackEditSource(
              db,
              trackUid: latest.trackUid,
              source: incomingSource,
              now: DateTime.now().millisecondsSinceEpoch,
            );
          }
        }
        final coverChanged = hasCoverRef && latest.coverRef != nextCoverRef;
        final rgChanged = !replayGainEquals(
          latest.extraTags,
          rgTrackGain: song.rgTrackGain,
          rgTrackPeak: song.rgTrackPeak,
          rgAlbumGain: song.rgAlbumGain,
          rgAlbumPeak: song.rgAlbumPeak,
        );
        final nextExtraTags = rgChanged
            ? updateExtraTagsReplayGain(
                latest.extraTags,
                rgTrackGain: song.rgTrackGain,
                rgTrackPeak: song.rgTrackPeak,
                rgAlbumGain: song.rgAlbumGain,
                rgAlbumPeak: song.rgAlbumPeak,
              )
            : latest.extraTags;
        final writeExtra = rgChanged && nextExtraTags != latest.extraTags;
        if (coverChanged || writeExtra) {
          await upsertTrackDetails(
            db,
            TrackDetailsCompanion(
              trackId: Value(id),
              coverSrc: coverChanged
                  ? Value(nextCoverRef)
                  : const Value.absent(),
              extraTags: writeExtra
                  ? Value(nextExtraTags)
                  : const Value.absent(),
            ),
          );
        }
        if (coverChanged && latest.coverKey != null) {
          await (db.update(db.tracks)..where((t) => t.id.equals(id))).write(
            const TracksCompanion(
              coverKey: Value(null),
              coverScanVersion: Value(0),
              coverError: Value(null),
            ),
          );
        }
        return hasCoverRef && (coverChanged || latest.coverKey == null);
      });
      if (needsCover && current()) {
        await covers.load(old.sourceId, ref!, client, cancel);
      }
      return;
    }
    final affectedAlbums = <String>{?old.albumBaseTitleKey};
    var needsCoverLoad = false;
    final written = await db.transaction(() async {
      final latest = await _target(id);
      if (latest == null || !_sameTrackVersion(latest, old) || !current()) {
        return false;
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      final coverChanged = latest.coverRef != nextCoverRef;
      final storedEdit = (await readTrackEditsByUids(db, [
        latest.trackUid,
      ]))[latest.trackUid];
      final merged = await mergeTrackEditInTx(
        db,
        storedEdit: storedEdit,
        read: TagRead(path: '', fields: _songTagFields(song)),
        now: now,
      );
      final built = buildSubsonicRow(
        song,
        sourceId: latest.sourceId,
        sourceUid: latest.sourceUid,
        now: now,
        readRules: readRules?.call(),
        overrideFields: merged.overrideFields,
      );
      if (built.row.albumBaseTitleKey.value case final nextKey?) {
        affectedAlbums.add(nextKey);
      }
      final row = built.row.copyWith(
        coverKey: coverChanged ? const Value(null) : const Value.absent(),
        coverScanVersion: coverChanged ? const Value(0) : const Value.absent(),
        coverError: coverChanged ? const Value(null) : const Value.absent(),
      );
      await upsertTrackSnapshot(
        db,
        db.tracks,
        row,
        statusPolicy: SnapshotStatusPolicy.remoteRef,
      );
      await writeTrackNames(db, id, built.names, fresh: false);
      if (merged.applied) {
        final effective = merged.overrideFields!;
        final nextExtraTags = mergeExtraTags(
          latest.extraTags,
          releaseDate: effective.releaseDate,
          description: effective.description,
          rgTrackGain: effective.rgTrackGain,
          rgTrackKind: effective.rgTrackKind,
          rgTrackPeak: effective.rgTrackPeak,
          rgAlbumGain: effective.rgAlbumGain,
          rgAlbumKind: effective.rgAlbumKind,
          rgAlbumPeak: effective.rgAlbumPeak,
        );
        await upsertTrackDetails(
          db,
          TrackDetailsCompanion(
            trackId: Value(id),
            comment: Value(effective.comment),
            coverSrc: coverChanged ? Value(nextCoverRef) : const Value.absent(),
            extraTags: Value(nextExtraTags),
          ),
        );
      } else {
        final rgChanged = !replayGainEquals(
          latest.extraTags,
          rgTrackGain: song.rgTrackGain,
          rgTrackPeak: song.rgTrackPeak,
          rgAlbumGain: song.rgAlbumGain,
          rgAlbumPeak: song.rgAlbumPeak,
        );
        final nextExtraTags = rgChanged
            ? updateExtraTagsReplayGain(
                latest.extraTags,
                rgTrackGain: song.rgTrackGain,
                rgTrackPeak: song.rgTrackPeak,
                rgAlbumGain: song.rgAlbumGain,
                rgAlbumPeak: song.rgAlbumPeak,
              )
            : latest.extraTags;
        final extraTagsChanged = rgChanged && latest.extraTags != nextExtraTags;
        if (coverChanged || extraTagsChanged) {
          await upsertTrackDetails(
            db,
            TrackDetailsCompanion(
              trackId: Value(id),
              coverSrc: coverChanged
                  ? Value(nextCoverRef)
                  : const Value.absent(),
              extraTags: extraTagsChanged
                  ? Value(nextExtraTags)
                  : const Value.absent(),
            ),
          );
        }
      }
      needsCoverLoad = hasCoverRef && (coverChanged || latest.coverKey == null);
      return true;
    });
    if (written) {
      db.notifyUpdates({
        for (final t in TrackNameTable.values) TableUpdate(t.table),
      });
      final run = runLibraryPasses;
      if (run != null && affectedAlbums.isNotEmpty && current()) {
        try {
          await run(affectedAlbums);
        } on Exception catch (e) {
          Logger('Subsonic')
              .fine('album grouping after refresh failed (${e.runtimeType})');
        }
      }
    }
    if (written && needsCoverLoad && current()) {
      await covers.load(old.sourceId, ref!, client, cancel);
    }
  }
}
