import 'package:drift/drift.dart' show TableUpdate, Value, Variable;
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:logging/logging.dart';

import '../../../database/database.dart' hide TrackEdits;
import '../../domain/scan/read_rules.dart';
import '../../domain/scan/tag_read.dart';
import '../../domain/tags/extra_tags.dart'
    show mergeExtraTags, replayGainEquals, updateExtraTagsReplayGain;
import '../../domain/tags/track_edits.dart' show TrackSource;
import '../edits/track_edits_store.dart';
import 'cloud_connections.dart';
import 'cloud_cover_ref_import.dart';
import 'cloud_row_builder.dart';

final _log = Logger('library.cloud.song_refresh');

typedef _Target = ({
  int sourceId,
  String sourceUid,
  String trackUid,
  String? composer,
  String locator,
  String? revision,
  String? error,
  String? coverRef,
  String? coverKey,
  String? albumBaseTitleKey,
  String? extraTags,
});

/// Explicit playback/detail refresh only. The first caller owns cancellation.
final class CloudSongRefresh {
  CloudSongRefresh(
    this.db, {
    required this.providerFor,
    required this.traitsOf,
    required this.reportAuthFailed,
    required this.covers,
    this.borrow,
    this.readRules,
    this.runLibraryPasses,
  });
  final AppDatabase db;

  /// Return the current account provider, or null for a disabled or signed-out source.
  final StorageProvider? Function(String uid) providerFor;
  final CloudSourceTraits? Function(String kind) traitsOf;
  final Future<void> Function(String uid) reportAuthFailed;
  final CloudCoverRefImport covers;
  final CloudBorrow? borrow;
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
 SELECT t.composer,t.source_id,s.uid AS source_uid,s.kind,t.uid AS track_uid,t.locator,t.revision,t.scan_error,t.cover_key,t.album_base_title_key,d.cover_src,d.extra_tags
 FROM tracks t JOIN sources s ON s.id=t.source_id
 LEFT JOIN track_details d ON d.track_id=t.id
 WHERE t.id=? AND s.deleted_at IS NULL
 ''',
          variables: [Variable(id)],
        )
        .getSingleOrNull();
    if (row == null) return null;
    if (traitsOf(row.read<String>('kind'))?.refreshesSongs != true) return null;
    return (
      sourceId: row.read<int>('source_id'),
      sourceUid: row.read<String>('source_uid'),
      trackUid: row.read<String>('track_uid'),
      composer: row.readNullable<String>('composer'),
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
    final provider = providerFor(old.sourceUid);
    if (provider == null) return;
    final end = borrow?.call(provider);
    try {
      await _refreshFrom(provider, id, old, cancel);
    } finally {
      end?.call();
    }
  }

  Future<void> _refreshFrom(
    StorageProvider provider,
    int id,
    _Target old,
    CancelToken cancel,
  ) async {
    final SongRefreshProvider songs;
    switch (provider) {
      case final SongRefreshProvider refreshable:
        songs = refreshable;
      case _:
        return;
    }
    bool current() =>
        !cancel.isCancelled && identical(providerFor(old.sourceUid), provider);
    late CloudSongItem song;
    try {
      song = (await songs.fetchSong(
        old.locator,
        cancel: cancel,
      )).fold((v) => v, (e) => throw e);
    } on SourceError catch (e) {
      if (!current()) return;
      if (e.kind == SourceErrorKind.authFailed) {
        await reportAuthFailed(old.sourceUid);
      } else if (e.trackGone && old.error != 'cloud_gone') {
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
      _log.fine('getSong failed');
      return;
    }
    final tags = song.serverTags;
    if (!current() || tags == null) return;
    final fields = cloudItemTagFields(song)!;
    final ref = tags.coverRef?.trim();
    final hasCoverRef = ref != null && ref.isNotEmpty;
    final nextCoverRef = hasCoverRef ? ref : null;
    final affectedAlbums = <String>{?old.albumBaseTitleKey};
    var needsCoverLoad = false;
    final written = await db.transaction(() async {
      final latest = await _target(id);
      if (latest == null || !_sameTrackVersion(latest, old) || !current()) {
        return false;
      }
      final storedEdit = (await readTrackEditsByUids(db, [
        latest.trackUid,
      ]))[latest.trackUid];
      // The server's fallback composer is absent from the fingerprint.
      final unchanged = storedEdit is UsableTrackEdit
          ? storedEdit.source == TrackSource.fromTagFields(fields)
          : latest.composer ==
                (tags.composers.isEmpty ? null : tags.composers.join('; '));
      if (song.revision == latest.revision &&
          latest.error == null &&
          unchanged) {
        final coverChanged = hasCoverRef && latest.coverRef != nextCoverRef;
        final rgChanged = !replayGainEquals(
          latest.extraTags,
          rgTrackGain: tags.rgTrackGain,
          rgTrackPeak: tags.rgTrackPeak,
          rgAlbumGain: tags.rgAlbumGain,
          rgAlbumPeak: tags.rgAlbumPeak,
        );
        final nextExtraTags = rgChanged
            ? updateExtraTagsReplayGain(
                latest.extraTags,
                rgTrackGain: tags.rgTrackGain,
                rgTrackPeak: tags.rgTrackPeak,
                rgAlbumGain: tags.rgAlbumGain,
                rgAlbumPeak: tags.rgAlbumPeak,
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
        needsCoverLoad =
            hasCoverRef && (coverChanged || latest.coverKey == null);
        return false;
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      final coverChanged = latest.coverRef != nextCoverRef;
      final merged = await mergeTrackEditInTx(
        db,
        storedEdit: storedEdit,
        read: TagRead(path: '', fields: fields),
        now: now,
      );
      final built = buildCloudItemRow(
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
          rgTrackGain: tags.rgTrackGain,
          rgTrackPeak: tags.rgTrackPeak,
          rgAlbumGain: tags.rgAlbumGain,
          rgAlbumPeak: tags.rgAlbumPeak,
        );
        final nextExtraTags = rgChanged
            ? updateExtraTagsReplayGain(
                latest.extraTags,
                rgTrackGain: tags.rgTrackGain,
                rgTrackPeak: tags.rgTrackPeak,
                rgAlbumGain: tags.rgAlbumGain,
                rgAlbumPeak: tags.rgAlbumPeak,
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
          _log.fine('album grouping after refresh failed (${e.runtimeType})');
        }
      }
    }
    if (needsCoverLoad && current()) {
      await covers.load(old.sourceId, ref!, provider, cancel);
    }
  }
}
