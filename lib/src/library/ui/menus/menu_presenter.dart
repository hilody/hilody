import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../media/domain/track_id.dart';
import '../../state/favorites_providers.dart';
import 'menu_action_runner.dart';
import 'menu_loaders.dart';
import 'menu_model.dart';
import 'menu_page_presenter.dart';
import 'menu_renderer.dart';

final _log = Logger('library.menu');

/// How long a menu with a fallback waits for its data.
const menuFallbackLimit = Duration(seconds: 1);

/// Inside that second: what a menu can open without (music folders, plugin
/// facts) is given up early. Short enough for both in a row to fit.
const _optionalReadLimit = Duration(milliseconds: 400);

/// Loads the menu data, builds the spec and shows it on the root navigator.
/// A failure is logged and shown as a toast. The menu is shown and acted on
/// through the root navigator's context, so a tile that went away meanwhile
/// changes nothing.
///
/// With a [fallback], a load that fails, finds the item gone or takes over
/// [menuFallbackLimit] shows that menu without a header instead of a toast.
/// [stillWanted] is asked once the menu is ready: false opens nothing.
Future<void> presentMenu(
  BuildContext context,
  Future<MenuSpec> Function(ProviderContainer container, MenuEnv env) build, {
  bool viaKeyboard = false,
  VoidCallback? beforeNavigate,
  TrackId? favoriteOf,
  void Function(BuildContext root, bool viaKeyboard)? onHeaderTap,
  VoidCallback? cleanup,
  VoidCallback? onMenuDisposed,
  MenuSpec Function()? fallback,
  bool Function()? stillWanted,
}) {
  final AppLocalizations l10n;
  try {
    l10n = AppLocalizations.of(context);
  } catch (_) {
    cleanup?.call();
    onMenuDisposed?.call();
    rethrow;
  }
  ValueNotifier<bool>? live;
  ProviderSubscription<Object?>? watching;

  return presentMenuPage(
    context,
    (container, root) async {
      final runner = MenuActionRunner(
        container,
        root,
        beforeNavigate: beforeNavigate,
      );
      Future<MenuSpec> load() async {
        final env = await loadMenuEnv(
          container,
          l10n,
          optionalLimit: fallback == null ? null : _optionalReadLimit,
        ).timeout(menuLoadLimit);
        return build(container, env).timeout(menuLoadLimit);
      }

      MenuSpec spec;
      var short = false;
      if (fallback == null) {
        spec = await load();
      } else {
        try {
          spec = await load().timeout(menuFallbackLimit);
        } on Object catch (e, s) {
          _log.warning('opening the short menu instead', e, s);
          spec = fallback();
          short = true;
        }
      }
      final bar = spec.actionBar;
      if (favoriteOf != null && !short) {
        live = ValueNotifier(container.read(isFavoriteProvider(favoriteOf)));
        watching = container.listen<bool>(isFavoriteProvider(favoriteOf), (
          _,
          on,
        ) {
          live?.value = on;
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
            if (favs != null) live?.value = allOn(favs);
          },
        );
      }
      final page = renderMenu(
        spec,
        l10n,
        runner,
        // No header, so no Alt+Enter to what it would open either.
        onHeaderTap: onHeaderTap == null || short
            ? null
            : (viaKeyboard) => onHeaderTap(root, viaKeyboard),
        favorite: live,
        showHeader: !short,
      );
      return (page, runner);
    },
    viaKeyboard: viaKeyboard,
    stillWanted: stillWanted,
    // Stop following favorites at logical completion; presentMenuPage defers
    // onMenuDisposed until both logical completion and route unmount.
    cleanup: () {
      watching?.close();
      watching = null;
      cleanup?.call();
    },
    onMenuDisposed: () {
      live?.dispose();
      live = null;
      onMenuDisposed?.call();
    },
  );
}
