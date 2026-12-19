import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../media/domain/track_id.dart';
import '../../state/favorites_providers.dart';
import 'menu_action_runner.dart';
import 'menu_loaders.dart';
import 'menu_model.dart';
import 'menu_page_presenter.dart';
import 'menu_renderer.dart';

/// Loads the menu data, builds the spec and shows it on the root navigator.
/// A failure is logged and shown as a toast. The menu is shown and acted on
/// through the root navigator's context, so a tile that went away meanwhile
/// changes nothing.
Future<void> presentMenu(
  BuildContext context,
  Future<MenuSpec> Function(ProviderContainer container, MenuEnv env) build, {
  bool viaKeyboard = false,
  VoidCallback? beforeNavigate,
  TrackId? favoriteOf,
  void Function(BuildContext root, bool viaKeyboard)? onHeaderTap,
}) {
  final l10n = AppLocalizations.of(context);
  final desktop = FormFactor.of(context) == FormFactor.desktop;
  ValueNotifier<bool>? live;
  ProviderSubscription<bool>? watching;
  return presentMenuPage(
    context,
    (container, root) async {
      final runner = MenuActionRunner(
        container,
        root,
        beforeNavigate: beforeNavigate,
      );
      final env = await loadMenuEnv(
        container,
        l10n,
        trash: desktop,
      ).timeout(menuLoadLimit);
      final spec = await build(container, env).timeout(menuLoadLimit);
      final liveFavorite = favoriteOf != null && !spec.favoriteClosesMenu;
      live = !liveFavorite
          ? null
          : ValueNotifier(container.read(isFavoriteProvider(favoriteOf)));
      watching = !liveFavorite
          ? null
          : container.listen<bool>(
              isFavoriteProvider(favoriteOf),
              (_, on) => live!.value = on,
            );
      final page = renderMenu(
        spec,
        l10n,
        runner,
        onHeaderTap: onHeaderTap == null
            ? null
            : (viaKeyboard) => onHeaderTap(root, viaKeyboard),
        favorite: live,
      );
      return (page, runner);
    },
    viaKeyboard: viaKeyboard,
    // The live heart row stops following the favorites when the menu is gone.
    cleanup: () {
      watching?.close();
      live?.dispose();
    },
  );
}
