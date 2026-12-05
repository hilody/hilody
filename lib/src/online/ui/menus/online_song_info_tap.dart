import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:logging/logging.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/info/open_song_info.dart' show showSongInfo;
import '../../../library/ui/menus/menu_page_presenter.dart' show menuLoadLimit;
import '../../domain/contract/online_card.dart';
import '../../state/actions/online_track_resolve.dart';
import 'online_page_cancel.dart' show pageRouteOf;

final _log = Logger('online.menu');

/// The header tap (`›`, Alt+Enter) of one online song menu: writes the row of
/// the card, then opens Thông tin bài over the menu.
///
/// One tap at a time (a second one while the first runs does nothing, so one
/// write and at most one toast). The info opens only when the menu is still
/// the top route afterwards; a menu the user closed meanwhile opens nothing.
class OnlineSongInfoTap {
  OnlineSongInfoTap(this.container, this.installId, this.card);

  final ProviderContainer container;
  final String installId;
  final OnlineCard card;

  bool _running = false;

  Future<void> call(BuildContext root, bool viaKeyboard) async {
    if (_running) return;
    _running = true;
    // The menu is the top route now; the info goes over it only if it still is.
    final menu = pageRouteOf(root);
    final l10n = AppLocalizations.of(root);
    try {
      final info = await resolveOnlineTrack(
        container,
        installId,
        card,
      ).timeout(menuLoadLimit);
      if (!root.mounted || menu == null || !menu.isCurrent) return;
      if (info == null) {
        showAppSnackBar(root, l10n.libraryInfoLoadFailed);
        return;
      }
      await showSongInfo(root, info, menuBelow: true, viaKeyboard: viaKeyboard);
    } on Object catch (e) {
      // The type only: a message may hold a link.
      _log.warning('opening the song info failed: ${e.runtimeType}');
      if (root.mounted && (menu?.isCurrent ?? false)) {
        showAppSnackBar(root, l10n.libraryInfoLoadFailed);
      }
    } finally {
      _running = false;
    }
  }
}
