import 'package:logging/logging.dart';

import '../../../database/database.dart';
import '../../domain/scan/read_rules.dart';
import '../../domain/scan/scan_folder.dart';
import '../../domain/scan_status.dart';
import 'library_counts.dart';
import 'library_passes.dart';
import 'scan_cover_phase.dart';
import 'scan_folders.dart';
import 'scan_pipeline_types.dart';
import 'tag_pass.dart';

export 'scan_cover_phase.dart' show runCoverMisses;
export 'scan_pipeline_types.dart';

final _log = Logger('library.scan');

/// One scan of every enabled music folder: tag pass per folder, then the
/// cover pass over the folders that finished, then the library counts.
///
/// Never throws: database trouble ends the folder (or the cover pass) with
/// `io`, the first failure kind wins in [ScanOutcome.failureKind]. A folder
/// whose native call is stuck is skipped until [ScanSession.stuck] clears.
Future<ScanOutcome> runScanPass(
  ScanPipelineDeps d,
  ScanSession session,
  ScanHooks hooks, {
  bool full = false,
}) async {
  final out = ScanOutcome();
  d.source.beginScan();
  // Covers that failed earlier in this run of the app get another try too.
  if (session.retryUnreadable) session.coverSkip.clear();
  try {
    hooks.onStatus(
      const ScanRunning(phase: ScanPhase.listing, done: 0, total: 0),
    );
    final folders = await liveScanFolders(d.db);
    if (folders.isEmpty) {
      await _applyDuplicateHiding(d, hooks);
      if (hooks.shouldStop()) return out..stopped = true;
      out.counts = await countsForFinished(d.db);
      return out;
    }
    final perms = await d.permissions.status();
    if (perms.audioBlocked) {
      return out..failureKind = 'permission';
    }
    final finished = <int>{};
    final affectedBaseTitles = <String>{};
    var doneBefore = 0;
    var totalBefore = 0;
    try {
      for (final folder in folders) {
        if (hooks.shouldStop()) break;
        if (session.stuck.contains(folder.root)) {
          _log.warning('${folder.root}: skipped, a native call is still stuck');
          out.failureKind ??= 'native_timeout';
          continue;
        }
        var folderTotal = 0;
        try {
          final result = await _scanFolder(d, session, hooks, folder, full, (
            done,
            total,
          ) {
            folderTotal = total;
            hooks.onStatus(
              ScanRunning(
                phase: ScanPhase.tags,
                done: doneBefore + done,
                total: totalBefore + total,
              ),
            );
          });
          out.added += result.report.added;
          affectedBaseTitles.addAll(result.affectedAlbumBaseTitles);
          final r = result.report;
          // A suspect root (empty, with rows kept) is a drive that is gone
          // for all the app can tell, unless the scan rules or a locked
          // folder below explain why it is empty.
          final emptied =
              r.rootSuspect && r.ruleOut == 0 && r.unreadableDirs.isEmpty;
          if (r.unreachable || emptied) out.unreachable.add(folder.root);
          out.unreachable.addAll(r.unreadableDirs);
          out.skipped += r.transientSkipped - r.uncountedSkipped;
          if (r.added + r.updated + r.missingMarked > 0) {
            // A copy that went missing may have been the shown one.
            await _applyDuplicateHiding(d, hooks);
          }
          if (result.nativeStuck) {
            session.stuck.add(folder.root);
            final pending = result.pendingNative;
            if (pending != null) {
              out.pending.add((key: folder.root, future: pending));
            }
            out.failureKind ??= 'native_timeout';
          }
          out.failureKind ??= result.failureKind;
          if (result.readEveryRow) await _noteReadRulesApplied(d, folder);
          if (result.finished) {
            finished.add(folder.sourceId);
            doneBefore += folderTotal;
            totalBefore += folderTotal;
          }
        } on Object catch (e, st) {
          _log.severe('${folder.root}: scan failed', e, st);
          out.failureKind ??= 'io';
        }
      }
      await _applyDuplicateHiding(d, hooks);
    } finally {
      if (affectedBaseTitles.isNotEmpty) {
        await _runLibraryPasses(d, affectedBaseTitles);
      }
    }
    if (hooks.shouldStop()) return out..stopped = true;
    if (finished.isNotEmpty) {
      await runCoverPhase(d, session, hooks, out, perms, finished);
      if (hooks.shouldStop()) return out..stopped = true;
    }
    if (out.failureKind == null) out.counts = await countsForFinished(d.db);
  } on Object catch (e, st) {
    _log.severe('scan pass failed', e, st);
    out.failureKind ??= 'io';
  }
  return out;
}

/// Rows were added, changed or removed: show one copy per file name again
/// (a no-op while the setting is off). Skipped when the app is closing.
Future<void> _applyDuplicateHiding(ScanPipelineDeps d, ScanHooks hooks) async {
  final apply = d.applyDuplicateHiding;
  if (apply == null || hooks.shouldStop()) return;
  try {
    await apply();
  } on Object catch (e, st) {
    _log.warning('duplicate hiding failed', e, st);
  }
}

/// Runs post-scan library passes (album resolution) over [baseTitleKeys], even
/// when the scan stopped mid-way, before `countsForFinished`.
Future<void> _runLibraryPasses(
  ScanPipelineDeps d,
  Set<String> baseTitleKeys,
) async {
  try {
    final runner = d.runLibraryPasses;
    if (runner != null) {
      await runner(baseTitleKeys);
    } else {
      await runLibraryPasses(
        d.db,
        grouping: d.albumGrouping,
        baseTitleKeys: baseTitleKeys,
        yielder: d.yielder,
      );
    }
  } on Object catch (e, st) {
    _log.warning('library passes failed', e, st);
  }
}

Future<FolderTagResult> _scanFolder(
  ScanPipelineDeps d,
  ScanSession session,
  ScanHooks hooks,
  ScanFolder folder,
  bool full,
  void Function(int done, int total) onProgress,
) async {
  final excluded = (await excludedFolderKeys(d.db, folder.sourceId)).toSet();
  // Built before the listing: it remembers the mounts the folder sat on.
  final presence = d.source.presenceCheck((root: folder.root));
  final rules = d.rules;
  // A folder last read with other read rules is read in full again.
  final appliedFingerprint =
      d.readRulesApplied[folder.sourceUid] ??
      LibraryReadRules.defaults.fingerprint;
  final readInFull = full || appliedFingerprint != d.readRules.fingerprint;
  // Format and size rules run here, after the listing and in one place, so
  // both platforms share them and `ruleOut` keeps the empty-root guard.
  final listing = rules.applyTo(
    await d.source.list(
      (root: folder.root),
      excludedKeys: excluded,
      skipShorterThanMs: rules.minDurationMs,
      respectNomedia: rules.respectNomedia,
    ),
  );
  return runTagPass(
    folder,
    listing,
    TagPassDeps(
      db: d.db,
      reader: d.reader,
      now: d.now,
      shouldStop: hooks.shouldStop,
      onProgress: onProgress,
      tagTimeout: d.tagTimeout,
      skipShorterThanMs: rules.minDurationMs,
      shortMemo: session.shortMemo,
      yielder: d.yielder,
      rootStillThere: presence,
      readRules: d.readRules,
    ),
    full: readInFull,
    retryErrors: session.retryUnreadable,
  );
}

/// Tells the caller that [folder] was read with this pass's read rules. A
/// failed write is only logged: the next pass reads the folder again.
Future<void> _noteReadRulesApplied(
  ScanPipelineDeps d,
  ScanFolder folder,
) async {
  final note = d.onReadRulesApplied;
  if (note == null) return;
  try {
    await note(folder.sourceUid, d.readRules.fingerprint);
  } on Object catch (e, st) {
    _log.warning('${folder.root}: could not record the read rules', e, st);
  }
}
