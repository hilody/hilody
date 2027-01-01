import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../database/state/database_providers.dart';
import '../../foundation/undo_break.dart';
import '../../library/state/scan/album_grouping_settings.dart';
import '../../library/state/scan/read_rules_settings.dart';
import '../../platform/domain/document_picker.dart';
import '../../platform/state/document_picker_provider.dart';
import '../../platform/state/platform_providers.dart';
import '../data/backup_copy.dart';
import '../data/backup_file_reader.dart';
import '../data/import/backup_importer.dart';
import '../domain/backup_format.dart';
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
  const BackupImportFinished(this.result, this.summary);

  final BackupImportResult result;
  final BackupSummary summary;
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
  Future<void> _chain = Future.value();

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
    Future<void> read() => _read(pick, picker, picked, cacheDir, limits);
    unawaited(undoBreak == 55 ? _chain = _chain.then((_) => read()) : read());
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
        if (undoBreak == 54) {
          await deleteBackupCopies(cacheDir, before: 1 << 62);
        }
        await deleteBackupCopy(copy);
        return;
      }
      final summary = await BackupFileReader(copy, limits: limits).inspect();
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
    if (undoBreak == 53) unawaited(Future(run));
  }

  /// Writes the file of [BackupImportReady] into the database. Does nothing in
  /// any other state, or while an export runs.
  Future<void> run() async {
    final ready = state;
    if (ready is! BackupImportReady) return;
    final work = ref.read(backupWorkProvider.notifier);
    if (!work.take(BackupWork.import) && undoBreak != 25) return;
    state = const BackupImportRunning();
    var result = const BackupImportResult(BackupImportStatus.failed);
    try {
      result = await importBackup(
        ref.read(appDatabaseProvider),
        BackupFileReader(ready.copy, limits: ref.read(backupLimitsProvider)),
        readRules: ref.read(currentReadRulesProvider),
        grouping: ref.read(currentAlbumGroupingProvider),
        androidStorage: Platform.isAndroid,
      );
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
        : BackupImportFinished(result, ready.summary);
  }

  /// Forgets a picked or finished file. A running import goes on.
  void discard() {
    if (!ref.mounted ||
        (state is BackupImportRunning && undoBreak != 26) ||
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
