import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart'
    show ScaffoldMessenger, ScaffoldMessengerState;

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../foundation/async/cancel_token.dart';
import '../../../../library/domain/cloud/browse/browse_result.dart';
import '../../../../library/domain/playlists/playlist_models.dart';
import '../../../../library/domain/playlists/playlist_store.dart';
import '../../../../library/state/cloud/browse/cloud_browse_providers.dart';
import '../../../../library/state/favorites_providers.dart';
import '../../../../library/state/playlists/playlist_providers.dart';
import '../../../../library/ui/add_to_playlist/add_to_playlist.dart';
import '../../../../library/ui/menus/menu_action_runner.dart';
import '../../../../library/ui/menus/menu_model.dart';
import '../../../../library/ui/menus/menu_page_presenter.dart';
import '../../../../library/ui/menus/menu_renderer.dart';
import '../../../../library/ui/menus/song_menu_header.dart';
import '../../../../media/domain/play_context.dart';
import '../../../../media/domain/track_art.dart';
import '../../../../media/domain/track_id.dart';
import '../../../../storage/domain/cloud/browse/cloud_cards.dart';
import '../../../state/actions/online_save_playlist.dart'
    show savedPlaylistName;
import '../../menus/online_add_to_menu.dart'
    show OnlineAddToActions, buildOnlineAddToMenu;
import '../../menus/online_menu_footer.dart'
    show menuPageWithFooter, onlineQueueButton;
import '../cloud_kinds.dart';
import 'cloud_play.dart';

final _log = Logger('cloud.menus');

/// Opens the action menu for a browsed cloud song.
///
/// Offers Favorites, Add to playlist, Play next, and Add to queue; omits web
/// link, radio, and download actions.
Future<void> openCloudSongMenu(
  BuildContext context, {
  required String accountUid,
  required String accountName,
  required CloudSongItem song,
  bool viaKeyboard = false,
}) => presentMenuPage(context, (container, root) async {
  final runner = MenuActionRunner(container, root);
  final l10n = AppLocalizations.of(root);
  final favorite =
      container
          .read(cloudFavoriteLocatorsProvider(accountUid))
          .value
          ?.contains(song.locator) ??
      false;
  final title = cloudSongTitle(song);
  final spec = MenuSpec(
    header: songMenuHeader(
      l10n,
      title: title,
      art: TrackArt.local(coverKey: null, seed: song.locator),
      artist: cloudSongArtist(song),
      remote: true,
      sourceName: accountName,
      duration: cloudSongDuration(song),
    ),
    groups: [
      [
        MenuItemSpec(
          MenuItemId.favorite,
          icon: favorite ? KIcons.heartFilled : KIcons.heart,
          title: favorite
              ? l10n.libraryFavoriteRemove
              : l10n.libraryFavoriteAdd,
          action: MenuAction.run(
            (ctx) => _setFavorite(
              container,
              ctx,
              accountUid: accountUid,
              song: song,
              on: !favorite,
            ),
          ),
        ),
        MenuItemSpec(
          MenuItemId.playlist,
          icon: KIcons.playlistAdd,
          title: l10n.libraryMenuAddToPlaylist,
          action: MenuAction.run(
            (ctx) => _addToPlaylist(
              container,
              ctx,
              accountUid: accountUid,
              songs: [song],
              label: title,
            ),
          ),
        ),
      ],
    ],
  );
  return (
    menuPageWithFooter(renderMenu(spec, l10n, runner), [
      onlineQueueButton(
        l10n,
        next: true,
        press: () => unawaited(
          _queueSongs(
            container,
            root,
            runner,
            accountUid: accountUid,
            songs: [song],
            next: true,
          ),
        ),
      ),
      onlineQueueButton(
        l10n,
        next: false,
        press: () => unawaited(
          _queueSongs(
            container,
            root,
            runner,
            accountUid: accountUid,
            songs: [song],
            next: false,
          ),
        ),
      ),
    ]),
    runner,
  );
}, viaKeyboard: viaKeyboard);

/// Opens the action menu for a cloud album or playlist card.
///
/// Tracks are fetched on demand only when an action is selected.
Future<void> openCloudCardMenu(
  BuildContext context, {
  required CloudKind kind,
  required String accountUid,
  required String accountName,
  required String id,
  required String title,
  required bool isPlaylist,
  String? subtitle,
  bool viaKeyboard = false,
}) {
  final cancel = CancelToken();
  unawaited(ModalRoute.of(context)?.popped.then((_) => cancel.cancel()));
  return presentMenuPage(context, (container, root) async {
    final runner = MenuActionRunner(container, root);
    final l10n = AppLocalizations.of(root);
    Future<List<CloudSongItem>?> fetchTracks() => _loadCardTracks(
      container,
      root,
      kind: kind,
      accountUid: accountUid,
      id: id,
      isPlaylist: isPlaylist,
      cancel: cancel,
    );

    Future<void> play({required bool shuffle}) async {
      final songs = await fetchTracks();
      if (songs == null || !root.mounted) return;
      await playCloudSongs(
        container,
        root,
        accountUid: accountUid,
        items: songs,
        shuffle: shuffle,
        playContext: PlayContext(
          isPlaylist ? PlayContextKind.playlist : PlayContextKind.album,
          ref: '$accountUid:$id',
          label: title,
        ),
      );
    }

    Future<void> queue({required bool next}) async {
      final songs = await fetchTracks();
      if (songs == null || !root.mounted) return;
      await _queueSongs(
        container,
        root,
        runner,
        accountUid: accountUid,
        songs: songs,
        next: next,
      );
    }

    Future<void> save(BuildContext ctx) async {
      final songs = await fetchTracks();
      if (songs == null || !ctx.mounted) return;
      await _saveAsNewPlaylist(
        container,
        ctx,
        accountUid: accountUid,
        accountName: accountName,
        title: title,
        isPlaylist: isPlaylist,
        songs: songs,
      );
    }

    final spec = MenuSpec(
      header: MenuHeader(
        image: isPlaylist ? MenuImage.playlist : MenuImage.album,
        title: title,
        subtitle: subtitle,
        note: accountName,
        art: TrackArt.local(coverKey: null, seed: id),
      ),
      groups: [
        [
          MenuItemSpec(
            MenuItemId.play,
            icon: KIcons.play,
            title: l10n.libraryPlay,
            action: MenuAction.run((_) => play(shuffle: false)),
          ),
          MenuItemSpec(
            MenuItemId.shuffle,
            icon: KIcons.shuffle,
            title: l10n.libraryShuffle,
            action: MenuAction.run((_) => play(shuffle: true)),
          ),
        ],
        [
          MenuItemSpec(
            MenuItemId.playlistSaveAs,
            icon: KIcons.playlistAdd,
            title: l10n.onlineSaveAsPlaylist,
            subtitle: l10n.onlineSaveHint,
            action: MenuAction.run(save),
          ),
        ],
      ],
    );
    return (
      menuPageWithFooter(renderMenu(spec, l10n, runner), [
        onlineQueueButton(
          l10n,
          next: true,
          press: () => unawaited(queue(next: true)),
        ),
        onlineQueueButton(
          l10n,
          next: false,
          press: () => unawaited(queue(next: false)),
        ),
      ]),
      runner,
    );
  }, viaKeyboard: viaKeyboard);
}

/// Opens the "Add to…" menu on a cloud album or playlist detail hero.
Future<void> openCloudAddToMenu(
  BuildContext context, {
  required String accountUid,
  required String accountName,
  required String title,
  required bool isPlaylist,
  required List<CloudSongItem> songs,
  bool viaKeyboard = false,
}) => presentMenuPage(context, (container, root) async {
  final runner = MenuActionRunner(container, root);
  final l10n = AppLocalizations.of(root);
  final spec = buildOnlineAddToMenu(
    l10n: l10n,
    title: title,
    actions: OnlineAddToActions(
      queue: (ctx) => _queueSongs(
        container,
        ctx,
        runner,
        accountUid: accountUid,
        songs: songs,
        next: false,
      ),
      playNext: (ctx) => _queueSongs(
        container,
        ctx,
        runner,
        accountUid: accountUid,
        songs: songs,
        next: true,
      ),
      playlist: (ctx) => _addToPlaylist(
        container,
        ctx,
        accountUid: accountUid,
        songs: songs,
        label: title,
      ),
      save: (ctx) => _saveAsNewPlaylist(
        container,
        ctx,
        accountUid: accountUid,
        accountName: accountName,
        title: title,
        isPlaylist: isPlaylist,
        songs: songs,
      ),
    ),
  );
  return (renderMenu(spec, l10n, runner), runner);
}, viaKeyboard: viaKeyboard);

Future<List<CloudSongItem>?> _loadCardTracks(
  ProviderContainer container,
  BuildContext context, {
  required CloudKind kind,
  required String accountUid,
  required String id,
  required bool isPlaylist,
  required CancelToken cancel,
}) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final service = container.read(libraryBrowseServiceProvider(kind.name));
  try {
    final List<CloudSongItem>? songs;
    if (isPlaylist) {
      final result = await service.playlist(accountUid, id, cancel: cancel);
      songs = result is BrowseItems<CloudPlaylistDetail>
          ? result.value.songs
          : null;
    } else {
      final result = await service.album(accountUid, id, cancel: cancel);
      songs = result is BrowseItems<CloudAlbumDetail>
          ? result.value.songs
          : null;
    }
    if (cancel.isCancelled) return null;
    if (songs == null || songs.isEmpty) {
      if (messenger != null && messenger.mounted) {
        showAppSnackBarOn(messenger, l10n.libraryNothingToPlay);
      }
      return null;
    }
    return songs;
  } on Object catch (e) {
    _log.warning('cloud card load failed: ${e.runtimeType}');
    if (messenger != null && messenger.mounted) {
      showAppSnackBarOn(messenger, l10n.libraryPlayFailed);
    }
    return null;
  }
}

Future<void> _setFavorite(
  ProviderContainer container,
  BuildContext context, {
  required String accountUid,
  required CloudSongItem song,
  required bool on,
}) async {
  final l10n = AppLocalizations.of(context);
  try {
    final ids = await container.read(browseTrackWriterProvider).ensureTrack(
      accountUid,
      [song],
    );
    await container.read(favoritesControllerProvider).setFavorite(ids, on);
  } on Object catch (e) {
    _log.warning('cloud favorite failed: ${e.runtimeType}');
    if (context.mounted) showAppSnackBar(context, l10n.libraryFavoriteFailed);
    return;
  }
  if (context.mounted) {
    showAppSnackBar(
      context,
      on ? l10n.onlineFavoriteAdded : l10n.onlineFavoriteRemoved,
    );
  }
}

Future<void> _addToPlaylist(
  ProviderContainer container,
  BuildContext context, {
  required String accountUid,
  required List<CloudSongItem> songs,
  required String label,
}) async {
  final l10n = AppLocalizations.of(context);
  final List<TrackId> ids;
  try {
    ids = await container
        .read(browseTrackWriterProvider)
        .ensureTrack(accountUid, songs);
  } on Object catch (e) {
    _log.warning('cloud playlist write failed: ${e.runtimeType}');
    if (context.mounted) showAppSnackBar(context, l10n.playlistSaveFailed);
    return;
  }
  if (!context.mounted) return;
  await showAddToPlaylist(
    context,
    AddToPlaylistRequest(tracks: ids, sourceLabel: label),
  );
}

Future<void> _queueSongs(
  ProviderContainer container,
  BuildContext context,
  MenuActionRunner runner, {
  required String accountUid,
  required List<CloudSongItem> songs,
  required bool next,
}) async {
  final l10n = AppLocalizations.of(context);
  final List<TrackId> ids;
  try {
    ids = await container
        .read(browseTrackWriterProvider)
        .ensureTrack(accountUid, songs);
  } on Object catch (e) {
    _log.warning('cloud queue write failed: ${e.runtimeType}');
    if (context.mounted) {
      showAppSnackBar(context, l10n.libraryMenuQueueFailed);
    }
    return;
  }
  if (!context.mounted) return;
  await (next ? runner.playNext(ids) : runner.enqueue(ids));
}

Future<void> _saveAsNewPlaylist(
  ProviderContainer container,
  BuildContext context, {
  required String accountUid,
  required String accountName,
  required String title,
  required bool isPlaylist,
  required List<CloudSongItem> songs,
}) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null || songs.isEmpty) return;
  final fallbackKind = isPlaylist
      ? l10n.onlineKindPlaylist
      : l10n.onlineKindAlbum;
  final fallback = accountName.trim().isEmpty
      ? fallbackKind
      : l10n.onlineSaveFallbackName(fallbackKind, accountName);
  final name = savedPlaylistName(title, fallback);
  final store = container.read(playlistStoreProvider);
  try {
    final ids = await container
        .read(browseTrackWriterProvider)
        .ensureTrack(accountUid, songs);
    final uid = await store.createPlaylist(name: name, tracks: ids);
    if (!messenger.mounted) return;
    showAppSnackBarOn(
      messenger,
      l10n.onlineSaved(name, ids.length),
      actionLabel: l10n.libraryMenuUndo,
      onAction: () =>
          unawaited(_undoSavedPlaylist(store, messenger, l10n, uid)),
    );
  } on Object catch (e) {
    _log.warning('cloud save playlist failed: ${e.runtimeType}');
    if (messenger.mounted) {
      showAppSnackBarOn(messenger, l10n.playlistSaveFailed);
    }
  }
}

Future<void> _undoSavedPlaylist(
  PlaylistStore store,
  ScaffoldMessengerState messenger,
  AppLocalizations l10n,
  String uid,
) async {
  try {
    await store.deletePlaylist(uid);
    if (messenger.mounted) showAppSnackBarOn(messenger, l10n.onlineSaveUndone);
  } on Object catch (e) {
    _log.warning('cloud save undo failed: ${e.runtimeType}');
    if (messenger.mounted) {
      showAppSnackBarOn(messenger, l10n.plScreensDeleteFailed);
    }
  }
}
