import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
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
import '../../../../library/state/playlists/playlist_providers.dart';
import '../../../../library/ui/add_to_playlist/add_to_playlist.dart';
import '../../../../library/ui/membership/favorite_flows.dart';
import '../../../../library/ui/membership/remove_from_library_flow.dart';
import '../../../../library/ui/menus/menu_action_runner.dart';
import '../../../../library/ui/menus/menu_model.dart';
import '../../../../library/ui/menus/menu_page_presenter.dart';
import '../../../../library/ui/menus/menu_renderer.dart';
import '../../../../library/ui/menus/song_menu_header.dart';
import '../../../../media/domain/play_context.dart';
import '../../../../media/domain/track_art.dart';
import '../../../../media/domain/track_id.dart';
import '../../../../storage/domain/cloud/browse/cloud_cards.dart';
import '../../../../storage/domain/cloud/source_error.dart';
import '../../../domain/paging/card_page_merge.dart' show maxPagedRows;
import '../../../state/actions/online_save_playlist.dart'
    show savedPlaylistName;
import '../../menus/online_add_to_menu.dart'
    show OnlineAddToActions, buildOnlineAddToMenu;
import '../../menus/online_menu_footer.dart'
    show menuPageWithFooter, onlineQueueButton;
import '../../menus/online_page_cancel.dart' show pageRouteOf;
import '../cloud_kinds.dart';
import '../cloud_routes.dart';
import 'cloud_play.dart';

final _log = Logger('cloud.menus');

Future<String?> _tryResolveLocalCoverKey(
  ProviderContainer container,
  CloudBrowseCoverRequest request,
) async {
  try {
    return await container
        .read(localLibraryCoverKeyLookupProvider)(request)
        .timeout(menuLoadLimit, onTimeout: () => null);
  } on Object catch (e) {
    _log.fine('cloud menu cover key lookup skipped (${e.runtimeType})');
    return null;
  }
}

Future<bool> _tryReadInLibrary(
  ProviderContainer container,
  String accountUid,
  String locator,
) async {
  try {
    final locators = await container
        .read(cloudLibraryLocatorsProvider)
        .read(accountUid, [locator])
        .timeout(menuLoadLimit, onTimeout: () => const {});
    return locators.contains(locator);
  } on Object catch (e) {
    _log.warning('cloud library membership check failed: ${e.runtimeType}');
    return false;
  }
}

/// Opens the action menu for a browsed cloud song.
///
/// Offers Favorites, Add to playlist, Add / Remove from library (Subsonic
/// only), optional Go to album / Go to artist (when server ids are present and
/// differ from the current detail page), Play next, and Add to queue; omits
/// web link, radio, and download actions.
Future<void> openCloudSongMenu(
  BuildContext context, {
  required CloudKind kind,
  required String accountUid,
  required String accountName,
  required CloudSongItem song,
  String? ownAlbumId,
  String? ownArtistId,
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
  final showLibraryRow = kind == CloudKind.subsonic;
  final inLibrary =
      showLibraryRow &&
      await _tryReadInLibrary(container, accountUid, song.locator);
  final title = cloudSongTitle(song);
  final tags = song.serverTags;
  final artistName = cloudSongArtist(song);
  final albumName = tags?.album?.trim();
  final albumId = tags?.albumId?.trim();
  final artistId = tags?.artistId?.trim();
  final showGoAlbum =
      albumId != null && albumId.isNotEmpty && albumId != ownAlbumId;
  final showGoArtist =
      artistId != null && artistId.isNotEmpty && artistId != ownArtistId;
  final localCoverKey = await _tryResolveLocalCoverKey(
    container,
    CloudBrowseCoverRequest(
      kind: kind.name,
      uid: accountUid,
      cardPx: 0,
      coverRef: tags?.coverRef,
      trackLocators: [song.locator],
      albumTitle: albumName,
      albumArtist: tags?.albumArtists.firstOrNull ?? tags?.artists.firstOrNull,
    ),
  );
  final spec = MenuSpec(
    header: songMenuHeader(
      l10n,
      title: title,
      art: TrackArt.local(coverKey: localCoverKey, seed: song.locator),
      artist: artistName,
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
        if (showLibraryRow)
          inLibrary
              ? MenuItemSpec(
                  MenuItemId.library,
                  icon: KIcons.removeFromLibrary,
                  title: l10n.libraryMenuRemoveFromLibrary,
                  action: MenuAction.run(
                    (ctx) => _removeFromLibrary(
                      container,
                      ctx,
                      accountUid: accountUid,
                      song: song,
                      title: title,
                    ),
                  ),
                )
              : MenuItemSpec(
                  MenuItemId.library,
                  icon: KIcons.addToLibrary,
                  title: l10n.libraryMenuAddToLibrary,
                  action: MenuAction.run(
                    (ctx) => _addToLibrary(
                      container,
                      ctx,
                      accountUid: accountUid,
                      song: song,
                    ),
                  ),
                ),
      ],
      if (showGoAlbum || showGoArtist)
        [
          if (showGoAlbum)
            MenuItemSpec(
              MenuItemId.goAlbum,
              icon: KIcons.album,
              title: albumName != null && albumName.isNotEmpty
                  ? l10n.onlineGoToAlbum(albumName)
                  : l10n.libraryMenuGoAlbum,
              action: MenuAction.run((ctx) async {
                if (!ctx.mounted) return;
                await ctx.push<void>(
                  cloudAlbumPath(kind.name, accountUid, albumId),
                  extra: albumName != null && albumName.isNotEmpty
                      ? CloudAlbumCard(
                          accountUid: accountUid,
                          id: albumId,
                          title: albumName,
                          artist: artistName,
                          artistId: artistId,
                          coverRef: tags?.coverRef,
                        )
                      : null,
                );
              }),
            ),
          if (showGoArtist)
            MenuItemSpec(
              MenuItemId.goArtist,
              icon: KIcons.artists,
              title: artistName != null && artistName.isNotEmpty
                  ? l10n.onlineGoToArtist(artistName)
                  : l10n.libraryMenuGoArtist,
              action: MenuAction.run((ctx) async {
                if (!ctx.mounted) return;
                await ctx.push<void>(
                  cloudArtistPath(kind.name, accountUid, artistId),
                  extra: artistName != null && artistName.isNotEmpty
                      ? CloudArtistCard(
                          accountUid: accountUid,
                          id: artistId,
                          name: artistName,
                        )
                      : null,
                );
              }),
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
/// Tracks are fetched on demand only when an action is selected; no cancel
/// listener is attached unless an action actually starts a fetch.
Future<void> openCloudCardMenu(
  BuildContext context, {
  required CloudKind kind,
  required String accountUid,
  required String accountName,
  required String id,
  required String title,
  required bool isPlaylist,
  String? subtitle,
  String? coverRef,
  String? albumArtist,
  bool viaKeyboard = false,
}) {
  final originRoute = pageRouteOf(context);
  return presentMenuPage(context, (container, root) async {
    final runner = MenuActionRunner(container, root);
    final l10n = AppLocalizations.of(root);
    final localCoverKey = await _tryResolveLocalCoverKey(
      container,
      CloudBrowseCoverRequest(
        kind: kind.name,
        uid: accountUid,
        cardPx: 0,
        coverRef: coverRef,
        albumTitle: isPlaylist ? null : title,
        albumArtist: isPlaylist ? null : albumArtist,
      ),
    );

    Future<List<CloudSongItem>?> fetchTracks() {
      final cancel = _cancelOnPop(originRoute);
      return _loadCardTracks(
        container,
        root,
        kind: kind,
        accountUid: accountUid,
        accountName: accountName,
        id: id,
        isPlaylist: isPlaylist,
        cancel: cancel,
      );
    }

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
        art: TrackArt.local(coverKey: localCoverKey, seed: id),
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

/// Opens the "Add to…" menu on a cloud album, artist, or playlist detail hero.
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

/// Collects playable songs for an artist, capped at [maxPagedRows] unique
/// tracks. When [preferTopSongs] is true (default, for ▶ / ⤮), returns
/// [detail.topSongs] when non-empty, falling back to [detail.albums]. When
/// [preferTopSongs] is false (for "Thêm vào…"), fetches songs across all
/// [detail.albums] and appends any remaining [detail.topSongs]. Shows a
/// contextual toast on error or empty results.
Future<List<CloudSongItem>?> loadCloudArtistSongs(
  ProviderContainer container,
  BuildContext context, {
  required CloudKind kind,
  required String accountUid,
  required String accountName,
  required CloudArtistDetail detail,
  bool preferTopSongs = true,
  CancelToken? cancel,
}) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  if ((preferTopSongs && detail.topSongs.isNotEmpty) || detail.albums.isEmpty) {
    final seen = <String>{};
    final items = [
      for (final s in detail.topSongs)
        if (seen.add(s.locator)) s,
    ].take(maxPagedRows).toList();
    if (items.isNotEmpty) return items;
    if (detail.albums.isEmpty) {
      if (messenger != null && messenger.mounted) {
        showAppSnackBarOn(messenger, l10n.libraryNothingToPlay);
      }
      return null;
    }
  }
  final effectiveCancel = cancel ?? _cancelOnPop(pageRouteOf(context));
  final service = container.read(libraryBrowseServiceProvider(kind.name));
  final seen = <String>{};
  final collected = <CloudSongItem>[];
  SourceError? lastError;
  var sawOffline = false;
  try {
    for (final album in detail.albums) {
      if (effectiveCancel.isCancelled || collected.length >= maxPagedRows) {
        break;
      }
      final result = await service.album(
        accountUid,
        album.id,
        cancel: effectiveCancel,
      );
      if (effectiveCancel.isCancelled) return null;
      switch (result) {
        case BrowseItems(:final value):
          for (final song in value.songs) {
            if (collected.length >= maxPagedRows) break;
            if (seen.add(song.locator)) collected.add(song);
          }
        case BrowseOffline():
          sawOffline = true;
        case BrowseFailure(:final error):
          if (error.kind == SourceErrorKind.authFailed) {
            if (messenger != null && messenger.mounted) {
              showAppSnackBarOn(
                messenger,
                l10n.cloudAccountNeedsLoginTitle(accountName),
              );
            }
            return null;
          }
          lastError = error;
      }
      if (sawOffline) break;
    }
    if (effectiveCancel.isCancelled) return null;
    if (!preferTopSongs &&
        collected.isNotEmpty &&
        collected.length < maxPagedRows) {
      for (final song in detail.topSongs) {
        if (collected.length >= maxPagedRows) break;
        if (seen.add(song.locator)) collected.add(song);
      }
    }
    if (collected.isNotEmpty) return collected;
    if (messenger != null && messenger.mounted) {
      final msg = sawOffline
          ? l10n.cloudOfflineTitle
          : lastError != null
          ? l10n.libraryPlayFailed
          : l10n.libraryNothingToPlay;
      showAppSnackBarOn(messenger, msg);
    }
    return null;
  } on Object catch (e) {
    if (effectiveCancel.isCancelled) return null;
    _log.warning('cloud artist load failed: ${e.runtimeType}');
    if (messenger != null && messenger.mounted) {
      showAppSnackBarOn(messenger, l10n.libraryPlayFailed);
    }
    return null;
  }
}

CancelToken _cancelOnPop(ModalRoute<Object?>? route) {
  final cancel = CancelToken();
  if (route != null && !route.isFirst) {
    unawaited(route.popped.then((_) => cancel.cancel()));
  }
  return cancel;
}

Future<List<CloudSongItem>?> _loadCardTracks(
  ProviderContainer container,
  BuildContext context, {
  required CloudKind kind,
  required String accountUid,
  required String accountName,
  required String id,
  required bool isPlaylist,
  required CancelToken cancel,
}) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final service = container.read(libraryBrowseServiceProvider(kind.name));
  try {
    final BrowseResult<List<CloudSongItem>> result;
    if (isPlaylist) {
      final res = await service.playlist(accountUid, id, cancel: cancel);
      result = switch (res) {
        BrowseItems(:final value) => BrowseItems(value.songs),
        BrowseOffline() => const BrowseOffline(),
        BrowseFailure(:final error) => BrowseFailure(error),
      };
    } else {
      final res = await service.album(accountUid, id, cancel: cancel);
      result = switch (res) {
        BrowseItems(:final value) => BrowseItems(value.songs),
        BrowseOffline() => const BrowseOffline(),
        BrowseFailure(:final error) => BrowseFailure(error),
      };
    }
    if (cancel.isCancelled) return null;
    switch (result) {
      case BrowseOffline():
        if (messenger != null && messenger.mounted) {
          showAppSnackBarOn(messenger, l10n.cloudOfflineTitle);
        }
        return null;
      case BrowseFailure(:final error):
        if (messenger != null && messenger.mounted) {
          showAppSnackBarOn(
            messenger,
            error.kind == SourceErrorKind.authFailed
                ? l10n.cloudAccountNeedsLoginTitle(accountName)
                : l10n.libraryPlayFailed,
          );
        }
        return null;
      case BrowseItems(:final value):
        if (value.isEmpty) {
          if (messenger != null && messenger.mounted) {
            showAppSnackBarOn(messenger, l10n.libraryNothingToPlay);
          }
          return null;
        }
        return value;
    }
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
  final messenger = ScaffoldMessenger.maybeOf(context);
  final List<TrackId> ids;
  try {
    ids = await container.read(browseTrackWriterProvider).ensureTrack(
      accountUid,
      [song],
    );
  } on Object catch (e) {
    _log.warning('cloud favorite failed: ${e.runtimeType}');
    if (messenger != null && messenger.mounted) {
      showAppSnackBarOn(messenger, l10n.libraryFavoriteFailed);
    }
    return;
  }
  if (!context.mounted) return;
  if (on) {
    await favoriteAndSay(
      context,
      ids,
      fallbackToast: l10n.onlineFavoriteAdded,
      container: container,
    );
  } else {
    await unfavoriteAndSay(
      context,
      ids,
      singleTitle: cloudSongTitle(song),
      container: container,
    );
  }
}

Future<void> _addToLibrary(
  ProviderContainer container,
  BuildContext context, {
  required String accountUid,
  required CloudSongItem song,
}) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    final result = await container.read(browseTrackWriterProvider).addToLibrary(
      accountUid,
      [song],
    );
    if (result.added > 0 && messenger != null && messenger.mounted) {
      showAppSnackBarOn(messenger, l10n.libraryAddedToLibrary);
    }
  } on Object catch (e) {
    _log.warning('cloud add to library failed: ${e.runtimeType}');
    if (messenger != null && messenger.mounted) {
      showAppSnackBarOn(messenger, l10n.libraryAddToLibraryFailed);
    }
  }
}

Future<void> _removeFromLibrary(
  ProviderContainer container,
  BuildContext context, {
  required String accountUid,
  required CloudSongItem song,
  required String title,
}) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final List<TrackId> ids;
  try {
    ids = await container.read(browseTrackWriterProvider).ensureTrack(
      accountUid,
      [song],
    );
  } on Object catch (e) {
    _log.warning('cloud remove from library failed: ${e.runtimeType}');
    if (messenger != null && messenger.mounted) {
      showAppSnackBarOn(messenger, l10n.libraryRemoveFailed);
    }
    return;
  }
  if (!context.mounted) return;
  await removeFromLibraryAndSay(context, ids, singleTitle: title);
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
  final seen = <String>{};
  final unique = [
    for (final s in songs)
      if (seen.add(s.locator)) s,
  ];
  if (unique.isEmpty) return;
  final capped = unique.length > maxPagedRows;
  final toSave = capped ? unique.take(maxPagedRows).toList() : unique;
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
        .ensureTrack(accountUid, toSave);
    final uid = await store.createPlaylist(name: name, tracks: ids);
    if (!messenger.mounted) return;
    showAppSnackBarOn(
      messenger,
      capped
          ? l10n.onlineSavedCapped(name, maxPagedRows)
          : l10n.onlineSaved(name, ids.length),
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
