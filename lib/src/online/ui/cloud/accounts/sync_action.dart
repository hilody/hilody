import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../extension/domain/cloud_source_block.dart';
import '../../../../library/state/cloud/cloud_account_states_impl.dart';

final _log = Logger('cloud.sync_action');

/// Runs something the user started on [account] and says when it failed. The
/// status of the account already tells about a server that does not answer.
Future<void> runSyncAction(
  BuildContext context,
  CloudAccountView account,
  Future<void> Function() action,
) async {
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  void say(String text) {
    if (messenger != null && messenger.mounted) {
      showAppSnackBarOn(messenger, text);
    }
  }

  try {
    await action();
  } on CloudSourceBlocked catch (e) {
    say(
      e.reason == CloudSourceBlock.locked
          ? l.cloudNeedsProTap(account.name)
          : l.libraryActionFailed,
    );
  } on Object catch (e) {
    _log.warning('cloud sync action failed: ${e.runtimeType}');
    say(l.libraryActionFailed);
  }
}
