import 'package:logging/logging.dart';

import '../../domain/install/install_result.dart';
import '../../domain/skins/skin_install_result.dart';
import '../install/sweep_and_restore.dart' show RestoreAction;
import 'skin_activity.dart';
import 'skin_repairer.dart';
import 'skin_sweeper.dart';

final _log = Logger('skin_restore');

/// Lightweight outcome for one skin whose package folder was missing (carries
/// no package bytes; audit 10-R01).
class SkinRestoreOutcome {
  const SkinRestoreOutcome(this.installId, this.result);

  final String installId;
  final SkinInstallResult result;
}

/// Restores skins whose package folder is missing on disk (for example after
/// an Android cloud backup restore where `data/skins` is excluded).
///
/// Repository skins are re-downloaded one by one through [SkinRepairer.repair];
/// file skins stay flagged for `reinstallFromFile` (`InstallFailure.needsFile`).
class SkinRestorer {
  SkinRestorer({
    required this._startup,
    required this._scan,
    required this._repairer,
    required this._activity,
  });

  final Future<List<SkinRestoreCandidate>?> _startup;
  final Future<List<SkinRestoreCandidate>?> Function() _scan;
  final SkinRepairer _repairer;
  final SkinActivity _activity;

  Future<List<SkinRestoreOutcome>>? _run;

  /// Waits for the startup scan/sweep job, then runs a fresh scan and restores
  /// every missing repository skin. Joins an in-flight restore run.
  Future<List<SkinRestoreOutcome>> restoreAtStartup() =>
      _run ??= _startup.then((_) => _scan()).then(_restore).whenComplete(() {
        _run = null;
      });

  /// Runs a fresh scan and retries missing repository skins (for example on
  /// store open after coming back online). Joins an in-flight run.
  Future<List<SkinRestoreOutcome>> restoreMissing() =>
      _run ??= _scan().then(_restore).whenComplete(() {
        _run = null;
      });

  Future<List<SkinRestoreOutcome>> _restore(
    List<SkinRestoreCandidate>? candidates,
  ) async {
    if (candidates == null) {
      _activity.setScanFailed();
      return const [];
    }
    _activity.setMissing(candidates);
    final outcomes = <SkinRestoreOutcome>[];
    for (final candidate in candidates) {
      final id = candidate.installId;
      SkinInstallResult result;
      if (candidate.action == RestoreAction.pickFile) {
        result = const SkinInstallRefused(InstallFailure.needsFile);
      } else {
        try {
          result = await _repairer.repair(id);
        } on Object catch (error) {
          _log.warning('Skin restore failed: ${error.runtimeType}');
          result = const SkinInstallRefused(InstallFailure.unexpected);
        }
      }
      outcomes.add(SkinRestoreOutcome(id, result));
    }
    return outcomes;
  }
}
