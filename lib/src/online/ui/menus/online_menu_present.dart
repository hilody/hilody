import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/menus/menu_action_runner.dart';
import '../../../library/ui/menus/menu_page_presenter.dart';
import '../../../library/ui/menus/menu_renderer.dart';
import '../../domain/contract/online_capabilities.dart';
import '../../domain/contract/online_card.dart';
import '../../state/actions/online_copy_link.dart';
import '../../state/actions/online_favorite_locators_provider.dart';
import '../../state/actions/online_library_state.dart';
import '../../state/actions/online_track_resolve.dart';
import '../../state/online_data_providers.dart';
import 'online_menu_actions.dart';
import 'online_menu_footer.dart';
import 'online_song_info_tap.dart';
import 'online_song_menu.dart';

final _log = Logger('online.menu');

/// Whether [id] is in the favourites of [provider], null when that cannot be
/// read within [menuLoadLimit].
Future<bool?> readMenuFavorite(
  ProviderContainer container,
  StreamProvider<Set<String>> provider,
  String id,
) async {
  final sub = container.listen(provider, (_, _) {});
  try {
    final current = sub.read();
    if (current.hasError) return null;
    if (current.hasValue) return current.requireValue.contains(id);
    final ids = await container.read(provider.future).timeout(menuLoadLimit);
    return ids.contains(id);
  } on Object catch (e) {
    _log.warning('favourite state read failed: ${e.runtimeType}');
    return null;
  } finally {
    sub.close();
  }
}

Future<bool?> _readInLibrary(
  ProviderContainer container,
  String installId,
  OnlineCard card,
) async {
  // Live stations (no duration) have no library row.
  if (card.duration == null) return null;
  try {
    return await onlineCardInLibrary(
      container,
      installId,
      card,
      timeout: menuLoadLimit,
    ).timeout(menuLoadLimit);
  } on Object catch (e) {
    _log.warning('library membership check failed: ${e.runtimeType}');
    return null;
  }
}

/// Opens the menu of an online song. [ownArtistId] is the artist page the
/// row is on, so the menu never links back to it. Opening and closing the
/// menu writes nothing; a row's action writes what it needs.
Future<void> openOnlineSongMenu(
  BuildContext context, {
  required OnlineCard card,
  required String installId,
  String? ownArtistId,
  bool viaKeyboard = false,
}) {
  // A radio started here ends with the page the menu was opened on.
  final page = pageRouteOf(context);
  ValueNotifier<bool>? liveFav;
  ProviderSubscription<AsyncValue<Set<String>>>? watchingFav;
  return presentMenuPage(
    context,
    (container, root) async {
      final runner = MenuActionRunner(container, root);
      final l10n = AppLocalizations.of(root);
      final capabilities =
          container.read(onlineCapabilitiesProvider(installId)) ??
          const OnlineCapabilities();
      final (favorite, inLibrary) = await (
        readMenuFavorite(
          container,
          onlineFavoriteLocatorsProvider(installId),
          card.id,
        ),
        _readInLibrary(container, installId, card),
      ).wait;
      final source = onlineSourceName(container, installId);
      final canCopy = await readLinkCopyable(
        container,
        installId,
        card.webUrl,
      ).timeout(menuLoadLimit);
      final artists = menuArtistsOf(
        card,
        capabilities,
        ownArtistId: ownArtistId,
      );
      if (favorite != null) {
        liveFav = ValueNotifier(favorite);
        watchingFav = container.listen<AsyncValue<Set<String>>>(
          onlineFavoriteLocatorsProvider(installId),
          (_, next) {
            final ids = next.value;
            if (ids != null) liveFav!.value = ids.contains(card.id);
          },
          fireImmediately: true,
        );
      }
      final acts = OnlineMenuActions(container, installId);
      final spec = buildOnlineSongMenu(
        l10n: l10n,
        installId: installId,
        card: card,
        sourceName: source,
        favorite: favorite,
        favoriteLive: liveFav,
        inLibrary: inLibrary,
        artists: artists,
        canCopyLink: canCopy,
        actions: OnlineSongMenuActions(
          setFavorite: (ctx, {required on}) =>
              acts.setFavorite(ctx, card, on: on),
          addToPlaylist: (ctx) => acts.addToPlaylist(ctx, card, stacked: true),
          addToLibrary: (ctx) => acts.addToLibrary(ctx, card),
          removeFromLibrary: (ctx) => acts.removeFromLibrary(ctx, card),
          goArtist: (ctx, artist) => acts.goArtist(ctx, artist),
          openLink: (ctx) => acts.openLink(ctx, card.webUrl!),
          playNext: () {
            unawaited(acts.queue(root, runner, [card], next: true));
          },
          enqueue: () {
            unawaited(acts.queue(root, runner, [card], next: false));
          },
          // A live station (no duration) has no songs like it.
          radio: capabilities.related && card.duration != null
              ? (ctx) => acts.radio(
                  ctx,
                  card,
                  source,
                  cancel: cancelOnRoutePop(page),
                )
              : null,
        ),
      );
      // One per menu, so its guard covers every tap on this menu's header.
      final infoTap = RemoteSongInfoOpener(
        container,
        () => resolveOnlineTrack(container, installId, card),
      );
      return (
        renderMenu(
          spec,
          l10n,
          runner,
          onHeaderTap: (viaKeyboard) => unawaited(infoTap(root, viaKeyboard)),
        ),
        runner,
      );
    },
    viaKeyboard: viaKeyboard,
    cleanup: () {
      watchingFav?.close();
      watchingFav = null;
    },
    onMenuDisposed: () {
      liveFav?.dispose();
      liveFav = null;
    },
  );
}
