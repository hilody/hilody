import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:logging/logging.dart';

import '../../../../l10n/gen/app_localizations.dart';
import 'menu_action_runner.dart';
import 'menu_loaders.dart';

final _log = Logger('library.menu');

/// A load that takes longer than this is given up, so one stuck read cannot
/// leave every menu of the app dead. Builders apply it to their own reads.
const menuLoadLimit = Duration(seconds: 10);

/// A second tap while the first menu is still loading opens nothing. One
/// menu at a time for the whole app, whoever builds the page.
bool _loading = false;

/// Builds the page of a menu and the runner that executes its rows. [root] is
/// the context of the root navigator: the page and the runner act through it,
/// so a tile that went away meanwhile changes nothing.
typedef MenuPageBuilder =
    Future<(KMenuPage page, MenuActionRunner runner)> Function(
      ProviderContainer container,
      BuildContext root,
    );

/// Builds a menu page with [build] and shows it on the root navigator. A
/// failure is logged and shown as a toast (`ItemGoneException` says the item
/// is not found, any other the menu could not load). [cleanup] runs once the
/// menu is gone, or when it was never shown: it releases what [build] set up
/// (a live subscription).
Future<void> presentMenuPage(
  BuildContext context,
  MenuPageBuilder build, {
  bool viaKeyboard = false,
  VoidCallback? cleanup,
}) async {
  if (_loading) return;
  _loading = true;
  final root = Navigator.of(context, rootNavigator: true).context;
  final container = ProviderScope.containerOf(context, listen: false);
  final l10n = AppLocalizations.of(context);
  final KMenuPage page;
  final MenuActionRunner runner;
  try {
    final built = await build(container, root);
    page = built.$1;
    runner = built.$2;
    if (!root.mounted) {
      cleanup?.call();
      return;
    }
  } on ItemGoneException catch (e) {
    cleanup?.call();
    _log.info('menu of an item that is gone: $e');
    if (root.mounted) showAppSnackBar(root, l10n.libraryNotFoundMessage);
    return;
  } on Object catch (e, s) {
    cleanup?.call();
    _log.warning('opening a menu failed', e, s);
    if (root.mounted) showAppSnackBar(root, l10n.libraryMenuLoadFailed);
    return;
  } finally {
    _loading = false;
  }
  try {
    await showKLayeredMenu(
      root,
      root: page,
      backTooltip: l10n.libraryMenuBack,
      viaKeyboard: viaKeyboard,
    );
    // A row's action starts as the menu closes; wait for a caller's own
    // action (a dialog) to finish before the future completes.
    await runner.settled();
  } finally {
    cleanup?.call();
  }
}
