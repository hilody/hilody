import 'package:drift/drift.dart';
import 'package:logging/logging.dart';

import '../../../database/database.dart';
import '../../../foundation/async/cancel_token.dart';
import '../../../foundation/result.dart';
import '../../../media/domain/cover_files.dart';
import '../../../storage/domain/cloud/storage_provider.dart';
import '../../domain/cloud/cloud_versions.dart';

final _log = Logger('library.cloud.cover_recovery');

const _evictKeyChunk = 200;

typedef SaveCloudCover = Future<String> Function(Uint8List bytes);
typedef ScheduleCloudAccountCoverRecovery = Future<void> Function(
  String uid,
  CancelToken cancel,
);
typedef RecoverSubsonicCoverRef = Future<void> Function(
  int sourceId,
  String accountUid,
  String coverRef,
  CancelToken cancel,
);

Future<T> _withChildCancel<T>(
  CancelToken parent,
  Future<T> Function(CancelToken cancel) action,
) async {
  final child = CancelToken();
  final detach = parent.listen(child.cancel);
  try {
    return await action(child);
  } finally {
    detach();
  }
}

/// Resets evicted cloud cover rows and dispatches recovery for affected live
/// accounts. Each per-account or per-cover callback receives a fresh child
/// [CancelToken] linked one-way to [cancel] so one account failure never
/// cancels other accounts or later recovery batches.
Future<void> recoverEvictedCloudCovers(
  AppDatabase db,
  Iterable<String> keys, {
  ScheduleCloudAccountCoverRecovery? scheduleWebDavPresent,
  ScheduleCloudAccountCoverRecovery? recoverWebDavRemote,
  RecoverSubsonicCoverRef? recoverSubsonicRemote,
  required CancelToken cancel,
}) async {
  final valid = {
    for (final k in keys)
      if (isCoverKey(k)) k,
  };
  if (valid.isEmpty || cancel.isCancelled) return;

  final webDavPresentUids = <String>{};
  final webDavRemoteUids = <String>{};
  final subsonicRefs = <(int, String, String)>{};
  final list = valid.toList(growable: false);

  for (var i = 0; i < list.length; i += _evictKeyChunk) {
    if (cancel.isCancelled) return;
    final end = i + _evictKeyChunk > list.length
        ? list.length
        : i + _evictKeyChunk;
    final part = list.sublist(i, end);
    final marks = List.filled(part.length, '?').join(',');
    final vars = [for (final k in part) Variable.withString(k)];

    final presentRows = await db
        .customSelect(
          'SELECT DISTINCT s.uid FROM tracks t '
          'JOIN sources s ON s.id = t.source_id '
          "WHERE s.deleted_at IS NULL AND s.kind = '${SourceKind.webdav}' "
          "AND t.status = '${TrackStatus.present}' AND t.cover_key IN ($marks)",
          variables: vars,
          readsFrom: {db.tracks, db.sources},
        )
        .get();
    for (final r in presentRows) {
      webDavPresentUids.add(r.read<String>('uid'));
    }

    final remoteDavRows = await db
        .customSelect(
          'SELECT DISTINCT s.uid FROM tracks t '
          'JOIN sources s ON s.id = t.source_id '
          "WHERE s.deleted_at IS NULL AND s.kind = '${SourceKind.webdav}' "
          "AND t.status = '${TrackStatus.remote}' AND t.in_library = 1 "
          'AND t.cover_key IN ($marks)',
          variables: vars,
          readsFrom: {db.tracks, db.sources},
        )
        .get();
    for (final r in remoteDavRows) {
      webDavRemoteUids.add(r.read<String>('uid'));
    }

    final subsonicRows = await db
        .customSelect(
          'SELECT DISTINCT s.id, s.uid, td.cover_src FROM tracks t '
          'JOIN sources s ON s.id = t.source_id '
          'JOIN track_details td ON td.track_id = t.id '
          "WHERE s.deleted_at IS NULL AND s.kind = '${SourceKind.subsonic}' "
          "AND t.status = '${TrackStatus.remote}' AND t.cover_key IN ($marks) "
          "AND td.cover_src IS NOT NULL AND td.cover_src <> ''",
          variables: vars,
          readsFrom: {db.tracks, db.sources, db.trackDetails},
        )
        .get();
    for (final r in subsonicRows) {
      subsonicRefs.add((
        r.read<int>('id'),
        r.read<String>('uid'),
        r.read<String>('cover_src'),
      ));
    }

    if (presentRows.isNotEmpty ||
        remoteDavRows.isNotEmpty ||
        subsonicRows.isNotEmpty) {
      await db.customUpdate(
        'UPDATE tracks SET cover_scan_version = 0 '
        'WHERE cover_key IN ($marks) AND ('
        "(status = '${TrackStatus.present}' AND source_id IN "
        "(SELECT id FROM sources WHERE deleted_at IS NULL AND kind = '${SourceKind.webdav}')) "
        "OR (status = '${TrackStatus.remote}' AND in_library = 1 AND source_id IN "
        "(SELECT id FROM sources WHERE deleted_at IS NULL AND kind = '${SourceKind.webdav}')) "
        "OR (status = '${TrackStatus.remote}' AND source_id IN "
        "(SELECT id FROM sources WHERE deleted_at IS NULL AND kind = '${SourceKind.subsonic}'))"
        ')',
        variables: vars,
        updates: {db.tracks},
      );
    }
  }

  if (scheduleWebDavPresent != null) {
    for (final uid in webDavPresentUids) {
      if (cancel.isCancelled) return;
      try {
        await _withChildCancel(
          cancel,
          (jobCancel) => scheduleWebDavPresent(uid, jobCancel),
        );
      } on Exception catch (e) {
        _log.warning('webdav cover recovery failed (${e.runtimeType})');
      }
    }
  }

  if (recoverWebDavRemote != null) {
    for (final uid in webDavRemoteUids.difference(webDavPresentUids)) {
      if (cancel.isCancelled) return;
      try {
        await _withChildCancel(
          cancel,
          (jobCancel) => recoverWebDavRemote(uid, jobCancel),
        );
      } on Exception catch (e) {
        _log.warning('remote webdav cover recovery failed (${e.runtimeType})');
      }
    }
  }

  if (recoverSubsonicRemote != null) {
    for (final (sourceId, uid, coverRef) in subsonicRefs) {
      if (cancel.isCancelled) return;
      try {
        await _withChildCancel(
          cancel,
          (jobCancel) =>
              recoverSubsonicRemote(sourceId, uid, coverRef, jobCancel),
        );
      } on Exception catch (e) {
        _log.warning('subsonic cover recovery failed (${e.runtimeType})');
      }
    }
  }
}

class CloudCoverRedo {
  CloudCoverRedo(this.db, this.provider, this.save);
  final AppDatabase db;
  final StorageProvider provider;
  final SaveCloudCover save;

  /// Cache eviction invalidates only the affected cover pass.
  Future<void> evicted(String key) async {
    await db.customUpdate(
      "UPDATE tracks SET cover_scan_version=0 WHERE cover_key=? AND source_id IN (SELECT id FROM sources WHERE kind='webdav')",
      variables: [Variable(key)],
      updates: {db.tracks},
    );
  }

  Future<void> run(Track track, CancelToken cancel) async {
    final result = await provider.fetchCover(track.locator, cancel: cancel);
    if (cancel.isCancelled) return;
    switch (result) {
      case Err(:final error):
        throw error;
      case Ok(:final value):
        final key = value == null ? null : await save(value);
        if (cancel.isCancelled) return;
        await db.customUpdate(
          "UPDATE tracks SET cover_key=?,cover_scan_version=?,cover_error=NULL WHERE id=? AND locator=? AND revision IS ? AND status='present'",
          variables: [
            Variable<String>(key),
            Variable(cloudCoverVersion),
            Variable(track.id),
            Variable(track.locator),
            Variable<String>(track.revision),
          ],
          updates: {db.tracks},
        );
    }
  }
}
