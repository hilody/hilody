import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:logging/logging.dart';

import '../../../database/database.dart' hide TrackEdits;
import '../../../database/remote_library_folders.dart';
import '../../../database/track_relocate.dart';
import '../../../media/domain/library_keys.dart';
import '../../domain/cloud/listing_scope.dart';
import '../../domain/cloud/move_match.dart';
import '../../domain/cloud/paged_listing.dart';
import '../../domain/cloud/remote_revision.dart';
import '../../domain/cloud/revision_diff.dart';
import '../../domain/scan/read_rules.dart';
import '../../domain/scan/scan_diff.dart';
import '../../domain/scan/tag_read.dart';
import '../../domain/tags/track_edits.dart';
import '../edits/track_edits_store.dart';
import '../scan/scan_writer.dart';
import '../scan/track_row_builder.dart';
import 'cloud_accounts_query.dart';
import 'cloud_row_builder.dart';
import 'scan_state_reader_impl.dart';

final _log = Logger('library.cloud.listing_runner');

typedef _Stored = ({
  int id,
  String uid,
  String? revision,
  String status,
  String key,
  String locator,
  String title,
  String? artist,
  int? durationMs,
  bool unread,
});

TagFields? _listed(RemoteEntry e) => listedFields(
  title: e.title,
  artist: e.artist,
  durationMs: e.duration?.inMilliseconds,
);

/// Whether the listing now names an unread row differently. A source that
/// names nothing never does.
bool _renamed(_Stored old, RemoteEntry e) {
  final listed = _listed(e);
  return listed != null &&
      old.unread &&
      (old.title != (listed.title ?? fileStemOf(e.locator)) ||
          old.artist != listed.artists.firstOrNull ||
          old.durationMs != listed.durationMs);
}

typedef ListingProgress = void Function(int listed, int written);

/// Forgets how far the scan of the account got, so that the next pass walks
/// every library folder from the start, also after a failed pass or a restart.
Future<void> restartListing(AppDatabase db, int sourceId) =>
    db.transaction(() async {
      for (final folder in await liveRemoteLibraryFolders(db, sourceId)) {
        await clearRemoteScanNodes(db, sourceId, folder.folderKey);
      }
      final mounts = db.update(db.sourceMounts)
        ..where((m) => m.sourceId.equals(sourceId));
      final mount = await (db.select(
        db.sourceMounts,
      )..where((m) => m.sourceId.equals(sourceId))).getSingle();
      if (mount.scanCursor case final stored?) {
        try {
          if (jsonDecode(stored) case final Map<String, dynamic> data) {
            // An unchanged folder with a checkpoint is skipped unread.
            if (data.containsKey('folders')) data['folders'] = {};
            await mounts.write(
              SourceMountsCompanion(scanCursor: Value(jsonEncode(data))),
            );
          }
        } on FormatException {
          // Already read as no checkpoint at all.
        }
      }
    });

class ListingRunner {
  ListingRunner(
    this.db,
    this.provider, {
    this.readRules,
    this.runLibraryPasses,
    this.maxEntries = 250000,
    this.maxNodes = 100000,
  });
  final AppDatabase db;
  final RemoteScanProvider provider;
  final LibraryReadRules Function()? readRules;

  /// Regroups the albums of the given base titles, for rows a rename rebuilt
  /// without a new read of their tags.
  final Future<void> Function(Set<String> baseTitleKeys)? runLibraryPasses;
  final int maxEntries, maxNodes;

  /// Base titles of the rows rebuilt by this run.
  final _rebuiltTitles = <String>{};

  Future<int> run(
    String uid,
    CancelToken cancel, {
    bool full = false,
    Set<String>? keys,
    ListingProgress? progress,
  }) async {
    final rules = readRules?.call();
    final account = await CloudAccountsQuery(db).live(uid);
    final source = account.source;
    final id = source.id;
    final live = LibraryFolders(
      (await liveRemoteLibraryFolders(db, id)).map((f) => f.folderKey),
    );
    final requested = live.keys
        .where((k) => keys == null || keys.contains(k))
        .toSet();
    if (requested.isEmpty) return 0;
    final cursor = readCursor(account.mount.scanCursor, live);
    provider.beginScan(cursor?.caps, full: full);
    final state = ScanStateReaderImpl(db, id);
    final held = <String, int>{};
    final absent = <String>{};
    final confirmed = <String>{};
    // All roots can be absent before we have ever measured capabilities.
    // Persist that observation without inventing a scan checkpoint.
    Map<String, dynamic> raw = const {};
    if (account.mount.scanCursor case final value?) {
      try {
        if (jsonDecode(value) case final Map<String, dynamic> data) raw = data;
      } on FormatException {
        // readCursor also treats malformed data as a fresh traversal.
      }
    }
    if ((cursor != null || raw['absenceOnly'] == true) &&
        raw['absent'] is List) {
      absent.addAll(
        (raw['absent'] as List).whereType<String>().where(live.keys.contains),
      );
    }
    if (cursor != null) {
      if (raw['held'] case final Map<String, dynamic> moves) {
        for (final entry in moves.entries) {
          if (entry.value case final int id) held[entry.key] = id;
        }
      }
    }
    final checkpoints = {...?cursor?.folders};
    final previous = <String, _Stored>{};
    final seen = <String>{};
    final complete = <String>{};
    final deferred = <RemoteEntry>[];
    final oldMoves = MoveIndex<_Stored>();
    final newMoves = MoveIndex<String>();
    final signals = <String, String?>{};
    final heldNodes = <ScanNode>[];
    var listed = 0, written = 0;
    final seenNodes = <String>{};
    ScanCapabilities? caps;
    void check() {
      if (cancel.isCancelled) {
        throw const SourceError(SourceErrorKind.cancelled);
      }
    }

    Future<void> save({required bool finished}) async {
      check();
      final measured = caps;
      await (db.update(
        db.sourceMounts,
      )..where((m) => m.sourceId.equals(id))).write(
        SourceMountsCompanion(
          scanCursor: Value(
            jsonEncode({
              if (measured != null)
                ...ScanCursor(caps: measured, folders: checkpoints).toJson()
              else
                'absenceOnly': true,
              if (held.isNotEmpty) 'held': held,
              if (absent.isNotEmpty) 'absent': absent.toList(),
              if (!finished) 'partial': requested.toList(),
            }),
          ),
          lastScanAt: finished
              ? Value(DateTime.now().millisecondsSinceEpoch)
              : const Value.absent(),
        ),
      );
    }

    var touchedAbsence = false;
    final active = <String>{};
    final unchanged = <String>{};
    for (final key in requested) {
      check();
      final result = await provider.probe(key, cancel: cancel);
      switch (result) {
        case Err(:final error):
          if (error.kind == SourceErrorKind.notFound) {
            touchedAbsence = true;
            if (!absent.add(key)) confirmed.add(key);
            checkpoints.remove(key);
            continue;
          }
          throw error;
        case Ok(:final value):
          if (absent.remove(key)) touchedAbsence = true;
          caps = value.caps;
          final before = cursor?.folders[key];
          if (!full &&
              before != null &&
              value.unchangedSince(before.rootEtag)) {
            unchanged.add(key);
            continue;
          }
          active.add(key);
      }
    }
    caps ??= cursor?.caps;
    if (unchanged.isNotEmpty) {
      await repairLegacyMissingPolicyExcluded(
        db,
        now: DateTime.now().millisecondsSinceEpoch,
        sourceId: id,
        onlyRoots: unchanged,
      );
    }
    if (active.isEmpty && !touchedAbsence) return 0;
    final moveKey = caps?.moveKey ?? MoveKey.none;
    final fallback = moveKey == MoveKey.none;
    final candidates = <String, List<_Stored>>{};
    final scanned = {...active, ...confirmed};
    for (final key in fallback ? live.keys : scanned) {
      // A previous scan may have confirmed a loss in another library root.
      final filter = scanned.contains(key) ? '' : " AND status='missing'";
      final scope = libraryFolderTracks(id, key);
      final rows = await db
          .customSelect(
            'SELECT id,uid,locator,revision,status,title,artist,duration_ms,'
            'tags_version,codec,album FROM tracks WHERE ${scope.sql}$filter',
            variables: [for (final arg in scope.args) Variable(arg)],
          )
          .get();
      for (final r in rows) {
        final old = (
          id: r.read<int>('id'),
          uid: r.read<String>('uid'),
          locator: r.read<String>('locator'),
          revision: r.readNullable<String>('revision'),
          status: r.read<String>('status'),
          key: key,
          title: r.read<String>('title'),
          artist: r.readNullable<String>('artist'),
          durationMs: r.readNullable<int>('duration_ms'),
          unread: isUnreadCloudRow(
            r.read<int>('tags_version'),
            r.readNullable<String>('codec'),
            r.readNullable<String>('album'),
          ),
        );
        previous[old.locator] = old;
        final excluded = _policyExcluded(old.key, old.locator);
        if (old.status == 'missing') {
          state.revisitParents(old.locator);
        }
        if (!excluded && (old.status == 'present' || old.status == 'missing')) {
          final signal = moveSignal(moveKey, old.revision, old.locator);
          if (signal == null) continue;
          if (fallback) {
            (candidates[signal] ??= []).add(old);
          } else {
            oldMoves.add(signal, old);
          }
        }
      }
    }
    final scope = LibraryFolders(active);
    final all =
        full || cursor == null || !active.any(cursor.folders.containsKey);
    // A forced traversal invalidates its old skip signal, even if the
    // server never sends a replacement checkpoint.
    if (all) checkpoints.removeWhere((key, _) => active.contains(key));
    final stream = active.isEmpty
        ? const Stream<ScanBatch>.empty()
        : all
        ? provider.listAll(scope, state: state, cancel: cancel)
        : provider.listChanges(scope, cursor, state: state, cancel: cancel);
    await for (final page in stream) {
      check();
      // Depth one may replay a prefix already streamed at infinity.
      seenNodes.addAll(page.nodes.map((node) => node.key));
      if (seenNodes.length > maxNodes) {
        throw const SourceError(SourceErrorKind.protocol);
      }
      final ready = <RemoteEntry>[];
      for (final entry in page.entries) {
        final path = entry.locator;
        if (!active.any((k) => inListing(k, path))) {
          throw const SourceError(SourceErrorKind.protocol);
        }
        if (!seen.add(path)) continue;
        if (++listed > maxEntries) {
          throw const SourceError(SourceErrorKind.protocol);
        }
        final revision = remoteRevision(entry);
        final signal = moveSignal(moveKey, revision, path);
        final old = previous[path];
        if (!fallback || old == null) newMoves.add(signal, path);
        final possible = fallback
            ? candidates.containsKey(signal)
            : oldMoves.unique(signal) != null;
        if (old == null && possible) {
          deferred.add(entry);
          signals[path] = signal;
        } else if (revisionDiff(old?.revision, old?.status, revision) !=
                RevisionDiff.unchanged ||
            (old != null && _renamed(old, entry))) {
          ready.add(entry);
        }
      }
      complete.addAll(
        page.completeScope?.keys.where(active.contains) ?? const <String>[],
      );
      if (page.cursor case final next?) {
        caps = next.caps;
        checkpoints.addAll(
          Map.fromEntries(
            next.folders.entries.where((e) => active.contains(e.key)),
          ),
        );
      }
      for (final node in page.nodes) {
        if (!active.any((k) => node.key == k || inListing(k, node.key))) {
          throw const SourceError(SourceErrorKind.protocol);
        }
        heldNodes.add(node);
      }
      await db.transaction(() async {
        await _write(source, ready, previous, check, rules);
        // A possible move cannot be claimed until both sides are unique.
        // Hold its checkpoint and every following one until reconciliation.
        if (deferred.isEmpty) {
          await state.save(heldNodes);
          heldNodes.clear();
          await save(finished: false);
        }
        check();
      });
      await _regroup();
      written += ready.length;
      progress?.call(listed, written);
    }
    check();
    await db.transaction(() async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final ready = <RemoteEntry>[];
      // A second 404 is conclusive only after the other roots finish.
      if (complete.containsAll(active)) {
        complete.addAll(confirmed);
        for (final key in confirmed) {
          await clearRemoteScanNodes(db, id, key);
        }
      }
      // Only new paths and disappearing rows compete for a name/size match.
      // A stationary copy can appear on a later page.
      if (fallback) {
        for (final signal in signals.values.toSet()) {
          for (final old in candidates[signal]!) {
            if (!seen.contains(old.locator) && !state.isRetained(old.locator)) {
              oldMoves.add(signal, old);
            }
          }
        }
      }
      final previousHolds = Map.of(held);
      held.removeWhere((path, _) => active.any((key) => inListing(key, path)));
      final dropped = <String>{};
      for (final entry in deferred) {
        final path = entry.locator;
        final signal = signals[path];
        final old = oldMoves.unique(signal);
        // A retained branch still contains its tracks. They cannot be moved.
        if (old == null ||
            seen.contains(old.locator) ||
            state.isRetained(old.locator) ||
            newMoves.unique(signal) != path) {
          ready.add(entry);
          continue;
        }
        // A delta cannot prove the original disappeared. Revisit both
        // folders fully before inserting a row that could steal its path.
        if (!complete.contains(old.key) &&
            !(fallback &&
                old.status == 'missing' &&
                !scanned.contains(old.key))) {
          if (previousHolds[path] == old.id) {
            _log.info(
              'Move unconfirmed after two scans. Inserting a new track.',
            );
            ready.add(entry);
            continue;
          }
          held[path] = old.id;
          dropped.add(old.key);
          dropped.addAll(active.where((key) => inListing(key, path)));
          continue;
        }
        ready.add(entry);
        if (await relocateTrack(db, id, old.id, path, path, now) is Relocated) {
          previous[path] = old;
          seen.add(old.locator);
        }
      }
      await _write(source, ready, previous, check, rules);
      written += ready.length;
      final policyExcludedIds = <int>[];
      final missingIds = <int>[];
      for (final old in previous.values) {
        if (!complete.contains(old.key) ||
            seen.contains(old.locator) ||
            state.isRetained(old.locator)) {
          continue;
        }
        if (!confirmed.contains(old.key) &&
            _policyExcluded(old.key, old.locator)) {
          if (old.status == 'present' || old.status == 'missing') {
            policyExcludedIds.add(old.id);
          }
          if (old.status == 'present') {
            missingIds.add(old.id);
          }
        } else if (old.status == 'present') {
          missingIds.add(old.id);
        }
      }
      await _retireSavedPolicyExcluded(db, policyExcludedIds, now);
      await markTracksMissing(db, missingIds, now);
      // A previous page may already have persisted a matching directory
      // etag. Invalidate both persisted and buffered nodes before relisting.
      for (final key in dropped) {
        checkpoints.remove(key);
        heldNodes.removeWhere(
          (node) => node.key == key || inListing(key, node.key),
        );
        await clearRemoteScanNodes(db, id, key);
      }
      await state.save(heldNodes);
      if (all) {
        checkpoints.removeWhere(
          (key, _) => active.contains(key) && !complete.contains(key),
        );
      }
      if (complete.isNotEmpty) {
        await state.sidecars.persist(
          db,
          id,
          seen
              .where((path) => complete.any((key) => inListing(key, path)))
              .toSet(),
        );
      }
      await save(finished: true);
    });
    await _regroup();
    progress?.call(listed, written);
    return written;
  }

  Future<void> _regroup() async {
    if (_rebuiltTitles.isEmpty) return;
    final titles = {..._rebuiltTitles};
    _rebuiltTitles.clear();
    try {
      await runLibraryPasses?.call(titles);
    } on Exception catch (e) {
      _log.warning('album grouping pass failed (${e.runtimeType})');
    }
  }

  Future<void> _write(
    Source source,
    List<RemoteEntry> entries,
    Map<String, _Stored> previous,
    void Function() check,
    LibraryReadRules? rules,
  ) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final items = <WriteItem>[];
    Future<void> flush() async {
      check();
      if (items.isEmpty) return;
      final out = await writeBatch(
        db,
        source.id,
        items,
        statusPolicy: SnapshotStatusPolicy.scanInScope,
      );
      if (out.sourceGone) throw const SourceError(SourceErrorKind.cancelled);
      items.clear();
    }

    final edits = await readTrackEditsByUids(db, [
      for (final e in entries)
        if (previous[e.locator] case final old?)
          if (old.revision == remoteRevision(e) &&
              (fileStemOf(old.locator) != fileStemOf(e.locator) ||
                  _renamed(old, e)))
            old.uid,
    ]);
    for (final e in entries) {
      final path = e.locator;
      final old = previous[path];
      final revision = remoteRevision(e);
      // The same file under other names: its row is built again, unless the
      // user edited it.
      final rename =
          old != null &&
          old.revision == revision &&
          old.unread &&
          _listed(e) != null &&
          edits[old.uid] == null &&
          (_renamed(old, e) || fileStemOf(old.locator) != fileStemOf(path));
      if (old != null && old.revision == revision && !rename) {
        // Restore visibility without erasing tags from the same revision.
        if (old.status != 'present') {
          await db.customUpdate(
            "UPDATE tracks SET status='present',missing_since=NULL,lib=(excluded_at IS NULL AND dup_hidden=0),updated_at=? WHERE id=?",
            variables: [Variable(now), Variable(old.id)],
            updates: {db.tracks},
          );
        }
        final oldStem = fileStemOf(old.locator);
        final newStem = fileStemOf(path);
        if (oldStem != newStem) {
          await _rebuildMovedNameFields(
            source,
            old.id,
            rules: rules,
            storedEdit: edits[old.uid],
            oldStem: oldStem,
            newStem: newStem,
            now: now,
          );
        }
        continue;
      }
      items.add(
        PendingSnapshotWrite(
          PendingTrackSnapshot(
            sourceId: source.id,
            sourceUid: source.uid,
            locator: path,
            relPath: path,
            mtimeMs: e.modifiedAt?.millisecondsSinceEpoch,
            sizeBytes: e.size,
            revision: revision,
            read: TagRead(path: path),
            now: now,
            tagsVersion: 0,
            stored: old == null
                ? null
                : StoredTrackRow(
                    id: old.id,
                    locator: old.locator,
                    status: old.status,
                    revision: old.revision,
                  ),
            readRules: rules,
            standIn: _listed(e),
            clearCoverKey: !rename,
            omitDetailsWhenUnedited: true,
            preserveLrcOnDetails: true,
          ),
        ),
      );
      if (items.length == writeBatchRows) await flush();
    }
    await flush();
  }

  Future<void> _rebuildMovedNameFields(
    Source source,
    int trackId, {
    required LibraryReadRules? rules,
    required StoredTrackEdit? storedEdit,
    required String oldStem,
    required String newStem,
    required int now,
  }) async {
    final snapshot = (await readSnapshotTags(
      db,
      db.tracks.id.equals(trackId),
    )).singleOrNull;
    if (snapshot == null) return;
    final track = snapshot.track;
    final needsSource =
        storedEdit is UsableTrackEdit &&
        storedEdit.source == null &&
        snapshot.hasTags;
    if (storedEdit is UsableTrackEdit && !needsSource) {
      final audioFields = TagFields(
        durationMs: track.durationMs,
        bitrate: track.bitrate,
        sampleRate: track.sampleRate,
        bitDepth: track.bitDepth,
        channels: track.channels,
        codec: track.codec,
      );
      final baseFields =
          storedEdit.source?.toTagFields(audioFrom: audioFields) ?? audioFields;
      final effectiveFields = applyTrackEdits(baseFields, storedEdit.edits);
      final built = buildSnapshotRow(
        sourceId: source.id,
        sourceUid: source.uid,
        locator: track.locator,
        relPath: track.relPath,
        mtimeMs: track.mtimeMs,
        sizeBytes: track.sizeBytes,
        revision: track.revision,
        read: TagRead(path: track.locator),
        now: now,
        tagsVersion: track.tagsVersion,
        stored: StoredTrackRow(
          id: track.id,
          locator: track.locator,
          status: track.status,
          revision: track.revision,
        ),
        readRules: rules,
        overrideFields: effectiveFields,
        preserveLrcOnDetails: true,
        forceWriteDetails: storedEdit.touchesDetails,
        editedDescription: storedEdit.editsDescription,
      );
      if (built.row.albumBaseTitleKey.value case final title?) {
        _rebuiltTitles.add(title);
      }
      await upsertTrackSnapshot(
        db,
        db.tracks,
        built.row.copyWith(scanError: Value(track.scanError)),
        statusPolicy: SnapshotStatusPolicy.remoteRef,
      );
      await writeTrackNames(db, track.id, built.names, fresh: false);
      db.notifyUpdates({
        for (final t in TrackNameTable.values) TableUpdate(t.table),
      });
      final details = built.details;
      if (details != null) {
        await upsertTrackDetails(
          db,
          TrackDetailsCompanion(
            trackId: Value(track.id),
            comment: details.comment,
            extraTags: details.extraTags,
          ),
        );
      }
      return;
    }

    final title = track.title;
    final tagsVersion = track.tagsVersion;
    final scanError = track.scanError;
    final newNameKey = groupKey(newStem);
    final rebuildTitle =
        (tagsVersion == 0 && !needsSource) ||
        (title == oldStem &&
            !(storedEdit is UsableTrackEdit &&
                storedEdit.edits.contains(TrackEditField.title)));
    if (!rebuildTitle) {
      await db.customUpdate(
        'UPDATE tracks SET name_key=?, tags_version=?, updated_at=? WHERE id=?',
        variables: [
          Variable(newNameKey),
          Variable(needsSource && scanError == null ? 0 : tagsVersion),
          Variable(now),
          Variable(trackId),
        ],
        updates: {db.tracks},
      );
      return;
    }
    final artistRows = await db
        .customSelect(
          'SELECT artist_name FROM track_artists WHERE track_id=? ORDER BY position',
          variables: [Variable(trackId)],
        )
        .get();
    final artists = [for (final r in artistRows) r.read<String>('artist_name')];
    final nextTagsVersion = tagsVersion > 0 && scanError == null
        ? 0
        : tagsVersion;
    await db.customUpdate(
      'UPDATE tracks SET name_key=?, title=?, title_sort=?, title_search=?, '
      'song_key=?, tags_version=?, updated_at=? WHERE id=?',
      variables: [
        Variable(newNameKey),
        Variable(newStem),
        Variable(sortForm(newStem)),
        Variable(searchForm(newStem)),
        Variable(songKey(title: newStem, artists: artists)),
        Variable(nextTagsVersion),
        Variable(now),
        Variable(trackId),
      ],
      updates: {db.tracks},
    );
  }
}

String _savedTrackClause(String alias) =>
    '($alias.in_library = 1 OR EXISTS ('
    'SELECT 1 FROM playlist_entries e '
    'JOIN playlists p ON p.id = e.playlist_id '
    'WHERE e.track_id = $alias.id AND e.deleted_at IS NULL '
    "AND p.deleted_at IS NULL AND (p.kind IS NULL OR p.kind = 'favorites')"
    '))';

/// Retires saved tracks newly excluded by listing policy (e.g. `.mp4` or
/// skipped folders like `@Recycle`) to `remote` references, preserving IDs
/// and playlist/favorite links with the same saved-reference semantics as
/// `retireCloudTracks`. Unsaved excluded rows remain unchanged.
Future<int> _retireSavedPolicyExcluded(
  AppDatabase db,
  List<int> ids,
  int now, {
  bool missingOnly = false,
}) async {
  final unique = ids.toSet().toList();
  if (unique.isEmpty) return 0;
  const chunk = 500;
  var changed = 0;
  final statusFilter = missingOnly
      ? "= '${TrackStatus.missing}'"
      : "IN ('${TrackStatus.present}', '${TrackStatus.missing}')";
  for (var i = 0; i < unique.length; i += chunk) {
    final part = unique.sublist(
      i,
      i + chunk > unique.length ? unique.length : i + chunk,
    );
    changed += await db.customUpdate(
      "UPDATE tracks SET status = '${TrackStatus.remote}', "
      'in_library = 1, lib = (dup_hidden = 0), '
      'missing_since = NULL, updated_at = ? '
      'WHERE id IN (${List.filled(part.length, '?').join(', ')}) '
      'AND +status $statusFilter '
      'AND ${_savedTrackClause('tracks')}',
      variables: [
        Variable.withInt(now),
        for (final id in part) Variable.withInt(id),
      ],
    );
  }
  if (changed > 0) db.notifyUpdates({const TableUpdate('tracks')});
  return changed;
}

/// Repairs legacy `missing` saved policy-excluded rows of accounts with library
/// folders, under live, non-absent roots, so unchanged roots or offline startup
/// GC cannot delete them before a full listing visits their folder.
Future<int> repairLegacyMissingPolicyExcluded(
  AppDatabase db, {
  required int now,
  int? sourceId,
  Set<String>? onlyRoots,
}) async {
  final hasMissing = await db
      .customSelect(
        'SELECT 1 FROM tracks t '
        'JOIN sources s ON s.id = t.source_id '
        "WHERE t.status = '${TrackStatus.missing}' "
        'AND s.deleted_at IS NULL AND EXISTS '
        '(SELECT 1 FROM remote_library_folders f '
        'WHERE f.source_id = s.id AND f.deleted_at IS NULL)'
        '${sourceId == null ? '' : ' AND t.source_id = ?'} '
        'AND ${_savedTrackClause('t')} '
        'LIMIT 1',
        variables: [if (sourceId != null) Variable.withInt(sourceId)],
        readsFrom: {
          db.tracks,
          db.sources,
          db.remoteLibraryFolders,
          db.playlistEntries,
          db.playlists,
        },
      )
      .getSingleOrNull();
  if (hasMissing == null) return 0;

  return db.transaction(() async {
    final rows = await db
        .customSelect(
          'SELECT t.id, t.source_id, t.locator, sm.scan_cursor '
          'FROM tracks t '
          'JOIN sources s ON s.id = t.source_id '
          'JOIN source_mounts sm ON sm.source_id = s.id '
          'WHERE s.deleted_at IS NULL AND EXISTS '
          '(SELECT 1 FROM remote_library_folders f '
          'WHERE f.source_id = s.id AND f.deleted_at IS NULL) '
          "AND t.status = '${TrackStatus.missing}'"
          '${sourceId == null ? '' : ' AND t.source_id = ?'} '
          'AND ${_savedTrackClause('t')}',
          variables: [if (sourceId != null) Variable.withInt(sourceId)],
          readsFrom: {
            db.tracks,
            db.sources,
            db.sourceMounts,
            db.remoteLibraryFolders,
            db.playlistEntries,
            db.playlists,
          },
        )
        .get();
    if (rows.isEmpty) return 0;

    final bySource = <int, List<({int id, String locator})>>{};
    final cursors = <int, String?>{};
    for (final r in rows) {
      final sid = r.read<int>('source_id');
      cursors.putIfAbsent(sid, () => r.readNullable<String>('scan_cursor'));
      (bySource[sid] ??= []).add((
        id: r.read<int>('id'),
        locator: r.read<String>('locator'),
      ));
    }

    final idsToRetire = <int>[];
    for (final entry in bySource.entries) {
      final absent = <String>{};
      if (cursors[entry.key] case final rawCursor?) {
        try {
          if (jsonDecode(rawCursor) case {'absent': final List<dynamic> list}) {
            absent.addAll(list.whereType<String>());
          }
        } on FormatException {
          // Ignore malformed cursors; treat no roots as confirmed absent.
        }
      }
      final liveFolders = await liveRemoteLibraryFolders(db, entry.key);
      final eligibleRoots = [
        for (final folder in liveFolders)
          if (!absent.contains(folder.folderKey) &&
              (onlyRoots == null || onlyRoots.contains(folder.folderKey)))
            folder.folderKey,
      ];
      if (eligibleRoots.isEmpty) continue;
      for (final row in entry.value) {
        for (final root in eligibleRoots) {
          if (inListing(root, row.locator) &&
              _policyExcluded(root, row.locator)) {
            idsToRetire.add(row.id);
            break;
          }
        }
      }
    }
    if (idsToRetire.isEmpty) return 0;
    return _retireSavedPolicyExcluded(db, idsToRetire, now, missingOnly: true);
  });
}

bool _policyExcluded(String folderKey, String locator) {
  final rel = folderKey.isEmpty
      ? locator
      : locator.startsWith('$folderKey/')
      ? locator.substring(folderKey.length + 1)
      : locator;
  return !isAudioPath(locator) || rel.split('/').any(isSkippedFolderName);
}
