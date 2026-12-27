import 'package:drift/drift.dart'
    show Expression, TableUpdate, Value, Variable, existsQuery, leftOuterJoin;
import 'package:logging/logging.dart';

import '../../../database/database.dart' hide TrackEdits;
import '../../../database/track_snapshot_batch.dart';
import '../../../foundation/path/posix_path.dart';
import '../../../media/domain/library_keys.dart';
import '../../../storage/domain/local_folder_listing.dart';
import '../../domain/scan/lrc_match.dart';
import '../../domain/scan/read_rules.dart';
import '../../domain/scan/scan_diff.dart';
import '../../domain/scan/scan_folder.dart';
import '../../domain/scan/scan_versions.dart';
import '../../domain/scan/tag_read.dart';
import '../../domain/tags/extra_tags.dart';
import '../../domain/tags/track_edits.dart';
import '../edits/track_edits_store.dart';
import 'track_row_builder.dart';

/// Most rows in one write transaction.
const int writeBatchRows = 64;

/// Whether a row still holds tags of an earlier read. A pending reread resets
/// the version, but the old tags can still be the only surviving base for
/// edits. `name_key` still holds the old file name after a move, so a title
/// taken from it does not count as a tag.
bool hasStoredTags(
  Track track, {
  required bool hasArtists,
  required String? extraTags,
}) =>
    track.tagsVersion > 0 ||
    (track.title != fileStemOf(track.locator) &&
        groupKey(track.title) != track.nameKey) ||
    track.artist != null ||
    track.album != null ||
    track.albumArtist != null ||
    track.composer != null ||
    track.year != null ||
    track.genre != null ||
    track.language != null ||
    track.trackNo != null ||
    track.trackTotal != null ||
    track.discNo != null ||
    track.discTotal != null ||
    track.compilation != null ||
    track.releaseType != null ||
    track.mbAlbumId != null ||
    hasArtists ||
    !decodeExtraTags(extraTags).isEmpty;

Future<List<({Track track, bool hasTags})>> readSnapshotTags(
  AppDatabase db,
  Expression<bool> filter,
) {
  final hasArtists = existsQuery(
    db.select(db.trackArtists)..where((a) => a.trackId.equalsExp(db.tracks.id)),
  );
  final query =
      db.select(db.tracks).join([
          leftOuterJoin(
            db.trackDetails,
            db.trackDetails.trackId.equalsExp(db.tracks.id),
          ),
        ])
        ..addColumns([hasArtists])
        ..where(filter);
  return query.map((row) {
    final track = row.readTable(db.tracks);
    return (
      track: track,
      hasTags: hasStoredTags(
        track,
        hasArtists: row.read(hasArtists) ?? false,
        extraTags: row.readTableOrNull(db.trackDetails)?.extraTags,
      ),
    );
  }).get();
}

/// The title columns of a kept row after its file was renamed: a title that
/// only repeated the old file name follows the new one. Null keeps them.
Future<TracksCompanion?> _movedTitle(
  AppDatabase db,
  Track previous,
  String locator,
  StoredTrackEdit? edit,
) async {
  final stem = fileStemOf(locator);
  if (groupKey(previous.title) != previous.nameKey ||
      groupKey(stem) == previous.nameKey ||
      (edit is UsableTrackEdit && edit.edits.contains(TrackEditField.title))) {
    return null;
  }
  final artists = await readTrackNames(db, TrackNameTable.artists, [
    previous.id,
  ]);
  return TracksCompanion(
    title: Value(stem),
    titleSearch: Value(searchForm(stem)),
    titleSort: previous.titleSort == sortForm(previous.title)
        ? Value(sortForm(stem))
        : const Value.absent(),
    songKey: Value(
      songKey(
        title: stem,
        artists: [
          for (final a in artists[previous.id] ?? const <TrackName>[]) a.name,
        ],
      ),
    ),
  );
}

/// Raw tag-read input queued for [writeBatch] so `track_edits` lookup, source
/// refresh, edit merging, and row construction all happen inside the write
/// transaction (including per-item retries).
class PendingTrackSnapshot {
  const PendingTrackSnapshot({
    required this.sourceId,
    required this.sourceUid,
    required this.locator,
    required this.relPath,
    required this.mtimeMs,
    required this.sizeBytes,
    required this.revision,
    required this.read,
    required this.now,
    required this.tagsVersion,
    this.lrc,
    this.stored,
    this.readRules,
    this.standIn,
    this.clearCoverKey = false,
    this.omitDetailsWhenUnedited = false,
    this.preserveLrcOnDetails = false,
  });

  factory PendingTrackSnapshot.local({
    required ScanFolder folder,
    required ListedFile file,
    required TagRead read,
    required int now,
    LrcMatch? lrc,
    StoredTrackRow? stored,
    LibraryReadRules? readRules,
  }) => PendingTrackSnapshot(
    sourceId: folder.sourceId,
    sourceUid: folder.sourceUid,
    locator: file.locator,
    relPath: file.locator,
    mtimeMs: file.mtimeMs,
    sizeBytes: file.sizeBytes,
    revision: revisionOf(file.mtimeMs, file.sizeBytes),
    read: read,
    now: now,
    tagsVersion: tagsPassVersion,
    lrc: lrc,
    stored: stored,
    readRules: readRules,
  );

  final int sourceId;
  final String sourceUid;
  final String locator;
  final String relPath;
  final int? mtimeMs;
  final int? sizeBytes;
  final String? revision;
  final TagRead read;
  final int now;
  final int tagsVersion;
  final LrcMatch? lrc;
  final StoredTrackRow? stored;
  final LibraryReadRules? readRules;

  /// Names to use where [read] has none. Ignored for a track the user edited.
  final TagFields? standIn;
  final bool clearCoverKey;
  final bool omitDetailsWhenUnedited;
  final bool preserveLrcOnDetails;
}

/// Something the tag pass writes.
sealed class WriteItem {
  const WriteItem();
}

/// Insert or refresh one track from raw tag input; edits are read and merged
/// inside the write transaction.
final class PendingSnapshotWrite extends WriteItem {
  const PendingSnapshotWrite(this.input);
  final PendingTrackSnapshot input;
}

/// Only the `.lrc` sidecar of an unchanged track.
final class LrcWrite extends WriteItem {
  const LrcWrite({required this.trackId, required this.details});
  final int trackId;
  final DetailsPatch details;
}

/// Result of [writeBatch].
class WriteOutcome {
  const WriteOutcome({
    this.snapshotIds = const [],
    this.albumBaseTitleKeys = const [],
    this.sourceGone = false,
  });

  /// `tracks.id` of each snapshot write, in order.
  final List<int> snapshotIds;

  /// Actual `album_base_title_key` written for each snapshot write, in order.
  final List<String?> albumBaseTitleKeys;

  /// The source was removed or its mount disabled: nothing was written.
  final bool sourceGone;
}

final _log = Logger('library.scan.writer');

/// Whether the source is live and its mount enabled.
Future<bool> isSourceLive(AppDatabase db, int sourceId) async =>
    await _liveSource(db, sourceId) != null;

Future<({String uid, String kind})?> _liveSource(
  AppDatabase db,
  int sourceId,
) async {
  final rows = await db
      .customSelect(
        'SELECT s.uid,s.kind FROM sources s JOIN source_mounts m ON m.source_id = s.id '
        'WHERE s.id = ? AND s.deleted_at IS NULL AND m.enabled = 1',
        variables: [Variable.withInt(sourceId)],
        readsFrom: {db.sources, db.sourceMounts},
      )
      .get();
  return rows.isEmpty
      ? null
      : (
          uid: rows.single.read<String>('uid'),
          kind: rows.single.read<String>('kind'),
        );
}

Future<int> _maxTrackId(AppDatabase db) async {
  final row = await db
      .customSelect('SELECT MAX(id) AS m FROM tracks', readsFrom: {db.tracks})
      .getSingle();
  return row.readNullable<int>('m') ?? 0;
}

Future<void> _writeDetails(AppDatabase db, int trackId, DetailsPatch patch) =>
    upsertTrackDetails(
      db,
      TrackDetailsCompanion(
        trackId: Value(trackId),
        comment: patch.comment,
        extraTags: patch.extraTags,
        lrcLocator: patch.preserveLrc
            ? const Value.absent()
            : Value(patch.lrcLocator),
        lrcRevision: patch.preserveLrc
            ? const Value.absent()
            : Value(patch.lrcRevision),
      ),
    );

/// [standIn] without the fields the user edited: an edit, a blank one too,
/// is never filled in behind it.
TagFields? _uneditedStandIn(TagFields? standIn, TrackEdits edits) =>
    standIn == null
    ? null
    : TagFields(
        title: edits.contains(TrackEditField.title) ? null : standIn.title,
        artists: edits.contains(TrackEditField.artist)
            ? const []
            : standIn.artists,
        durationMs: standIn.durationMs,
      );

/// [read] with [known] where it has no title or artist, so that the names an
/// edited row stands on stay its original: taking the edit back, a second edit
/// or a new file name builds the row from them.
TagRead _keepingNames(TagRead read, TagFields? known) {
  final fields = read.fields;
  if (fields == null || read.error != null || known == null) return read;
  return TagRead(
    path: read.path,
    fields: applyTrackEdits(
      fields,
      TrackEdits({
        if (cleanTagText(fields.title) == null && known.title != null)
          TrackEditField.title: known.title,
        if (fields.artists.every((a) => cleanTagText(a) == null) &&
            known.artists.isNotEmpty)
          TrackEditField.artist: known.artists.join('; '),
      }),
    ),
  );
}

/// Writes [items] (at most [writeBatchRows]) in one transaction through the
/// frozen helpers. The source is checked live first, in the same
/// transaction, so rows of a source removed meanwhile are never inserted.
/// Any failure rolls the whole batch back and is rethrown.
Future<WriteOutcome> writeBatch(
  AppDatabase db,
  int sourceId,
  List<WriteItem> items, {
  SnapshotStatusPolicy statusPolicy = SnapshotStatusPolicy.derived,
  Future<void> Function()? afterWrite,
}) {
  if (items.length > writeBatchRows) {
    throw ArgumentError.value(items.length, 'items', 'over $writeBatchRows');
  }
  return db.transaction(() async {
    final source = await _liveSource(db, sourceId);
    if (source == null) {
      return const WriteOutcome(sourceGone: true);
    }
    final ids = <int>[];
    final albumBaseTitleKeys = <String?>[];
    final nameWrites = <TrackNamesEntry>[];
    // Ids are never reused, so a row above the batch's highest id is new and
    // has no child rows to delete.
    final maxBefore = await _maxTrackId(db);

    final pendingLocators = <String>[];
    for (final item in items) {
      switch (item) {
        case PendingSnapshotWrite(:final input):
          if (input.sourceId != sourceId) {
            throw ArgumentError('Snapshot source mismatch');
          }
          pendingLocators.add(input.locator);
        case LrcWrite():
          break;
      }
    }

    final liveUids = pendingLocators.isEmpty
        ? const <String, String>{}
        : await readLiveTrackUidsByLocators(db, sourceId, pendingLocators);
    final local = source.kind == SourceKind.local;
    final freshUids = await allocateTrackUids(
      db,
      source.uid,
      pendingLocators.where((l) => !liveUids.containsKey(l)),
      local: local,
    );
    final editsByUid = await readTrackEditsByUids(db, [
      ...liveUids.values,
      if (!local) ...freshUids.values,
    ]);

    // A placeholder or failed read has no authoritative base. Keep existing
    // tags and child rows when a previous successful read has no cached source.
    final checkUids = <String>{
      for (final item in items)
        if (item is PendingSnapshotWrite &&
            (item.input.read.fields == null || item.input.read.error != null))
          if (liveUids[item.input.locator] case final uid?)
            if (editsByUid[uid] case UsableTrackEdit(source: null)) uid,
    };
    final keep = <String, Track>{
      if (checkUids.isNotEmpty)
        for (final (:track, :hasTags) in await readSnapshotTags(
          db,
          db.tracks.uid.isIn(checkUids),
        ))
          if (hasTags) track.uid: track,
    };
    final resolvedSnapshots = <BuiltTrack?>[];
    final rows = <TracksCompanion>[];
    for (final item in items) {
      switch (item) {
        case PendingSnapshotWrite(:final input):
          final uid = liveUids[input.locator] ?? freshUids[input.locator]!;
          final storedEdit = editsByUid[uid];
          final previous = keep[uid];
          if (previous != null &&
              (input.read.fields == null || input.read.error != null)) {
            final moved = await _movedTitle(
              db,
              previous,
              input.locator,
              storedEdit,
            );
            rows.add(
              TracksCompanion(
                uid: Value(uid),
                sourceId: Value(sourceId),
                locator: Value(input.locator),
                relPath: Value(input.relPath),
                mtimeMs: Value(input.mtimeMs),
                sizeBytes: Value(input.sizeBytes),
                revision: Value(input.revision),
                nameKey: Value(groupKey(fileStemOf(input.locator))),
                title: moved?.title ?? Value(previous.title),
                titleSearch: moved?.titleSearch ?? Value(previous.titleSearch),
                titleSort: moved?.titleSort ?? const Value.absent(),
                songKey: moved?.songKey ?? const Value.absent(),
                tagsVersion: Value(
                  input.read.error?.transient == false ? input.tagsVersion : 0,
                ),
                scanError: Value(input.read.error?.kind),
                coverKey: input.clearCoverKey
                    ? const Value(null)
                    : const Value.absent(),
                coverScanVersion: const Value(0),
                coverError: const Value(null),
                addedAt: Value(previous.addedAt),
                updatedAt: Value(input.now),
              ),
            );
            resolvedSnapshots.add(null);
            continue;
          }
          final standIn = storedEdit is UsableTrackEdit
              ? _uneditedStandIn(input.standIn, storedEdit.edits)
              : input.standIn;
          final merged = await mergeTrackEditInTx(
            db,
            storedEdit: storedEdit,
            read: storedEdit is UsableTrackEdit && input.standIn != null
                ? _keepingNames(
                    input.read,
                    storedEdit.source?.toTagFields() ?? standIn,
                  )
                : input.read,
            now: input.now,
          );
          final forceDetails =
              merged.applied &&
              storedEdit is UsableTrackEdit &&
              storedEdit.touchesDetails;
          var built = buildSnapshotRow(
            uid: uid,
            sourceId: input.sourceId,
            sourceUid: input.sourceUid,
            locator: input.locator,
            relPath: input.relPath,
            mtimeMs: input.mtimeMs,
            sizeBytes: input.sizeBytes,
            revision: input.revision,
            read: input.read,
            now: input.now,
            tagsVersion: input.tagsVersion,
            lrc: input.lrc,
            stored: input.stored,
            readRules: input.readRules,
            overrideFields: merged.overrideFields,
            standIn: standIn,
            preserveLrcOnDetails: input.preserveLrcOnDetails,
            forceWriteDetails: forceDetails,
            editedDescription:
                storedEdit is UsableTrackEdit && storedEdit.editsDescription,
          );
          if (input.clearCoverKey ||
              (input.omitDetailsWhenUnedited && !merged.applied)) {
            built = BuiltTrack(
              row: input.clearCoverKey
                  ? built.row.copyWith(coverKey: const Value(null))
                  : built.row,
              names: built.names,
              details: input.omitDetailsWhenUnedited && !merged.applied
                  ? null
                  : built.details,
            );
          }
          resolvedSnapshots.add(built);
          rows.add(built.row);
        case LrcWrite():
          break;
      }
    }

    final written = await upsertTrackSnapshots(
      db,
      db.tracks,
      rows,
      statusPolicy: statusPolicy,
    );
    var snapIdx = 0;
    for (final item in items) {
      switch (item) {
        case PendingSnapshotWrite():
          final built = resolvedSnapshots[snapIdx];
          final row = rows[snapIdx];
          final id = written[snapIdx++];
          if (built == null) {
            final lrc = item.input.lrc;
            // Without a match the link goes, like on any other local write.
            if (lrc != null ||
                (!item.input.preserveLrcOnDetails &&
                    (item.input.stored?.hasDetails ?? false))) {
              await _writeDetails(
                db,
                id,
                DetailsPatch(
                  lrcLocator: lrc?.locator,
                  lrcRevision: lrc?.revision,
                ),
              );
            }
            ids.add(id);
            albumBaseTitleKeys.add(keep[row.uid.value]!.albumBaseTitleKey);
            continue;
          }
          // A locator listed twice in one batch upserts the same id again:
          // its rows exist by then.
          final fresh = id > maxBefore && !ids.contains(id);
          nameWrites.add((trackId: id, names: built.names, fresh: fresh));
          final details = built.details;
          if (details != null) await _writeDetails(db, id, details);
          ids.add(id);
          albumBaseTitleKeys.add(
            built.row.albumBaseTitleKey.present
                ? built.row.albumBaseTitleKey.value
                : null,
          );
        case LrcWrite(:final trackId, :final details):
          await _writeDetails(db, trackId, details);
      }
    }
    await writeTrackNamesBatch(db, nameWrites);
    if (ids.isNotEmpty) {
      db.notifyUpdates({
        for (final t in TrackNameTable.values) TableUpdate(t.table),
      });
    }
    await afterWrite?.call();
    return WriteOutcome(
      snapshotIds: ids,
      albumBaseTitleKeys: albumBaseTitleKeys,
    );
  });
}

/// Consecutive row failures after which a batch is called a database-wide
/// failure rather than a bad row.
const int systemicFailureRows = 3;

/// [writeBatch] that survives a bad row: when the batch fails it is retried
/// one item at a time, each in its own transaction, and the items that still
/// fail are logged and counted in [failed]. [ids] holds the id of each
/// snapshot write that was written, null for one that failed.
///
/// When [systemicFailureRows] items in a row fail, the database is the problem, not a row: the retry stops and
/// `systemic` is true. Programming errors ([ArgumentError], [StateError])
/// are rethrown, not retried.
Future<
  ({
    List<int?> ids,
    List<String?> albumBaseTitleKeys,
    bool sourceGone,
    int failed,
    bool systemic,
  })
>
writeBatchSafely(AppDatabase db, int sourceId, List<WriteItem> items) async {
  try {
    final out = await writeBatch(db, sourceId, items);
    return (
      ids: out.snapshotIds,
      albumBaseTitleKeys: out.albumBaseTitleKeys,
      sourceGone: out.sourceGone,
      failed: 0,
      systemic: false,
    );
  } on ArgumentError {
    rethrow;
  } on StateError {
    rethrow;
  } on Object catch (e, st) {
    _log.warning('batch of ${items.length} failed, retrying one by one', e, st);
  }
  final ids = <int?>[];
  final albumBaseTitleKeys = <String?>[];
  var failed = 0;
  var streak = 0;
  for (final item in items) {
    final isSnapshot = item is PendingSnapshotWrite;
    try {
      final out = await writeBatch(db, sourceId, [item]);
      if (out.sourceGone) {
        return (
          ids: ids,
          albumBaseTitleKeys: albumBaseTitleKeys,
          sourceGone: true,
          failed: failed,
          systemic: false,
        );
      }
      streak = 0;
      if (isSnapshot) {
        ids.add(out.snapshotIds.single);
        albumBaseTitleKeys.add(out.albumBaseTitleKeys.single);
      }
    } on ArgumentError {
      rethrow;
    } on StateError {
      rethrow;
    } on Object catch (e, st) {
      failed++;
      streak++;
      if (isSnapshot) {
        ids.add(null);
        albumBaseTitleKeys.add(null);
      }
      _log.severe('could not write ${_describe(item)}', e, st);
      if (streak >= systemicFailureRows) {
        return (
          ids: ids,
          albumBaseTitleKeys: albumBaseTitleKeys,
          sourceGone: false,
          failed: failed,
          systemic: true,
        );
      }
    }
  }
  return (
    ids: ids,
    albumBaseTitleKeys: albumBaseTitleKeys,
    sourceGone: false,
    failed: failed,
    systemic: false,
  );
}

String _describe(WriteItem item) => switch (item) {
  PendingSnapshotWrite(:final input) => 'row ${input.locator}',
  LrcWrite(:final trackId) => 'sidecar of track $trackId',
};
