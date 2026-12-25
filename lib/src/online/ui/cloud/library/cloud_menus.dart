import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart'
    show Navigator, ScaffoldMessenger, ScaffoldMessengerState;

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../extension/state/extension_providers.dart';
import '../../../../library/domain/cloud/browse/browse_result.dart';
import '../../../../library/domain/membership/saved_items.dart' show SavedRef;
import '../../../../library/domain/playlists/playlist_models.dart';
import '../../../../library/state/cloud/browse/cloud_browse_providers.dart';
import '../../../../library/state/cloud/cloud_account_states_impl.dart'
    show cloudAvailabilityOf, readCloudSyncStatus;
import '../../../../library/ui/add_to_playlist/add_to_playlist.dart';
import '../../../../library/ui/membership/favorite_flows.dart';
import '../../../../library/ui/membership/remove_from_library_flow.dart';
import '../../../../library/ui/membership/saved_item_flows.dart';
import '../../../../library/ui/menus/copy_menu.dart';
import '../../../../library/ui/menus/go_to_menu.dart';
import '../../../../library/ui/menus/menu_action_runner.dart';
import '../../../../library/ui/menus/menu_items.dart';
import '../../../../library/ui/menus/menu_model.dart';
import '../../../../library/ui/menus/menu_page_presenter.dart';
import '../../../../library/ui/menus/menu_renderer.dart';
import '../../../../library/ui/menus/song_menu_header.dart';
import '../../../../library/ui/router_top_location.dart';
import '../../../../media/domain/play_context.dart';
import '../../../../media/domain/track_art.dart';
import '../../../../media/domain/track_id.dart';
import '../../../../playback/ui/track_block.dart';
import '../../../domain/paging/card_page_merge.dart' show maxPagedRows;
import '../../../state/actions/online_save_playlist.dart'
    show savedPlaylistName;
import '../../menus/online_menu_footer.dart'
    show menuPageWithFooter, onlineQueueButton;
import '../../menus/online_page_menu.dart';
import '../../menus/online_menu_present.dart' show readMenuFavorite;
import '../../menus/online_page_cancel.dart' show pageRouteOf;
import '../../menus/online_save_flow.dart'
    show guardOnlineLibrarySave, guardOnlinePlaylistSave;
import '../cloud_kinds.dart';
import '../cloud_routes.dart';
import 'cloud_cover.dart';
import 'cloud_play.dart';
import 'cloud_saved_actions.dart';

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

Future<bool?> _tryReadInLibrary(
  ProviderContainer container,
  String accountUid,
  String locator,
) async {
  try {
    final locators = await container
        .read(cloudLibraryLocatorsProvider)
        .read(accountUid, [locator])
        .timeout(menuLoadLimit);
    return locators.contains(locator);
  } on Object catch (e) {
    _log.warning('cloud library membership check failed: ${e.runtimeType}');
    return null;
  }
}

/// Builds the [MenuSpec] for a browsed cloud song (C).
///
/// - Group 2 (Save): "Add to library" when [inLibrary] == false.
/// - Group 3b (Go to + Copy): Album / Artist destinations (excluding own page)
///   + Copy (Title, Artist, Album; no Artist – Title, path or link).
/// - Group 4 (Advanced ›): A4 Remove ("Remove from library" when
///   [inLibrary] == true).
/// - Sticky 5-slot action bar: Next · Queue · Favorite (live in-place;
///   unfavoriting closes menu to confirm) · Playlist · Select (disabled).
MenuSpec buildCloudSongMenu({
  required AppLocalizations l10n,
  required CloudKind kind,
  required String accountUid,
  required String accountName,
  required CloudSongItem song,
  required bool? favorite,
  ValueListenable<bool>? favoriteLive,
  required bool? inLibrary,
  required String? localCoverKey,
  required Future<void> Function(BuildContext context, {required bool on})
  onSetFavorite,
  required Future<bool> Function(BuildContext context) onAddToPlaylist,
  required Future<void> Function(BuildContext context) onAddToLibrary,
  required Future<void> Function(BuildContext context) onRemoveFromLibrary,
  required VoidCallback onPlayNext,
  required VoidCallback onEnqueue,
  String? ownAlbumId,
  String? ownArtistId,
  TrackBlock? block,
}) {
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
  final coverRef = tags?.coverRef?.trim();
  final hasRemoteCover =
      localCoverKey == null && coverRef != null && coverRef.isNotEmpty;
  final albumArtistName =
      tags?.albumArtists.firstOrNull ?? tags?.artists.firstOrNull;

  final goResult = buildGoToRow(l10n, [
    if (showGoAlbum)
      GoDestination(
        kind: GoDestKind.album,
        name: albumName != null && albumName.isNotEmpty
            ? albumName
            : l10n.libraryMenuKindAlbum,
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
      GoDestination(
        kind: GoDestKind.artist,
        name: artistName != null && artistName.isNotEmpty
            ? artistName
            : l10n.libraryMenuKindArtist,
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
  ]);

  // Cloud songs copy only Title / Artist / Album (no Artist – Title, server
  // path, or link).
  final copyResult = buildCopyRow(
    l10n,
    songCopyFields(
      title: title,
      artist: artistName,
      album: albumName,
      includeArtistTitle: false,
    ),
  );
  final pages = <String, MenuPageSpec>{
    if (goResult.page != null) goToPageKey: goResult.page!,
    if (copyResult.page != null) copyPageKey: copyResult.page!,
  };

  final saveGroup = <MenuItemSpec>[
    if (inLibrary == false)
      MenuItemSpec(
        MenuItemId.library,
        icon: KIcons.addToLibrary,
        title: l10n.libraryMenuAddToLibrary,
        action: MenuAction.run(onAddToLibrary),
      ),
  ];
  final goCopyGroup = <MenuItemSpec>[?goResult.row, ?copyResult.row];
  final advanced = <List<MenuItemSpec>>[
    if (inLibrary == true)
      [
        MenuItemSpec(
          MenuItemId.library,
          icon: KIcons.removeFromLibrary,
          title: l10n.libraryMenuRemoveFromLibrary,
          action: MenuAction.run(onRemoveFromLibrary),
        ),
      ],
  ];

  final bar = MenuActionBarSpec(
    kind: MenuBarKind.song,
    playNext: onPlayNext,
    enqueue: onEnqueue,
    favoriteOn: favorite == true,
    favoriteLive: favoriteLive,
    favoriteDisabledReason: favorite == null
        ? l10n.libraryMenuBarStatusUnknown
        : null,
    favoriteToggle: favorite == null
        ? null
        : (currentOn) =>
              MenuAction.run((ctx) => onSetFavorite(ctx, on: !currentOn)),
    playlistAction: MenuAction.runOver(onAddToPlaylist),
    selectDisabledReason: l10n.libraryMenuBarNoSelect,
  );

  return MenuSpec(
    header: songMenuHeader(
      l10n,
      title: title,
      art: TrackArt.local(coverKey: localCoverKey, seed: song.locator),
      leadingBuilder: hasRemoteCover
          ? (_, side) => CloudCover(
              kind: kind,
              accountUid: accountUid,
              coverRef: coverRef,
              placeholderSeed: song.locator,
              dimension: side,
              radius: BorderRadius.circular(12),
              trackLocators: [song.locator],
              albumTitle: albumName,
              albumArtist: albumArtistName,
            )
          : null,
      artist: artistName,
      remote: true,
      sourceName: accountName,
      duration: cloudSongDuration(song),
      block: block,
    ),
    groups: withAdvanced(
      [saveGroup, goCopyGroup],
      advanced,
      l10n.libraryMenuAdvanced,
    ),
    advanced: advanced,
    pages: pages,
    actionBar: bar,
    favoriteClosesWhenOn: true,
    favoriteClosesWhenOff: inLibrary == false,
  );
}

/// Opens the action menu for a browsed cloud song (C).
Future<void> openCloudSongMenu(
  BuildContext context, {
  required CloudKind kind,
  required String accountUid,
  required String accountName,
  required CloudSongItem song,
  String? ownAlbumId,
  String? ownArtistId,
  bool viaKeyboard = false,
}) {
  ValueNotifier<bool>? liveFav;
  ProviderSubscription<AsyncValue<Set<String>>>? watchingFav;
  return presentMenuPage(
    context,
    (container, root) async {
      final runner = MenuActionRunner(container, root);
      final l10n = AppLocalizations.of(root);
      final (favorite, inLibrary) = await (
        readMenuFavorite(
          container,
          cloudFavoriteLocatorsProvider(accountUid),
          song.locator,
        ),
        // The songs of a scanned source come and go with their library folder.
        !kind.traits.scansIntoLibrary
            ? _tryReadInLibrary(container, accountUid, song.locator)
            : Future<bool?>.value(),
      ).wait;
      if (favorite != null) {
        liveFav = ValueNotifier(favorite);
        watchingFav = container.listen<AsyncValue<Set<String>>>(
          cloudFavoriteLocatorsProvider(accountUid),
          (_, next) {
            final locators = next.value;
            if (locators != null) {
              liveFav!.value = locators.contains(song.locator);
            }
          },
          fireImmediately: true,
        );
      }
      final title = cloudSongTitle(song);
      final tags = song.serverTags;
      final albumName = tags?.album?.trim();
      final localCoverKey = await _tryResolveLocalCoverKey(
        container,
        CloudBrowseCoverRequest(
          kind: kind.name,
          uid: accountUid,
          cardPx: 0,
          coverRef: tags?.coverRef,
          trackLocators: [song.locator],
          albumTitle: albumName,
          albumArtist:
              tags?.albumArtists.firstOrNull ?? tags?.artists.firstOrNull,
        ),
      );
      final sourceBlock = container.read(cloudSourceBlockProvider(kind.name));
      // A source this build cannot use has no status worth waiting for.
      final cloudStatus = sourceBlock != null
          ? null
          : await readCloudSyncStatus(container, accountUid);
      final block = cloudTrackBlock(l10n, (
        uid: accountUid,
        kind: kind.name,
        name: accountName,
        availability: cloudAvailabilityOf(
          removed: false,
          block: sourceBlock,
          gone: false,
          status: cloudStatus,
        ),
        block: sourceBlock,
        refreshesSongs: kind.traits.refreshesSongs,
      ));
      final spec = buildCloudSongMenu(
        l10n: l10n,
        kind: kind,
        accountUid: accountUid,
        accountName: accountName,
        song: song,
        favorite: favorite,
        favoriteLive: liveFav,
        inLibrary: inLibrary,
        localCoverKey: localCoverKey,
        ownAlbumId: ownAlbumId,
        ownArtistId: ownArtistId,
        block: block,
        onSetFavorite: (ctx, {required on}) => _setFavorite(
          container,
          ctx,
          accountUid: accountUid,
          song: song,
          on: on,
        ),
        onAddToPlaylist: (ctx) => _addToPlaylist(
          container,
          ctx,
          accountUid: accountUid,
          songs: [song],
          label: title,
        ),
        onAddToLibrary: (ctx) =>
            _addToLibrary(container, ctx, accountUid: accountUid, song: song),
        onRemoveFromLibrary: (ctx) => _removeFromLibrary(
          container,
          ctx,
          accountUid: accountUid,
          song: song,
          title: title,
        ),
        onPlayNext: () => unawaited(
          _queueSongs(
            container,
            root,
            runner,
            accountUid: accountUid,
            songs: [song],
            next: true,
          ),
        ),
        onEnqueue: () => unawaited(
          _queueSongs(
            container,
            root,
            runner,
            accountUid: accountUid,
            songs: [song],
            next: false,
          ),
        ),
      );
      return (renderMenu(spec, l10n, runner), runner);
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
  int? year,
  bool viaKeyboard = false,
}) {
  final originRoute = pageRouteOf(context);
  final savedKind = cloudSavedItemKind(kind, isPlaylist: isPlaylist);
  final SavedRef? savedRef = savedKind == null
      ? null
      : (sourceUid: accountUid, kind: savedKind, remoteId: id);
  return presentMenuPage(context, (container, root) async {
    final runner = MenuActionRunner(container, root);
    final l10n = AppLocalizations.of(root);
    final (localCoverKey, savedState) = await (
      _tryResolveLocalCoverKey(
        container,
        CloudBrowseCoverRequest(
          kind: kind.name,
          uid: accountUid,
          cardPx: 0,
          coverRef: coverRef,
          albumTitle: isPlaylist ? null : title,
          albumArtist: isPlaylist ? null : albumArtist,
        ),
      ),
      savedRef != null
          ? tryReadCloudSaved(container, savedRef, log: _log)
          : Future<bool?>.value(null),
    ).wait;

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

    Future<void> save(BuildContext ctx) => guardOnlinePlaylistSave(
      container,
      (
        accountUid: accountUid,
        kind: kind,
        isPlaylist: isPlaylist,
        remoteId: id,
      ),
      () async {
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
      },
    );

    final trimmedCoverRef = coverRef?.trim();
    final hasRemoteCover =
        localCoverKey == null &&
        trimmedCoverRef != null &&
        trimmedCoverRef.isNotEmpty;
    final spec = MenuSpec(
      header: MenuHeader(
        image: isPlaylist ? MenuImage.playlist : MenuImage.album,
        title: title,
        subtitle: subtitle,
        note: accountName,
        art: TrackArt.local(coverKey: localCoverKey, seed: id),
        leadingBuilder: hasRemoteCover
            ? (_, side) => CloudCover(
                kind: kind,
                accountUid: accountUid,
                coverRef: trimmedCoverRef,
                placeholderSeed: id,
                dimension: side,
                radius: BorderRadius.circular(12),
                placeholderIcon: isPlaylist ? KIcons.playlists : null,
                albumTitle: isPlaylist ? null : title,
                albumArtist: isPlaylist ? null : albumArtist,
              )
            : null,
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
          if (savedState case final isSaved?)
            MenuItemSpec(
              MenuItemId.library,
              icon: isSaved ? KIcons.removeFromLibrary : KIcons.addToLibrary,
              title: isSaved
                  ? l10n.libraryMenuRemoveFromLibrary
                  : l10n.libraryMenuAddToLibrary,
              action: MenuAction.run(
                (ctx) => isSaved
                    ? unsaveItemAndSay(
                        ctx,
                        savedRef!,
                        name: title,
                        container: container,
                      )
                    : _saveCardToLibrary(
                        container,
                        ctx,
                        originRoute: originRoute,
                        kind: kind,
                        accountUid: accountUid,
                        accountName: accountName,
                        savedKind: savedKind!,
                        id: id,
                        title: title,
                        isPlaylist: isPlaylist,
                        albumArtist: albumArtist,
                        year: year,
                      ),
              ),
            ),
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

/// Opens the ⋮ of a cloud album, artist or playlist page: at once. [loadSongs]
/// runs when a row that needs the songs is chosen; null means it failed (and
/// said so) or the page was left.
Future<void> openCloudPageMenu(
  BuildContext context, {
  CloudKind? kind,
  required String accountUid,
  required String accountName,
  String? remoteId,
  required String title,
  String? artistLine,
  int? year,
  int? songCount,
  required bool isPlaylist,
  bool isArtist = false,
  String? coverRef,
  String? albumArtist,
  required Future<List<CloudSongItem>?> Function() loadSongs,
  bool viaKeyboard = false,
}) {
  final savedKind = kind != null && remoteId != null
      ? cloudSavedItemKind(kind, isPlaylist: isPlaylist)
      : null;
  final SavedRef? savedRef = savedKind == null
      ? null
      : (sourceUid: accountUid, kind: savedKind, remoteId: remoteId!);
  return presentMenuPage(context, (container, root) async {
    final runner = MenuActionRunner(container, root);
    final l10n = AppLocalizations.of(root);
    final isAlbum = !isArtist && !isPlaylist;
    final (localCoverKey, savedState) = await (
      kind == null
          ? Future<String?>.value()
          : _tryResolveLocalCoverKey(
              container,
              CloudBrowseCoverRequest(
                kind: kind.name,
                uid: accountUid,
                cardPx: 0,
                coverRef: coverRef,
                albumTitle: isAlbum ? title : null,
                albumArtist: isAlbum ? albumArtist : null,
              ),
            ),
      savedRef != null
          ? tryReadCloudSaved(container, savedRef, log: _log)
          : Future<bool?>.value(),
    ).wait;
    final trimmedCover = coverRef?.trim();
    final line = artistLine?.trim() ?? '';
    final spec = buildOnlinePageMenu(
      l10n,
      header: MenuHeader(
        image: isArtist
            ? MenuImage.artist
            : isPlaylist
            ? MenuImage.playlist
            : MenuImage.album,
        title: title,
        subtitle: line.isEmpty ? null : line,
        note: accountName,
        art: TrackArt.local(coverKey: localCoverKey, seed: remoteId ?? title),
        leadingBuilder:
            kind == null ||
                localCoverKey != null ||
                trimmedCover == null ||
                trimmedCover.isEmpty
            ? null
            : (_, side) => CloudCover(
                kind: kind,
                accountUid: accountUid,
                coverRef: trimmedCover,
                placeholderSeed: remoteId ?? title,
                dimension: side,
                radius: BorderRadius.circular(12),
                circle: isArtist,
                placeholderIcon: isArtist
                    ? KIcons.artists
                    : isPlaylist
                    ? KIcons.playlists
                    : null,
                albumTitle: isAlbum ? title : null,
                albumArtist: isAlbum ? albumArtist : null,
              ),
      ),
      sourceName: accountName,
      saved: savedState ?? false,
      library: savedState != null && savedRef != null
          ? (ctx) => savedState
                ? unsaveItemAndSay(
                    ctx,
                    savedRef,
                    name: title,
                    container: container,
                  )
                : loadSongs().then((songs) async {
                    if (songs == null || !ctx.mounted) return;
                    await saveCloudSongsToLibrary(
                      container,
                      ctx,
                      accountUid: accountUid,
                      savedKind: savedKind!,
                      remoteId: remoteId!,
                      title: title,
                      artistLine: line,
                      year: year,
                      declaredSongCount: songCount,
                      songs: songs,
                    );
                  })
          : null,
      playlist: (ctx) async {
        final menuRoute = topRouteOf(Navigator.of(root, rootNavigator: true));
        final songs = await loadSongs();
        // The menu was closed while the songs loaded: no picker.
        if (songs == null ||
            !ctx.mounted ||
            (menuRoute != null &&
                (!menuRoute.isActive || !menuRoute.isCurrent))) {
          return false;
        }
        return _addToPlaylist(
          container,
          ctx,
          accountUid: accountUid,
          songs: songs,
          label: title,
        );
      },
      save: (ctx) => guardOnlinePlaylistSave(
        container,
        (
          accountUid: accountUid,
          kind: kind,
          isPlaylist: isPlaylist,
          remoteId: remoteId ?? 'title:$title',
        ),
        () async {
          final songs = await loadSongs();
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
        },
      ),
    );
    return (
      menuPageWithFooter(
        renderMenu(spec, l10n, runner),
        onlinePageFooter(l10n, ({required next}) async {
          final songs = await loadSongs();
          if (songs == null || !root.mounted) return;
          await _queueSongs(
            container,
            root,
            runner,
            accountUid: accountUid,
            songs: songs,
            next: next,
          );
        }),
      ),
      runner,
    );
  }, viaKeyboard: viaKeyboard);
}

/// Collects playable songs for an artist, capped at [maxPagedRows] unique
/// tracks. When [preferTopSongs] is true (default, for ▶ / ⤮), returns
/// [detail.topSongs] when non-empty, falling back to [detail.albums]. When
/// [preferTopSongs] is false (for the page's ⋮), fetches songs across all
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
        BrowseItems(:final value)
            when value.playlist.accountUid == accountUid &&
                value.playlist.id == id =>
          BrowseItems(value.songs),
        BrowseItems() => const BrowseFailure(
          SourceError(SourceErrorKind.protocol),
        ),
        BrowseOffline() => const BrowseOffline(),
        BrowseFailure(:final error) => BrowseFailure(error),
      };
    } else {
      final res = await service.album(accountUid, id, cancel: cancel);
      result = switch (res) {
        BrowseItems(:final value)
            when value.album.accountUid == accountUid && value.album.id == id =>
          BrowseItems(value.songs),
        BrowseItems() => const BrowseFailure(
          SourceError(SourceErrorKind.protocol),
        ),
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

Future<bool> _addToPlaylist(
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
    return false;
  }
  if (!context.mounted) return false;
  return showAddToPlaylist(
    context,
    AddToPlaylistRequest(tracks: ids, sourceLabel: label),
    stacked: true,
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

Future<void> _saveCardToLibrary(
  ProviderContainer container,
  BuildContext root, {
  required ModalRoute<Object?>? originRoute,
  required CloudKind kind,
  required String accountUid,
  required String accountName,
  required String savedKind,
  required String id,
  required String title,
  required bool isPlaylist,
  String? albumArtist,
  int? year,
}) => guardOnlineLibrarySave(
  container,
  (accountUid: accountUid, kind: savedKind, remoteId: id),
  () async {
    final l10n = AppLocalizations.of(root);
    final messenger = ScaffoldMessenger.maybeOf(root);
    final cancel = _cancelOnPop(originRoute);
    final service = container.read(libraryBrowseServiceProvider(kind.name));

    void showMessage(String msg) {
      if (messenger != null && messenger.mounted) {
        showAppSnackBarOn(messenger, msg);
      }
    }

    try {
      String resolvedTitle = title;
      String resolvedArtistLine = isPlaylist ? '' : (albumArtist?.trim() ?? '');
      int? resolvedYear = isPlaylist ? null : year;
      int? declaredCount;
      final BrowseResult<List<CloudSongItem>> result;
      if (isPlaylist) {
        final res = await service.playlist(accountUid, id, cancel: cancel);
        switch (res) {
          case BrowseItems(:final value):
            if (value.playlist.accountUid != accountUid ||
                value.playlist.id != id) {
              result = const BrowseFailure(
                SourceError(SourceErrorKind.protocol),
              );
            } else {
              resolvedTitle = value.playlist.name;
              declaredCount = value.playlist.songCount;
              result = BrowseItems(value.songs);
            }
          case BrowseOffline():
            result = const BrowseOffline();
          case BrowseFailure(:final error):
            result = BrowseFailure(error);
        }
      } else {
        final res = await service.album(accountUid, id, cancel: cancel);
        switch (res) {
          case BrowseItems(:final value):
            if (value.album.accountUid != accountUid || value.album.id != id) {
              result = const BrowseFailure(
                SourceError(SourceErrorKind.protocol),
              );
            } else {
              resolvedTitle = value.album.title;
              resolvedArtistLine =
                  value.album.artist?.trim() ?? albumArtist?.trim() ?? '';
              resolvedYear = value.album.year ?? year;
              declaredCount = value.album.songCount;
              result = BrowseItems(value.songs);
            }
          case BrowseOffline():
            result = const BrowseOffline();
          case BrowseFailure(:final error):
            result = BrowseFailure(error);
        }
      }
      if (cancel.isCancelled) return;
      switch (result) {
        case BrowseOffline():
          showMessage(l10n.cloudOfflineTitle);
          return;
        case BrowseFailure(:final error):
          showMessage(
            error.kind == SourceErrorKind.authFailed
                ? l10n.cloudAccountNeedsLoginTitle(accountName)
                : l10n.libraryAddToLibraryFailed,
          );
          return;
        case BrowseItems(:final value):
          if (!root.mounted) return;
          await saveCloudSongsToLibraryGuarded(
            container,
            root,
            accountUid: accountUid,
            savedKind: savedKind,
            remoteId: id,
            title: resolvedTitle,
            artistLine: resolvedArtistLine,
            year: resolvedYear,
            declaredSongCount: declaredCount,
            songs: value,
          );
      }
    } on Object catch (e) {
      if (cancel.isCancelled) return;
      _log.warning('cloud card library save failed: ${e.runtimeType}');
      showMessage(l10n.libraryAddToLibraryFailed);
    }
  },
);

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
  final unique = dedupeCloudSongs(songs);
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
  final writer = container.read(browseTrackWriterProvider);
  try {
    final saved = await writer.saveAsNewPlaylist(
      accountUid,
      name: name,
      songs: toSave,
    );
    if (!messenger.mounted) return;
    showAppSnackBarOn(
      messenger,
      capped
          ? l10n.onlineSavedCapped(name, maxPagedRows)
          : l10n.onlineSaved(name, saved.trackCount),
      actionLabel: l10n.libraryMenuUndo,
      onAction: () => unawaited(
        _undoSavedPlaylist(
          () => writer.undoSaveAsNewPlaylist(
            saved.playlistUid,
            saved.addedToLibrary,
          ),
          messenger,
          l10n,
        ),
      ),
    );
  } on Object catch (e) {
    _log.warning('cloud save playlist failed: ${e.runtimeType}');
    if (messenger.mounted) {
      showAppSnackBarOn(messenger, l10n.playlistSaveFailed);
    }
  }
}

Future<void> _undoSavedPlaylist(
  Future<bool> Function() undo,
  ScaffoldMessengerState messenger,
  AppLocalizations l10n,
) async {
  try {
    final undone = await undo();
    if (messenger.mounted) {
      showAppSnackBarOn(
        messenger,
        undone ? l10n.onlineSaveUndone : l10n.plScreensDeleteFailed,
      );
    }
  } on Object catch (e) {
    _log.warning('cloud save undo failed: ${e.runtimeType}');
    if (messenger.mounted) {
      showAppSnackBarOn(messenger, l10n.plScreensDeleteFailed);
    }
  }
}
