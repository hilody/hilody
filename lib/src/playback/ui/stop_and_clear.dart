import 'package:flutter/semantics.dart' show SemanticsService;
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../state/player_controller.dart';

final _log = Logger('stop_and_clear');

/// Stops playback, clears the queue and the saved session, then tells a screen
/// reader. False when the command failed. [context] is read before the first
/// await, so the stop does not depend on the caller staying in the tree.
Future<bool> stopAndClear(
  BuildContext context,
  PlayerController controller,
) async {
  final message = AppLocalizations.of(context).playbackStoppedAnnouncement;
  final view = View.of(context);
  final direction = Directionality.of(context);
  try {
    await controller.clearQueue();
  } on Object catch (e, s) {
    _log.warning('could not stop playback', e, s);
    return false;
  }
  try {
    await SemanticsService.sendAnnouncement(view, message, direction);
  } on Object catch (e, s) {
    _log.fine('could not announce the stop', e, s);
  }
  return true;
}
