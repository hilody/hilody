import 'dart:async';
import 'dart:typed_data';

import 'package:drift/drift.dart';

import '../../../database/database.dart';
import '../../../database/remote_library_folders.dart';
import '../../../foundation/async/cancel_token.dart';
import '../../../foundation/result.dart';
import '../../../storage/domain/cloud/source_error.dart';
import '../../../storage/domain/cloud/storage_provider.dart';
import '../../../storage/domain/net/source_priority.dart';
import '../../domain/cloud/cloud_versions.dart';
import '../../domain/scan/scan_diff.dart';
import '../../domain/scan/tag_read.dart';
import '../scan/scan_writer.dart';
import '../scan/track_row_builder.dart';
import 'cloud_accounts_query.dart';
import 'cloud_cover_redo.dart';

typedef ReadCloudTags = Future<TagRead> Function(
  Track track,
  CancelToken cancel,
);
typedef CloudTagDecoder = Future<TagRead> Function(
  String locator,
  Uint8List bytes,
);

/// Bounded prefix read; adapters with random access may supply a richer reader.
ReadCloudTags rangeTagReader(
  StorageProvider provider,
  CloudTagDecoder decode, {
  int limit = 512 * 1024,
}) => (track, cancel) async {
  final result = await provider.openRange(
    track.locator,
    start: 0,
    endInclusive: limit - 1,
    priority: SourcePriority.scan,
    cancel: cancel,
  );
  switch (result) {
    case Err(:final error):
      throw error;
    case Ok(:final value):
      final bytes = BytesBuilder(copy: false);
      try {
        await for (final chunk in value.body) {
          if (cancel.isCancelled) {
            throw const SourceError(SourceErrorKind.cancelled);
          }
          final remaining = limit - bytes.length;
          bytes.add(
            chunk.length > remaining ? chunk.sublist(0, remaining) : chunk,
          );
          if (bytes.length >= limit) break;
        }
      } finally {
        value.close();
      }
      return decode(track.locator, bytes.takeBytes());
  }
};

/// Single selection point for adding saved remote references later.
Future<List<Track>> pendingTracks(
  AppDatabase db,
  int id, {
  int after = 0,
  int limit = 128,
  int? through,
  bool covers = true,
}) async {
  final predicate = db.tracks.tagsVersion.isSmallerThanValue(cloudTagsVersion);
  return (db.select(db.tracks)
        ..where(
          (t) =>
              t.sourceId.equals(id) &
              t.status.equals('present') &
              t.id.isBiggerThanValue(after) &
              (through == null
                  ? const Constant(true)
                  : t.id.isSmallerOrEqualValue(through)) &
              (covers
                  ? predicate |
                        t.coverScanVersion.isSmallerThanValue(cloudCoverVersion)
                  : predicate),
        )
        ..orderBy([(t) => OrderingTerm.asc(t.id)])
        ..limit(limit))
      .get();
}

/// Start beyond the last failed file, then wrap once to retry older work.
class EnrichRetry {
  int _lastFailure = 0;
}

class EnrichRunner {
  EnrichRunner(this.db, this.read, {this.covers});
  final AppDatabase db;
  final ReadCloudTags read;
  final CloudCoverRedo? covers;
  final _retry = EnrichRetry();

  Future<int> run(
    String uid,
    CancelToken cancel, {
    int workers = 4,
    EnrichRetry? retry,
    void Function(int done)? progress,
  }) async {
    final source = (await CloudAccountsQuery(db).live(uid)).source;
    if (source.kind != SourceKind.webdav) {
      throw StateError('Cannot enrich this source');
    }
    if ((await liveRemoteLibraryFolders(db, source.id)).isEmpty) return 0;
    final position = retry ?? _retry;
    final start = position._lastFailure;
    position._lastFailure = 0;
    var after = start, done = 0;
    int? through;
    while (!cancel.isCancelled) {
      final page = await pendingTracks(
        db,
        source.id,
        after: after,
        through: through,
        covers: covers != null,
      );
      if (page.isEmpty) {
        if (through != null || start == 0) break;
        through = start;
        after = 0;
        continue;
      }
      after = page.last.id;
      var next = 0;
      Object? failure;
      StackTrace? trace;
      Future<void> worker() async {
        while (!cancel.isCancelled && next < page.length) {
          final track = page[next++];
          try {
            if (track.tagsVersion < cloudTagsVersion) {
              final tags = await read(track, cancel);
              if (cancel.isCancelled || tags.error?.transient == true) {
                continue;
              }
              if (!await _commit(source, track, tags, cancel)) continue;
            }
            if (!cancel.isCancelled &&
                track.coverScanVersion < cloudCoverVersion) {
              await covers?.run(track, cancel);
            }
            if (!cancel.isCancelled) {
              done++;
              progress?.call(done);
            }
          } catch (e, st) {
            // A file ACL failure says nothing about account access.
            if (e is SourceError &&
                (e.kind == SourceErrorKind.notFound ||
                    e.kind == SourceErrorKind.protocol ||
                    (e.kind == SourceErrorKind.authFailed &&
                        e.statusCode == 403))) {
              if (track.id > position._lastFailure) {
                position._lastFailure = track.id;
              }
              continue;
            }
            failure ??= e;
            trace ??= st;
            cancel.cancel();
          }
        }
      }

      await Future.wait(List.generate(workers, (_) => worker()));
      if (failure != null) Error.throwWithStackTrace(failure!, trace!);
    }
    return done;
  }

  Future<bool> _commit(
    Source source,
    Track track,
    TagRead tags,
    CancelToken cancel,
  ) => db.transaction(() async {
    final current = await (db.select(
      db.tracks,
    )..where((t) => t.id.equals(track.id))).getSingleOrNull();
    if (cancel.isCancelled ||
        current == null ||
        current.status != 'present' ||
        current.locator != track.locator ||
        current.revision != track.revision) {
      return false;
    }
    final built = buildSnapshotRow(
      sourceId: source.id,
      sourceUid: source.uid,
      locator: track.locator,
      relPath: track.relPath,
      mtimeMs: track.mtimeMs,
      sizeBytes: track.sizeBytes,
      revision: track.revision,
      read: tags,
      now: DateTime.now().millisecondsSinceEpoch,
      stored: StoredTrackRow(
        id: track.id,
        locator: track.locator,
        status: track.status,
        revision: track.revision,
        hasDetails: true,
      ),
    );
    final out = await writeBatch(db, source.id, [
      SnapshotWrite(built),
    ], statusPolicy: SnapshotStatusPolicy.scanInScope);
    return !out.sourceGone;
  });
}
