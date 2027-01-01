import 'dart:async';

import '../../foundation/undo_break.dart';

import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../database/state/database_providers.dart';
import '../../foundation/app_version.dart';
import '../../foundation/disk_full.dart';
import '../../foundation/result.dart';
import '../../library/data/custom_cover_store.dart' show customCoversDirName;
import '../../platform/domain/document_picker.dart';
import '../../platform/state/document_picker_provider.dart';
import '../../platform/state/platform_providers.dart';
import '../../platform/state/settings_providers.dart';
import '../data/backup_counts.dart';
import '../data/backup_exporter.dart';
import '../domain/backup_format.dart';
import 'backup_work_provider.dart';

final _log = Logger('backup.export');

/// The sizes an export may not pass; a test lowers them.
final backupLimitsProvider = Provider((ref) => const BackupLimits());

/// The numbers next to the boxes of the export page.
final backupCountsProvider = FutureProvider.autoDispose<BackupCounts>(
  (ref) => countBackup(ref.watch(appDatabaseProvider)),
  // A failed count is shown as such, not retried for ever.
  retry: (_, _) => null,
);

sealed class BackupExportState {
  const BackupExportState();
}

/// Nothing running: the form.
final class BackupExportIdle extends BackupExportState {
  const BackupExportIdle();
}

final class BackupExportRunning extends BackupExportState {
  const BackupExportRunning({required this.cancellable});

  /// False once the copy into the chosen place has begun.
  final bool cancellable;
}

final class BackupExportSaved extends BackupExportState {
  const BackupExportSaved(this.name, this.bytes, {this.dropped = 0});

  final String name;
  final int bytes;

  /// Items left out because they could not be read.
  final int dropped;
}

enum BackupExportError {
  /// Nothing to do with the chosen place.
  failed,

  /// The chosen place could not be written.
  write,
  noSpace,

  /// The chosen document is damaged and is still there: it could not be
  /// deleted, or it was the user's before this export.
  broken,
  tooLarge,
}

final class BackupExportFailed extends BackupExportState {
  const BackupExportFailed(this.error, {this.file});

  final BackupExportError error;

  /// The document to delete by hand, for [BackupExportError.broken].
  final String? file;
}

/// The one export of the app: it lives here, not in the page, so leaving the
/// page neither stops it nor lets a second one start.
final backupExportProvider =
    NotifierProvider<BackupExportNotifier, BackupExportState>(
      BackupExportNotifier.new,
    );

class BackupExportNotifier extends Notifier<BackupExportState> {
  bool _busy = false;
  bool _cancelled = false;

  /// Ends the wait for the app's own write when the export is cancelled.
  Completer<void>? _waiting;

  @override
  BackupExportState build() => const BackupExportIdle();

  /// Stops the export, unless the copy into the chosen place has begun.
  void cancel() {
    if (state case BackupExportRunning(cancellable: true)) {
      _cancelled = true;
      _waiting?.complete();
      _waiting = null;
    }
  }

  /// Back to the form after a finished export.
  void reset() {
    if (ref.mounted && !_busy) state = const BackupExportIdle();
  }

  /// Asks where to save, writes the picked parts to a temporary file, copies
  /// that there and ends in [BackupExportSaved] once it read back equal. Does
  /// nothing while another export or an import runs.
  ///
  /// [confirmReplace] is asked before an existing file is replaced.
  Future<void> start(
    Set<BackupChoice> choices, {
    required DocumentFilter filter,
    required Future<bool> Function(String name) confirmReplace,
  }) async {
    if (_busy || choices.isEmpty) return;
    final work = ref.read(backupWorkProvider.notifier);
    _busy = true;
    _cancelled = false;
    if (work.retrying case final retry? when undoBreak != 20) {
      if (undoBreak != 25) {
        state = const BackupExportRunning(cancellable: true);
      }
      final stop = _waiting = Completer<void>();
      await Future.any([retry, stop.future]);
      _waiting = null;
    }
    if (!ref.mounted || _cancelled || !work.take(BackupWork.export)) {
      _busy = false;
      if (state is BackupExportRunning) _show(const BackupExportIdle());
      return;
    }
    // Clears an earlier ending; a wait stays shown as running.
    if (state is! BackupExportRunning) state = const BackupExportIdle();

    final picker = ref.read(documentPickerProvider);
    final db = ref.read(appDatabaseProvider);
    final limits = ref.read(backupLimitsProvider);
    final paths = ref.read(appPathsProvider);
    final settings = ref.read(settingsStoreProvider);
    final folder = Directory('${paths.cacheDir.path}/backup');
    final customCovers = Directory(
      '${paths.dataDir.path}/$customCoversDirName',
    );
    SaveTarget? target;
    BackupExportState end = const BackupExportIdle();
    // True once the bytes of the target may have changed.
    var writing = false;
    try {
      final date = clock.now().toIso8601String().substring(0, 10);
      final name = 'hilody-backup-$date.zip';
      // iOS asks for the place after the file exists.
      final export = picker.exportDocument;
      if (export == null) {
        final chosen = await picker.createDocument(
          suggestedName: name,
          filter: filter,
        );
        if (chosen == null) return;
        if (chosen.exists && !await confirmReplace(chosen.name)) return;
        target = chosen;
      }
      _show(const BackupExportRunning(cancellable: true));
      // A run that was killed leaves its file behind.
      await _delete(folder);
      await folder.create(recursive: true);
      final temporary = File('${folder.path}/$name');
      final result = await exportBackup(
        db,
        temporary,
        choices: choices,
        appVersion: appVersion,
        customCovers: customCovers,
        settings: settings,
        now: clock.now(),
        limits: limits,
        cancelled: () => _cancelled,
      );
      if (_cancelled) throw const BackupCancelled();
      _show(const BackupExportRunning(cancellable: false));
      final bytes = await temporary.length();
      if (export != null) {
        final saved = await export(name, await temporary.readAsBytes());
        if (saved != null) {
          end = BackupExportSaved(saved, bytes, dropped: result.dropped);
        }
      } else {
        writing = true;
        switch (await picker.writeFile(target!, temporary)) {
          case Ok():
            end = BackupExportSaved(
              target.name,
              bytes,
              dropped: result.dropped,
            );
          case Err(:final error):
            if (error == DocumentError.notOpened) writing = false;
            end = BackupExportFailed(
              error == DocumentError.noSpace
                  ? BackupExportError.noSpace
                  : BackupExportError.write,
            );
        }
      }
    } on BackupCancelled {
      // Back to the form.
    } on BackupTooLarge catch (e) {
      _log.warning('backup too large: ${e.limit.name}');
      end = const BackupExportFailed(BackupExportError.tooLarge);
    } on BackupWriteFailed catch (e) {
      _log.warning('backup not written', e);
      end = BackupExportFailed(
        e.noSpace ? BackupExportError.noSpace : BackupExportError.failed,
      );
    } on FileSystemException catch (e) {
      _log.warning('backup not written', e);
      end = BackupExportFailed(
        isDiskFull(e) ? BackupExportError.noSpace : BackupExportError.failed,
      );
    } on DocumentPickerException catch (e) {
      // Another dialog of the app is open: nothing to report.
      if (e.failure != DocumentPickerFailure.busy) {
        _log.warning('backup save dialog failed', e);
        end = const BackupExportFailed(BackupExportError.failed);
      }
    } on Object catch (e, stack) {
      _log.severe('backup export failed', e, stack);
      end = const BackupExportFailed(BackupExportError.failed);
    } finally {
      await _delete(folder);
      if (target != null && end is! BackupExportSaved) {
        final damaged = writing && target.hadContent;
        if (!await _discard(picker, target) || damaged) {
          end = BackupExportFailed(BackupExportError.broken, file: target.name);
        }
      }
      _busy = false;
      work.release();
      _show(end);
    }
  }

  void _show(BackupExportState next) {
    if (ref.mounted) state = next;
  }

  Future<void> _delete(Directory folder) async {
    try {
      if (await folder.exists()) await folder.delete(recursive: true);
    } on FileSystemException catch (e) {
      // The next export tries again.
      _log.warning('could not clear the backup folder: ${e.message}');
    }
  }

  Future<bool> _discard(DocumentPicker picker, SaveTarget target) async {
    try {
      return await picker.discard(target);
    } on Object catch (e) {
      _log.warning('could not discard the backup document', e);
      return false;
    }
  }
}
