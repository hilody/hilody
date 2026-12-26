import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../lyrics/state/lyrics_style_follows_skins_provider.dart';
import '../../../plugins/domain/install/install_result.dart';
import '../../../plugins/domain/skins/skin_install_result.dart';
import '../../../plugins/state/skins/skin_ops.dart';
import '../parts/skin_part_screen.dart';

final _log = Logger('skin_install_and_use');

/// Result of an app-scoped "Install and use" operation.
class SkinInstallAndUseOutcome {
  const SkinInstallAndUseOutcome({required this.result, this.used});

  final SkinInstallResult result;

  /// Non-null when [result] is [SkinInstalled] and this operation was not
  /// superseded by a newer choice or a newer install-and-use.
  final SkinUsed? used;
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
  /// the installed skin for each of [parts] unless superseded by a later choice
  /// or a newer install-and-use. The other parts keep their settings. [set]:
  /// the package has more parts than one.
  Future<SkinInstallAndUseOutcome> installAndUse(
    String token, {
    List<String> parts = const ['seekbar'],
    bool set = false,
  }) async {
    final opId = ++_latestOpId;
    final chooseIfUntouched = {
      for (final part in parts.map(skinPartScreen))
        part: part.beforeInstall(_ref.container),
    };
    final ops = _ref.read(skinOpsProvider);
    // A newer version of the chosen skin may come without its lyrics.
    followLyricsStyle(_ref.container);

    final SkinInstallResult result;
    try {
      result = await ops.install(token);
    } on Object catch (error, stackTrace) {
      _log.warning(
        'Installing a skin threw unexpectedly: ${error.runtimeType}',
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
    final installId = result.installId;
    // A reinstall may find the skin already chosen for a part.
    final had = {
      for (final part in chooseIfUntouched.keys)
        if (_ref.read(
          skinInUseProvider((part: part.name, installId: installId)),
        ))
          part,
    };
    return SkinInstallAndUseOutcome(
      result: result,
      used: useSkinParts(
        {
          for (final MapEntry(:key, :value) in chooseIfUntouched.entries)
            key: () => value(installId),
        },
        set: set,
        had: had,
      ),
    );
  }
}
