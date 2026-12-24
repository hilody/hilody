import 'package:drift/drift.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:logging/logging.dart';

import '../../../database/database.dart';
import '../../../media/domain/cover_files.dart';
import '../../domain/cloud/cloud_versions.dart';

final _log = Logger('library.cloud.cover_recovery');

const _evictKeyChunk = 200;

typedef SaveCloudCover = Future<String> Function(Uint8List bytes);
typedef ScheduleWebDavCoverRecovery = void Function(String uid);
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

/// Resets evicted cloud cover rows and schedules recovery for affected live
/// accounts. Accounts whose source scans are queued via [scheduleWebDav] on the
/// sync controller; for a source that does not, the stored cover is asked for
/// again, and each such import receives a fresh child [CancelToken]
/// linked one-way to [cancel] so one failure never cancels other jobs or later
/// recovery batches. A kind [traitsOf] does not know is left untouched.
Future<void> recoverEvictedCloudCovers(
  AppDatabase db,
  Iterable<String> keys, {
  ScheduleWebDavCoverRecovery? scheduleWebDav,
  RecoverSubsonicCoverRef? recoverSubsonicRemote,
  required CancelToken cancel,
  required CloudSourceTraits? Function(String kind) traitsOf,
}) async {
  final valid = {
    for (final k in keys)
      if (isCoverKey(k)) k,
  };
  if (valid.isEmpty || cancel.isCancelled) return;

  final kinds = await db
      .customSelect(
        'SELECT DISTINCT kind FROM sources '
        'WHERE deleted_at IS NULL AND kind NOT IN (?, ?)',
        variables: [
          Variable.withString(SourceKind.local),
          Variable.withString(SourceKind.plugin),
        ],
        readsFrom: {db.sources},
      )
      .map((r) => r.read<String>('kind'))
      .get();
  if (cancel.isCancelled) return;
  final scanning = <Variable<String>>[];
  final asked = <Variable<String>>[];
  for (final kind in kinds) {
    if (traitsOf(kind) case final traits?) {
      (traits.scansIntoLibrary ? scanning : asked).add(
        Variable.withString(kind),
      );
    }
  }
  final scanningMarks = List.filled(scanning.length, '?').join(',');
  final askedMarks = List.filled(asked.length, '?').join(',');

  final webDavUids = <String>{};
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

    final davRows = await db
        .customSelect(
          'SELECT DISTINCT s.uid FROM tracks t '
          'JOIN sources s ON s.id = t.source_id '
          "WHERE s.deleted_at IS NULL AND s.kind IN ($scanningMarks) "
          "AND (t.status = '${TrackStatus.present}' "
          "OR (t.status = '${TrackStatus.remote}' AND t.in_library = 1)) "
          'AND t.cover_key IN ($marks)',
          variables: [...scanning, ...vars],
          readsFrom: {db.tracks, db.sources},
        )
        .get();
    for (final r in davRows) {
      webDavUids.add(r.read<String>('uid'));
    }

    final subsonicRows = await db
        .customSelect(
          'SELECT DISTINCT s.id, s.uid, td.cover_src FROM tracks t '
          'JOIN sources s ON s.id = t.source_id '
          'JOIN track_details td ON td.track_id = t.id '
          "WHERE s.deleted_at IS NULL AND s.kind IN ($askedMarks) "
          "AND t.status = '${TrackStatus.remote}' AND t.cover_key IN ($marks) "
          "AND td.cover_src IS NOT NULL AND td.cover_src <> ''",
          variables: [...asked, ...vars],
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

    if (davRows.isNotEmpty || subsonicRows.isNotEmpty) {
      await db.customUpdate(
        'UPDATE tracks SET cover_scan_version = 0 '
        'WHERE cover_key IN ($marks) AND ('
        "(status = '${TrackStatus.present}' AND source_id IN "
        "(SELECT id FROM sources WHERE deleted_at IS NULL AND kind IN ($scanningMarks))) "
        "OR (status = '${TrackStatus.remote}' AND in_library = 1 AND source_id IN "
        "(SELECT id FROM sources WHERE deleted_at IS NULL AND kind IN ($scanningMarks))) "
        "OR (status = '${TrackStatus.remote}' AND source_id IN "
        "(SELECT id FROM sources WHERE deleted_at IS NULL AND kind IN ($askedMarks)))"
        ')',
        variables: [...vars, ...scanning, ...scanning, ...asked],
        updates: {db.tracks},
      );
    }
  }

  if (scheduleWebDav != null) {
    for (final uid in webDavUids) {
      if (cancel.isCancelled) return;
      try {
        scheduleWebDav(uid);
      } on Exception catch (e) {
        _log.warning('webdav cover recovery failed (${e.runtimeType})');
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
          "UPDATE tracks SET cover_key=?,cover_scan_version=?,cover_error=NULL "
          "WHERE id=? AND locator=? AND revision IS ? AND (status='present' OR (status='remote' AND in_library=1))",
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
