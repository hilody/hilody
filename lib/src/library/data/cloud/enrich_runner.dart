import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:logging/logging.dart';

import '../../../database/database.dart';
import '../../../database/remote_library_folders.dart';
import '../../../media/domain/cover_colors.dart' as media;
import '../../domain/cloud/cloud_versions.dart';
import '../../domain/cloud/paged_listing.dart';
import '../../domain/scan/lrc_match.dart';
import '../../domain/scan/native_failure.dart';
import '../../domain/scan/read_rules.dart';
import '../../domain/scan/scan_diff.dart';
import '../../domain/scan/tag_read.dart';
import '../scan/native_cover_maker.dart';
import '../scan/native_tag_reader.dart';
import '../scan/scan_writer.dart';
import '../scan/track_row_builder.dart';
import 'cloud_accounts_query.dart';
import 'cloud_cover_redo.dart';
import 'cloud_sidecars.dart';
import 'range_tags/folder_cover_pass.dart';
import 'range_tags/range_tag_reader.dart';

final _log = Logger('library.cloud.enrich_runner');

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

/// Saved remote references need tags even after their folder is removed.
Future<List<Track>> pendingTracks(
  AppDatabase db,
  int id, {
  int after = 0,
  int limit = 128,
  int? through,
  bool covers = true,
  bool includePresent = true,
}) async {
  const predicate = CustomExpression<bool>(cloudTagsStaleSql);
  return (db.select(db.tracks)
        ..where(
          (t) =>
              t.sourceId.equals(id) &
              t.id.isBiggerThanValue(after) &
              (through == null
                  ? const Constant(true)
                  : t.id.isSmallerOrEqualValue(through)) &
              ((t.status.equals('remote') &
                      t.inLibrary.equals(1) &
                      (covers
                          ? predicate |
                                (t.coverKey.isNotNull() &
                                    t.coverScanVersion.isSmallerThanValue(
                                      cloudCoverVersion,
                                    ))
                          : predicate)) |
                  (Constant(includePresent) &
                      t.status.equals('present') &
                      (covers
                          ? predicate |
                                t.coverScanVersion.isSmallerThanValue(
                                  cloudCoverVersion,
                                )
                          : predicate))),
        )
        ..orderBy([(t) => OrderingTerm.asc(t.id)])
        ..limit(limit))
      .get();
}

/// The cover of a mirrored file, its colours stored.
ExtractFolderCover _coverExtractor(
  AppDatabase db,
  String cacheDir,
  CoverMaker maker,
) => (path, {required sidecars}) async {
  final results = await maker.extract(
    cacheDir: cacheDir,
    items: [(trackId: 0, path: path)],
    sidecars: sidecars,
  );
  final result = results.single;
  if (result.cacheFailure || result.error?.transient == true) {
    throw const SourceError(SourceErrorKind.protocol);
  }
  final key = result.key;
  final colors = result.colors;
  if (key != null &&
      key.isNotEmpty &&
      colors != null &&
      colors.palette.isNotEmpty) {
    await upsertCoverColors(
      db,
      coverKey: key,
      seed: colors.seed,
      colors: colors.palette,
      version: media.coverColorsVersion,
      now: DateTime.now().millisecondsSinceEpoch,
    );
  }
  return key;
};

/// Gets the picture inside the file of a song left at [cloudCoverDeferred],
/// for its first play. A source that does not answer leaves it for the next
/// one.
Future<void> fetchDeferredCover(
  AppDatabase db,
  RangeReadProvider provider,
  Directory cache,
  String uid,
  int trackId,
  CancelToken cancel, {
  ExtractFolderCover? extract,
}) async {
  final track =
      await (db.select(db.tracks)..where(
            (t) =>
                t.id.equals(trackId) &
                t.coverScanVersion.equals(cloudCoverDeferred),
          ))
          .getSingleOrNull();
  if (track == null || cancel.isCancelled) return;
  final pass = FolderCoverPass(
    CloudSidecars(),
    extract ?? _coverExtractor(db, cache.path, const RustCoverMaker()),
  );
  final result =
      await RangeTagReader<Null>(
        provider,
        cache,
        uid,
        (paths) async => {for (final path in paths) path: null},
        covers: pass,
        smallPictures: false,
      ).read(
        [
          RemoteEntry(
            locator: track.locator,
            name: track.locator.split('/').last,
            size: track.sizeBytes,
          ),
        ],
        cancel: cancel,
        isolateSingleFailure: true,
      );
  final failure = result.failures[track.locator];
  if (cancel.isCancelled ||
      failure == RangeTagFailure.source ||
      failure == RangeTagFailure.notFound) {
    return;
  }
  // Without a picture the small one stays.
  await db.customUpdate(
    'UPDATE tracks SET cover_key=coalesce(?,cover_key),cover_scan_version=?,'
    'cover_error=NULL '
    'WHERE id=? AND locator=? AND revision IS ? AND cover_scan_version=?',
    variables: [
      Variable<String>(pass.coverFor(track.locator)),
      Variable(cloudCoverVersion),
      Variable(track.id),
      Variable(track.locator),
      Variable<String>(track.revision),
      Variable(cloudCoverDeferred),
    ],
    updates: {db.tracks},
  );
}

/// Start beyond the last failed file, then wrap once to retry older work.
class EnrichRetry {
  int _lastFailure = 0;
}

class EnrichRunner {
  EnrichRunner(
    this.db,
    ReadCloudTags reader, {
    this.covers,
    this.readRules,
    this.runLibraryPasses,
  }) : read = reader,
       ranged = null;

  EnrichRunner.ranged(
    this.db,
    RangeReadProvider provider,
    Directory cache, {
    DecodeTags<TagRead>? decode,
    ExtractFolderCover? extract,
    CoverMaker? coverMaker,
    this.readRules,
    this.runLibraryPasses,
  }) : read = null,
       covers = null,
       ranged = (
         provider: provider,
         cache: cache,
         decode: decode,
         extract: extract,
         coverMaker: coverMaker ?? const RustCoverMaker(),
       );

  final ({
    RangeReadProvider provider,
    Directory cache,
    DecodeTags<TagRead>? decode,
    ExtractFolderCover? extract,
    CoverMaker coverMaker,
  })?
  ranged;
  final AppDatabase db;
  final ReadCloudTags? read;
  final CloudCoverRedo? covers;
  final LibraryReadRules Function()? readRules;
  final Future<void> Function(Set<String> baseTitleKeys)? runLibraryPasses;
  final _retry = EnrichRetry();

  Future<int> run(
    String uid,
    CancelToken cancel, {
    int workers = 4,
    EnrichRetry? retry,
    void Function(int done)? progress,
  }) async {
    final account = await CloudAccountsQuery(db).live(uid);
    final source = account.source;
    final folders = await liveRemoteLibraryFolders(db, source.id);
    final includePresent = folders.isNotEmpty;
    RangeTagReader<TagRead>? ranges;
    if (ranged case final config?) {
      final roots = LibraryFolders(folders.map((f) => f.folderKey));
      final stored = readCursor(account.mount.scanCursor, roots)?.caps;
      if (!(await config.provider.capabilities(
        cancel,
        stored: stored,
      )).rangeReads) {
        return 0;
      }
      final index = CloudSidecars();
      final covers = FolderCoverPass(
        index,
        config.extract ??
            _coverExtractor(db, config.cache.path, config.coverMaker),
      );
      ranges = RangeTagReader(
        config.provider,
        config.cache,
        uid,
        config.decode ??
            (paths) async {
              final decoded = await const RustTagReader().read(paths);
              return {for (final item in decoded) item.path: item};
            },
        covers: covers,
      );
    }
    final position = retry ?? _retry;
    final start = position._lastFailure;
    position._lastFailure = 0;
    var after = start, done = 0;
    int? through;
    LibraryReadRules? cachedRules;
    LibraryReadRules? activeRules() => cachedRules ??= readRules?.call();
    final affectedBaseTitles = <String>{};
    try {
      while (!cancel.isCancelled) {
        final page = await pendingTracks(
          db,
          source.id,
          after: after,
          through: through,
          includePresent: includePresent,
          covers: covers != null || ranges != null,
          limit: ranges == null ? 128 : writeBatchRows,
        );
        if (page.isEmpty) {
          if (through != null || start == 0) break;
          through = start;
          after = 0;
          continue;
        }
        after = page.last.id;
        if (ranges != null) {
          try {
            final watch = Stopwatch()..start();
            final bytes = ranges.bytesRead;
            final count = await _rangePage(
              source,
              page,
              ranges,
              cancel,
              position,
              activeRules,
              affectedBaseTitles,
            );
            // Not printed by a release build: for measuring on a device.
            _log.info(
              'cloud page: $count of ${page.length} songs in '
              '${(watch.elapsedMilliseconds / 1000).toStringAsFixed(1)} s, '
              '${(ranges.bytesRead - bytes) ~/ 1024} KB',
            );
            done += count;
            if (count > 0) progress?.call(done);
          } catch (e) {
            // Songs that never answer must not hold back the ones after them.
            if (e is SourceError && unanswered(e)) {
              position._lastFailure = page.last.id;
            }
            cancel.cancel();
            rethrow;
          }
          continue;
        }
        var next = 0;
        Object? failure;
        StackTrace? trace;
        Future<void> worker() async {
          while (!cancel.isCancelled && next < page.length) {
            final track = page[next++];
            try {
              if (cloudTagsStale(
                track.tagsVersion,
                track.bitrate,
                track.locator,
              )) {
                final tags = await read!(track, cancel);
                if (cancel.isCancelled || tags.error?.transient == true) {
                  continue;
                }
                if (!await _commit(
                  source,
                  track,
                  tags,
                  cancel,
                  activeRules(),
                  affectedBaseTitles,
                )) {
                  continue;
                }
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
              if (e is SourceError && fileScoped(e)) {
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
    } finally {
      if (affectedBaseTitles.isNotEmpty) {
        final run = runLibraryPasses;
        if (run != null) {
          try {
            await run(affectedBaseTitles);
          } on Exception catch (e) {
            _log.warning('album grouping pass failed (${e.runtimeType})');
          }
        }
      }
    }
    return done;
  }

  Future<bool> _commit(
    Source source,
    Track track,
    TagRead tags,
    CancelToken cancel,
    LibraryReadRules? rules,
    Set<String> affectedBaseTitles,
  ) => db.transaction(() async {
    final current = await (db.select(
      db.tracks,
    )..where((t) => t.id.equals(track.id))).getSingleOrNull();
    if (cancel.isCancelled ||
        current == null ||
        current.status != track.status ||
        (current.status == 'remote' && current.inLibrary != 1) ||
        current.locator != track.locator ||
        current.revision != track.revision) {
      return false;
    }
    final out = await writeBatch(db, source.id, [
      PendingSnapshotWrite(
        _pending(source, current, tags, hasDetails: true, rules: rules),
      ),
    ], statusPolicy: SnapshotStatusPolicy.remoteRef);
    if (out.sourceGone) return false;
    if (current.albumBaseTitleKey case final oldKey?) {
      affectedBaseTitles.add(oldKey);
    }
    if (out.albumBaseTitleKeys.single case final newKey?) {
      affectedBaseTitles.add(newKey);
    }
    return true;
  });

  PendingTrackSnapshot _pending(
    Source source,
    Track track,
    TagRead tags, {
    required bool hasDetails,
    LibraryReadRules? rules,
    LrcMatch? lrc,
  }) => PendingTrackSnapshot(
    lrc: lrc,
    // A blank tag keeps the names of the row, not the file name: a listing may
    // have given them, and it never names a read row again.
    standIn: listedFields(
      title: track.title == fileStemOf(track.locator) ? null : track.title,
      artist: track.artist,
      durationMs: track.durationMs,
    ),
    sourceId: source.id,
    sourceUid: source.uid,
    locator: track.locator,
    relPath: track.relPath,
    mtimeMs: track.mtimeMs,
    sizeBytes: track.sizeBytes,
    revision: track.revision,
    read: tags,
    now: DateTime.now().millisecondsSinceEpoch,
    readRules: rules,
    tagsVersion: cloudTagsVersion,
    stored: StoredTrackRow(
      id: track.id,
      locator: track.locator,
      status: track.status,
      revision: track.revision,
      hasDetails: hasDetails,
    ),
  );

  Future<int> _rangePage(
    Source source,
    List<Track> page,
    RangeTagReader<TagRead> ranges,
    CancelToken cancel,
    EnrichRetry retry,
    LibraryReadRules? Function() activeRules,
    Set<String> affectedBaseTitles,
  ) async {
    final ids = page.map((t) => t.id).toList();
    final details = {
      for (final d in await (db.select(
        db.trackDetails,
      )..where((d) => d.trackId.isIn(ids))).get())
        d.trackId: d,
    };
    final pass = ranges.covers!;
    for (final detail in details.values) {
      if (detail.coverSrc case final ref?) {
        final path = CloudSidecars.coverPath(ref);
        pass.index.add(RemoteEntry(locator: path, name: path.split('/').last));
      }
    }
    final result = await ranges.read(
      [
        for (final t in page)
          RemoteEntry(
            locator: t.locator,
            name: t.locator.split('/').last,
            size: t.sizeBytes,
          ),
      ],
      cancel: cancel,
      isolateSingleFailure: true,
    );
    return db.transaction(() async {
      final current = {
        for (final t in await (db.select(
          db.tracks,
        )..where((t) => t.id.isIn(ids))).get())
          t.id: t,
      };
      final writes = <WriteItem>[];
      final artwork = <int, String?>{};
      final keptCoverVersion = <int>[];
      final small = <int, String?>{};
      final waiting = <int>[];
      final pageBaseTitles = <String>{};
      var count = 0;
      final skipped = <String, int>{};
      for (final track in page) {
        final path = track.locator;
        final now = current[track.id];
        if (now == null ||
            now.status != track.status ||
            now.locator != path ||
            now.revision != track.revision ||
            (now.status == 'remote' && now.inLibrary != 1)) {
          continue;
        }
        final failure = result.failures[path];
        if (failure == RangeTagFailure.notFound &&
            now.status == 'remote' &&
            now.inLibrary == 1 &&
            !cloudTagsStale(now.tagsVersion, now.bitrate, now.locator) &&
            now.coverScanVersion < cloudCoverVersion) {
          keptCoverVersion.add(track.id);
          count++;
          continue;
        }
        if (failure == RangeTagFailure.source ||
            failure == RangeTagFailure.noRange ||
            failure == RangeTagFailure.notFound) {
          if (track.id > retry._lastFailure) retry._lastFailure = track.id;
          final error = result.errors[path];
          final why = error == null
              ? failure!.name
              : '${error.kind.name} ${error.statusCode ?? '-'}';
          skipped[why] = (skipped[why] ?? 0) + 1;
          continue;
        }
        if (cloudTagsStale(now.tagsVersion, now.bitrate, now.locator)) {
          final tags =
              result.tags[path] ??
              TagRead(
                path: path,
                error: NativeFailure(kind: failure!.name, transient: false),
              );
          if (tags.error?.transient == true) continue;
          final detail = details[track.id];
          final lyric = detail?.lrcLocator;
          if (now.albumBaseTitleKey case final oldKey?) {
            pageBaseTitles.add(oldKey);
          }
          writes.add(
            PendingSnapshotWrite(
              _pending(
                source,
                now,
                tags,
                hasDetails: detail != null,
                rules: activeRules(),
                lrc: lyric == null
                    ? null
                    : LrcMatch(
                        locator: lyric,
                        revision: detail!.lrcRevision ?? '',
                      ),
              ),
            ),
          );
        }
        if (now.coverScanVersion < cloudCoverVersion) {
          if (result.coverPending.contains(path)) {
            const why = 'picture unanswered';
            skipped[why] = (skipped[why] ?? 0) + 1;
            // No later pass reads a saved song without a cover again, so it
            // waits for its play.
            if (now.status == 'remote' && now.coverKey == null) {
              waiting.add(track.id);
            }
          } else if (!pass.isSmall(path)) {
            artwork[track.id] = pass.coverFor(path);
          } else if (now.coverKey != null && now.coverScanVersion > 0) {
            // A picture stored by an earlier pass stays: it is not a small
            // one. At 0 it is gone or of an older file.
            keptCoverVersion.add(track.id);
          } else {
            small[track.id] = pass.coverFor(path);
          }
        }
        count++;
      }
      if (cancel.isCancelled) return 0;
      if (skipped.isNotEmpty) {
        // Counts, kinds and codes only: never a name or a locator.
        _log.warning(
          'cloud songs skipped: '
          '${skipped.entries.map((e) => '${e.value} ${e.key}').join(', ')}',
        );
      }
      final out = await writeBatch(
        db,
        source.id,
        writes,
        statusPolicy: SnapshotStatusPolicy.remoteRef,
      );
      if (out.sourceGone) return 0;
      for (final key in out.albumBaseTitleKeys) {
        if (key != null) pageBaseTitles.add(key);
      }
      affectedBaseTitles.addAll(pageBaseTitles);
      await db.batch((batch) {
        for (final e in artwork.entries) {
          // A file without a picture keeps the source's small one, and does
          // not have it asked again.
          batch.customStatement(
            'UPDATE tracks SET '
            'cover_key=CASE WHEN ? IS NULL AND cover_scan_version=? '
            'THEN cover_key ELSE ? END,'
            'cover_scan_version=CASE WHEN ? IS NULL AND cover_scan_version=? '
            'THEN ? ELSE ? END,cover_error=NULL WHERE id=?',
            [
              e.value,
              cloudThumbnailBeforePass,
              e.value,
              e.value,
              cloudThumbnailBeforePass,
              cloudThumbnailAsked,
              cloudCoverVersion,
              e.key,
            ],
          );
        }
        for (final e in small.entries) {
          batch.customStatement(
            'UPDATE tracks SET cover_key=?,cover_scan_version=?,'
            'cover_error=NULL WHERE id=?',
            [e.value, cloudCoverDeferred, e.key],
          );
        }
        for (final id in waiting) {
          batch.customStatement(
            'UPDATE tracks SET cover_scan_version=? WHERE id=?',
            [cloudCoverDeferred, id],
          );
        }
        for (final id in keptCoverVersion) {
          batch.customStatement(
            'UPDATE tracks SET cover_scan_version=?,cover_error=NULL WHERE id=?',
            [cloudCoverVersion, id],
          );
        }
      });
      if (artwork.isNotEmpty ||
          small.isNotEmpty ||
          keptCoverVersion.isNotEmpty) {
        db.notifyUpdates({TableUpdate.onTable(db.tracks)});
      }
      return count;
    });
  }
}
