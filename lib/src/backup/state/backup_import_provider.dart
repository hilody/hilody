import '../../foundation/undo_break.dart';

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../ai/state/ai_skill_providers.dart';
import '../../database/state/database_providers.dart';
import '../../library/state/custom_cover_providers.dart';
import '../../library/state/scan/album_grouping_settings.dart';
import '../../library/state/scan/read_rules_settings.dart';
import '../../library/state/scan_providers.dart';
import '../../platform/domain/document_picker.dart';
import '../../platform/state/document_picker_provider.dart';
import '../../platform/state/platform_providers.dart';
import '../../platform/state/settings_providers.dart';
import '../data/backup_copy.dart';
import '../data/backup_file_reader.dart';
import '../data/import/backup_importer.dart';
import '../data/import/import_extras.dart';
import '../domain/backup_extras.dart';
import '../domain/backup_format.dart';
import '../domain/backup_guides.dart';
import '../domain/backup_import.dart';
import 'backup_export_provider.dart' show backupLimitsProvider;
import 'backup_work_provider.dart';

final _log = Logger('backup.import');

sealed class BackupImportState {
  const BackupImportState();
}

/// Nothing picked.
final class BackupImportIdle extends BackupImportState {
  const BackupImportIdle();
}

final class BackupImportReading extends BackupImportState {
  const BackupImportReading(this.name);

  final String name;
}

/// Why the picked file cannot be imported.
enum BackupFileError {
  damaged,
  newer,
  tooLarge,
  unreadable,
  notBackup,

  /// The file dialog did not open: no file was picked.
  noDialog,
}

final class BackupImportRejected extends BackupImportState {
  const BackupImportRejected(this.error);

  final BackupFileError error;
}

/// The file was read and nothing was written yet.
final class BackupImportReady extends BackupImportState {
  const BackupImportReady({
    required this.copy,
    required this.name,
    required this.bytes,
    required this.summary,
    this.failed = false,
  });

  /// The app's own copy of the picked file.
  final File copy;
  final String name;
  final int bytes;
  final BackupSummary summary;

  /// An import of it failed and changed nothing.
  final bool failed;
}

final class BackupImportRunning extends BackupImportState {
  const BackupImportRunning();
}

/// Done, nothing new or partly done.
final class BackupImportFinished extends BackupImportState {
  const BackupImportFinished(
    this.result,
    this.summary, [
    this.extras = const BackupExtras(),
  ]);

  final BackupImportResult result;
  final BackupSummary summary;

  /// What came after the library: covers, settings, guides.
  final BackupExtras extras;
}

/// The one import of the app: it lives here, not in the page, so leaving the
/// page does not stop it.
final backupImportProvider =
    NotifierProvider<BackupImportNotifier, BackupImportState>(
      BackupImportNotifier.new,
    );

class BackupImportNotifier extends Notifier<BackupImportState> {
  bool _picking = false;

  /// Grows with every pick and discard; a read that is behind is dropped.
  int _pick = 0;

  /// How long reading the picked file took.
  int _readMs = 0;

  @override
  BackupImportState build() => const BackupImportIdle();

  /// Asks for a file and starts reading it. True once there is something to
  /// show: a file being read, or a dialog that failed. False when the dialog
  /// was cancelled or an import runs.
  Future<bool> pick(DocumentFilter filter) async {
    if (_picking || state is BackupImportRunning) return false;
    _picking = true;
    final picker = ref.read(documentPickerProvider);
    final cacheDir = ref.read(appPathsProvider).cacheDir;
    final limits = ref.read(backupLimitsProvider);
    final PickedDocument? doc;
    try {
      doc = await picker.openDocument(filter);
    } on DocumentPickerException catch (e) {
      // Another dialog of the app is open: nothing to report.
      if (e.failure == DocumentPickerFailure.busy || !ref.mounted) return false;
      _log.warning('backup open dialog failed: ${e.failure.name}');
      state = const BackupImportRejected(BackupFileError.noDialog);
      return true;
    } finally {
      _picking = false;
    }
    if (doc == null || !ref.mounted) return false;
    final pick = ++_pick;
    final picked = doc;
    state = BackupImportReading(doc.name);
    unawaited(_read(pick, picker, picked, cacheDir, limits));
    return true;
  }

  Future<void> _read(
    int pick,
    DocumentPicker picker,
    PickedDocument doc,
    Directory cacheDir,
    BackupLimits limits,
  ) async {
    bool current() => ref.mounted && pick == _pick;
    BackupImportState next;
    File? copy;
    try {
      copy = await copyBackup(picker, doc, cacheDir, limits: limits);
      if (!current()) {
        await deleteBackupCopy(copy);
        return;
      }
      final watch = clock.stopwatch()..start();
      final summary = await BackupFileReader(copy, limits: limits).inspect();
      _readMs = watch.elapsedMilliseconds;
      next = BackupImportReady(
        copy: copy,
        name: doc.name,
        bytes: await copy.length(),
        summary: summary,
      );
    } on Object catch (e) {
      // The type only: a message may hold a path or text of the file.
      _log.warning(
        'backup not read: ${e is BackupException ? e : e.runtimeType}',
      );
      next = BackupImportRejected(_fileError(e));
      if (copy != null) await deleteBackupCopy(copy);
    }
    if (current()) {
      state = next;
    } else if (next is BackupImportReady) {
      await deleteBackupCopy(next.copy);
    }
  }

  /// Writes the file of [BackupImportReady] into the database. Does nothing in
  /// any other state, or while an export runs. The settings of the file
  /// replace this device's when [useSettings]; its AI instructions, prompts and
  /// skills are added only when [useGuides].
  Future<void> run({bool useSettings = true, bool useGuides = false}) async {
    final ready = state;
    if (ready is! BackupImportReady) return;
    final work = ref.read(backupWorkProvider.notifier);
    if (ref.read(backupWorkProvider) == BackupWork.export) return;
    state = const BackupImportRunning();
    if (work.retrying case final retry?) await retry;
    if (!ref.mounted) return;
    if (!work.take(BackupWork.import)) {
      state = ready;
      return;
    }
    var result = const BackupImportResult(BackupImportStatus.failed);
    var extras = const BackupExtras();
    try {
      // Read before the first await: the ref is not used after it.
      final db = ref.read(appDatabaseProvider);
      final reader = BackupFileReader(
        ready.copy,
        limits: ref.read(backupLimitsProvider),
      );
      final settings = ref.read(settingsStoreProvider);
      final covers = ref.read(customCoverControllerProvider);
      final skills = ref.read(aiSkillStoreProvider);
      final albums = ref.read(albumGroupingRunnerProvider);
      final tempDir = ref.read(appPathsProvider).cacheDir;
      result = await importBackup(
        db,
        reader,
        settings: ref.read(settingsStoreProvider),
        readRules: ref.read(currentReadRulesProvider),
        grouping: ref.read(currentAlbumGroupingProvider),
        androidStorage: Platform.isAndroid,
        regroup: (titles) => albums.run(baseTitleKeys: titles),
        cloudFolders: useSettings,
      );
      final extrasWatch = clock.stopwatch()..start();
      if (result.status != BackupImportStatus.failed) {
        extras = await importExtras(
          db,
          reader,
          summary: ready.summary,
          settings: settings,
          useSettings: useSettings,
          guides: useGuides
              ? BackupGuides.from(ready.summary.guideLines)
              : null,
          covers: covers,
          skills: skills,
          tempDir: tempDir,
          // Read only when a scan setting changed.
          rescan: () {
            if (ref.mounted) {
              unawaited(ref.read(libraryScanCommandsProvider).rescan());
            }
          },
        );
      }
<<<<<<< 1910d9d7cea72f099c5f59a7138c256439864881
      // Numbers only: nothing of the file. A step that held the one database
      // connection too long shows in a release build too.
      final slowest = max(result.ms.library, result.ms.slowestPlays);
      _log.log(
        slowest > 3000 ? Level.WARNING : Level.INFO,
        'import ms: read=$_readMs library=${result.ms.library} '
        'slowest_plays=${result.ms.slowestPlays} '
        'after=${result.ms.after + extrasWatch.elapsedMilliseconds}',
      );
||||||| c30272736
      // Numbers only: nothing of the file.
      _log.info(
        'import ms: read=$_readMs library=${result.ms.library} '
        'slowest_plays=${result.ms.slowestPlays} '
        'after=${result.ms.after + extrasWatch.elapsedMilliseconds}',
      );
=======
      // Numbers only: nothing of the file.
      if (undoBreak != 54)
        _log.info(
          'import ms: read=$_readMs library=${result.ms.library} '
          'slowest_plays=${result.ms.slowestPlays} '
          'after=${result.ms.after + extrasWatch.elapsedMilliseconds}',
        );
>>>>>>> c1dff4b6902fe67b58c96a72e117b8eee0abb66d
    } on Object catch (e, stack) {
      _log.severe('backup import failed: ${e.runtimeType}', null, stack);
    } finally {
      work.release();
    }
    if (!ref.mounted) return;
    final failed = result.status == BackupImportStatus.failed;
    // The database failed, not the file: the same copy can be tried again.
    if (failed && result.error == null) {
      state = BackupImportReady(
        copy: ready.copy,
        name: ready.name,
        bytes: ready.bytes,
        summary: ready.summary,
        failed: true,
      );
      return;
    }
    unawaited(deleteBackupCopy(ready.copy));
    state = failed
        ? BackupImportRejected(_fileError(result.error!))
        : BackupImportFinished(result, ready.summary, extras);
  }

  /// Forgets a picked or finished file. A running import goes on.
  void discard() {
    if (!ref.mounted ||
        state is BackupImportRunning ||
        state is BackupImportIdle) {
      return;
    }
    _pick++;
    if (state case BackupImportReady(:final copy)) {
      unawaited(deleteBackupCopy(copy));
    }
    state = const BackupImportIdle();
  }

  static BackupFileError _fileError(Object error) => switch (error) {
    BackupDamaged() => BackupFileError.damaged,
    BackupNewerVersion() => BackupFileError.newer,
    BackupTooLarge() => BackupFileError.tooLarge,
    BackupNotBackup() => BackupFileError.notBackup,
    _ => BackupFileError.unreadable,
  };
}
