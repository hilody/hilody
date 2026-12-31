import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/info/open_song_info.dart' show showSongInfo;
import '../../../library/ui/leave_page.dart' show pageCanLeave;
import '../../../library/ui/menus/menu_action_runner.dart';
import '../../../library/ui/menus/menu_page_presenter.dart' show menuLoadLimit;
import '../../../media/domain/track_info.dart';
import '../../../playback/ui/track_block.dart';
import 'online_page_cancel.dart' show pageRouteOf;

final _log = Logger('online.menu');

/// Opens Thông tin bài of one online or cloud song: [resolve] writes and reads
/// its row, then the info opens.
///
/// With [menuBelow] it is the header tap (`›`, Alt+Enter) of a song menu: one
/// tap at a time per object, and the info goes over the menu only while the
/// menu is still the top route. Without, it is Alt+Enter on a row or card: one
/// at a time across the app (a rebuilt row makes a new object), and the info
/// opens only while the page of the row is still the one on screen.
class RemoteSongInfoOpener {
  RemoteSongInfoOpener(this.container, this.resolve, {this.menuBelow = true});

  final ProviderContainer container;
  final Future<TrackInfo?> Function() resolve;
  final bool menuBelow;

  static final _rowRunning = Expando<bool>();
  bool _menuRunning = false;

  bool get _running =>
      menuBelow ? _menuRunning : _rowRunning[container] ?? false;

  set _running(bool value) {
    if (menuBelow) {
      _menuRunning = value;
    } else {
      _rowRunning[container] = value;
    }
  }

  Future<void> call(BuildContext root, bool viaKeyboard) async {
    if (_running) return;
    _running = true;
    // The menu is the top route now; the info goes over it only if it still is.
    final menu = menuBelow ? pageRouteOf(root) : null;
    bool onTop() => menuBelow ? menu?.isCurrent ?? false : pageCanLeave(root);
    final l10n = AppLocalizations.of(root);
    try {
      final info = await resolve().timeout(menuLoadLimit);
      if (!root.mounted || !onTop()) return;
      if (info == null) {
        showAppSnackBar(root, l10n.libraryInfoLoadFailed);
        return;
      }
      await showSongInfo(
        root,
        info,
        menuBelow: menuBelow,
        viaKeyboard: viaKeyboard,
      );
    } on Object catch (e) {
      // The type only: a message may hold a link.
      _log.warning('opening the song info failed: ${e.runtimeType}');
      if (root.mounted && onTop()) {
        showAppSnackBar(root, l10n.libraryInfoLoadFailed);
      }
    } finally {
      _running = false;
    }
  }
}

/// The menu action of a song row, with a context that outlives the row.
typedef RemotePlayNext = Future<void> Function(
  ProviderContainer container,
  BuildContext root,
  MenuActionRunner runner,
);

/// Only release starts the lookup. The root owns the notice even when the
/// result has disappeared by the time the account answers.
Future<void> playNextIfAvailable(
  BuildContext root,
  Future<TrackBlock?> readBlock,
  Future<void> Function() queue,
) async {
  final block = await readBlock;
  if (!root.mounted) return;
  if (block != null && block.blocksPlayback) {
    showTrackBlock(root, block);
    return;
  }
  await queue();
}

/// Alt+Enter on a focused song opens its own info. Only list rows supply
/// [playNext] and take horizontal drags away from the surrounding pager.
Widget remoteSongInfoShortcut(
  BuildContext context, {
  required Future<TrackInfo?> Function(ProviderContainer container) resolve,
  RemotePlayNext? playNext,
  required Widget child,
}) {
  void openInfo({required bool viaKeyboard}) {
    final container = ProviderScope.containerOf(context, listen: false);
    final opener = RemoteSongInfoOpener(
      container,
      () => resolve(container),
      menuBelow: false,
    );
    unawaited(opener(context, viaKeyboard));
  }

  if (playNext != null) {
    final l10n = AppLocalizations.of(context);
    child = KSwipeActions.capped(
      end: KSwipeAction(
        icon: KIcons.playlistPlay,
        label: l10n.libraryMenuPlayNext,
        onTrigger: () {
          final container = ProviderScope.containerOf(context, listen: false);
          final root = Navigator.of(context, rootNavigator: true).context;
          unawaited(
            playNext(container, root, MenuActionRunner(container, root)),
          );
        },
      ),
      start: KSwipeAction(
        icon: KIcons.info,
        label: l10n.libraryMenuSongInfo,
        onTrigger: () => openInfo(viaKeyboard: false),
      ),
      child: child,
    );
  }
  return CallbackShortcuts(
    bindings: {
      const SingleActivator(
        LogicalKeyboardKey.enter,
        alt: true,
        includeRepeats: false,
      ): () =>
          openInfo(viaKeyboard: true),
    },
    child: child,
  );
}
