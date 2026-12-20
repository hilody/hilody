import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
  VoidCallback? onMenuDisposed,
}) {
  final AppLocalizations l10n;
  try {
    l10n = AppLocalizations.of(context);
  } catch (_) {
    onMenuDisposed?.call();
    rethrow;
  }
  ValueNotifier<bool>? live;
  ProviderSubscription<Object?>? watching;
  var logicDone = false;
  var menuDisposed = false;
  void disposeLiveIfDone() {
    if (logicDone && menuDisposed) {
      live?.dispose();
      live = null;
    }
  }

  return presentMenuPage(
    context,
    (container, root) async {
      final runner = MenuActionRunner(
        container,
        root,
        beforeNavigate: beforeNavigate,
      );
      final env = await loadMenuEnv(container, l10n).timeout(menuLoadLimit);
      final spec = await build(container, env).timeout(menuLoadLimit);
      final bar = spec.actionBar;
      if (favoriteOf != null) {
        live = ValueNotifier(container.read(isFavoriteProvider(favoriteOf)));
        watching = container.listen<bool>(isFavoriteProvider(favoriteOf), (
          _,
          on,
        ) {
          if (!logicDone) live?.value = on;
        });
      } else if (bar != null &&
          bar.favoriteLive == null &&
          bar.favoriteDisabledReason == null &&
          bar.favoriteIds.isNotEmpty) {
        final ids = bar.favoriteIds;
        bool allOn(Set<TrackId> favs) => ids.every(favs.contains);
        final initial = container.read(favoriteTrackIdsProvider).value;
        live = ValueNotifier(initial == null ? bar.favoriteOn : allOn(initial));
        watching = container.listen<AsyncValue<Set<TrackId>>>(
          favoriteTrackIdsProvider,
          (_, next) {
            final favs = next.value;
            if (!logicDone && favs != null) live?.value = allOn(favs);
          },
        );
      }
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
    // Stop following favorites at logical completion, while keeping the
    // ValueNotifier valid until the menu route actually leaves the overlay.
    cleanup: () {
      logicDone = true;
      watching?.close();
      watching = null;
      disposeLiveIfDone();
    },
    onMenuDisposed: () {
      menuDisposed = true;
      disposeLiveIfDone();
      onMenuDisposed?.call();
    },
  );
}
