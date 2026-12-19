import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../playback/domain/seek_skin_random.dart';
import '../../../playback/domain/seek_style_choice.dart';
import '../../../playback/state/seek_skin_random_provider.dart';
import '../../../plugins/domain/install/install_result.dart';
import '../../../plugins/domain/skins/skin_install_result.dart';
import '../../../plugins/state/skins/skin_ops.dart';

final _log = Logger('skin_install_and_use');

/// Result of an app-scoped "Install and use" operation.
class SkinInstallAndUseOutcome {
  const SkinInstallAndUseOutcome({required this.result, this.selection});

  final SkinInstallResult result;

  /// Non-null when [result] is [SkinInstalled] and this operation was not
  /// superseded by a newer style / random change or a newer install-and-use.
  final SeekStyleSelectionResult? selection;
}

/// App-lifetime coordinator for "Install and use" from Xem thử.
///
/// Runs on the app [ProviderContainer] instead of page state so pressing Back
/// (router pop, Escape, or desktop shell history) while an install is queued or
/// writing never traps the user and never drops the post-install skin choice.
final skinInstallAndUseProvider = Provider<SkinInstallAndUse>(
  SkinInstallAndUse.new,
);

class SkinInstallAndUse {
  SkinInstallAndUse(this._ref);

  final Ref _ref;
  int _latestOpId = 0;

  /// Installs the held package under [token] and, on [SkinInstalled], chooses
  /// the installed skin (turning random-per-song off) unless superseded by a
  /// later style/random change or a newer install-and-use.
  Future<SkinInstallAndUseOutcome> installAndUse(String token) async {
    final opId = ++_latestOpId;
    final randomAtStart = _ref.read(seekRandomStateProvider.notifier);
    final startVersion = randomAtStart.changeVersion;
    final ops = _ref.read(skinOpsProvider);

    final SkinInstallResult result;
    try {
      result = await ops.install(token);
    } on Object catch (error, stackTrace) {
      _log.warning(
        'Installing seek bar skin threw unexpectedly: ${error.runtimeType}',
        error,
        stackTrace,
      );
      return const SkinInstallAndUseOutcome(
        result: SkinInstallRefused(InstallFailure.unexpected),
      );
    }

    if (result is! SkinInstalled || !_ref.mounted || opId != _latestOpId) {
      return SkinInstallAndUseOutcome(result: result);
    }
    final currentRandom = _ref.read(seekRandomStateProvider.notifier);
    if (!identical(currentRandom, randomAtStart) ||
        currentRandom.changeVersion != startVersion) {
      return SkinInstallAndUseOutcome(result: result);
    }

    final selection = currentRandom.chooseStyle(
      SkinSeekStyle(result.installId),
    );
    if (selection.changed) {
      unawaited(
        selection.persisted.catchError((Object e, StackTrace st) {
          _log.warning('choosing installed seek bar skin failed: $e', e, st);
        }),
      );
    }
    return SkinInstallAndUseOutcome(result: result, selection: selection);
  }
}
