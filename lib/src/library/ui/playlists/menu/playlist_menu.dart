import 'package:flutter/widgets.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../../media/domain/track_id.dart';
import '../../../domain/playlists/playlist_models.dart';
import '../../../domain/playlists/playlist_sort.dart';
import '../../../state/playlists/playlist_page_controller.dart';
import '../../../state/playlists/playlist_prefs_providers.dart';
import '../../../state/playlists/playlist_providers.dart';
import '../../menus/keep_rows.dart';
import '../../menus/menu_loaders.dart' show ItemGoneException, menuEnvForAi;
import '../../menus/menu_model.dart';
import '../../menus/open_menu.dart';
import '../../playlist_common/playlist_labels.dart';
import 'favorites_menu_spec.dart';
import 'playlist_menu_spec.dart';

/// Opens the menu of playlist [uid] (Favorites included).
///
/// Everything is read inside the menu's builder, under its single-load guard
/// and time limit. On the playlist's own page ([onOwnPage]) it first waits for
/// the page's queued writes, so the counts and the rows it offers match what
/// the page shows. A playlist that no longer exists shows "no longer in your
/// library" and no menu.
///
/// [pageRoute]: the route of the playlist's own page (`ModalRoute.of` of the
/// page), passed to "Delete playlist" so the page leaves before the playlist
/// goes. Only used with [onOwnPage].
Future<void> openPlaylistMenu(
  BuildContext context,
  String uid, {
  required bool onOwnPage,
  ModalRoute<Object?>? pageRoute,
  bool viaKeyboard = false,
}) {
  final desktop = FormFactor.of(context) == FormFactor.desktop;
  return openMenu(context, (container, env) async {
    if (onOwnPage) {
      await container.read(playlistPageProvider(uid).notifier).afterWrites();
    }
    final detail = await container
        .read(playlistStoreProvider)
        .loadPlaylist(uid);
    if (detail == null) throw ItemGoneException('playlist $uid');
    final infos = [for (final e in detail.entries) e.info];
    final keep = await loadKeepRows(
      container,
      env,
      [for (final info in infos) info.id],
      hasCloud: infos.any(isCloudTrack),
      kind: 'playlist',
      key: uid,
      title: playlistDisplayName(env.l10n, detail.summary),
    );
    return _buildSpec(
      detail,
      await menuEnvForAi(container, env, [for (final info in infos) info.id]),
      pagePlayIds: onOwnPage
          ? playlistPagePlayIds(
              detail,
              container.read(playlistTrackSortProvider(uid)),
            )
          : null,
      keep: keep,
      onOwnPage: onOwnPage,
      desktop: desktop,
      pageRoute: pageRoute,
    );
  }, viaKeyboard: viaKeyboard);
}

MenuSpec _buildSpec(
  PlaylistDetail detail,
  MenuEnv env, {
  required bool onOwnPage,
  required bool desktop,
  required ModalRoute<Object?>? pageRoute,
  required List<TrackId>? pagePlayIds,
  required List<MenuItemSpec> keep,
}) => detail.summary.isFavorites
    ? buildFavoritesMenu(
        detail,
        env,
        onOwnPage: onOwnPage,
        desktop: desktop,
        today: DateTime.now(),
        pagePlayIds: pagePlayIds,
        keep: keep,
      )
    : buildPlaylistMenu(
        detail,
        env,
        onOwnPage: onOwnPage,
        desktop: desktop,
        pageRoute: pageRoute,
        pagePlayIds: pagePlayIds,
        keep: keep,
      );
