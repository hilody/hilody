import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart'
    show ScaffoldMessenger, ScaffoldMessengerState;

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../extension/domain/cloud_source_block.dart';
import '../../../../extension/state/extension_providers.dart';
import '../../../../library/domain/cloud/browse/browse_result.dart';
import '../../../../library/domain/membership/saved_items.dart' show SavedRef;
import '../../../../library/domain/playlists/playlist_models.dart';
import '../../../../library/state/cloud/browse/cloud_browse_providers.dart';
import '../../../../library/state/cloud/cloud_account_states_impl.dart'
    show
        CloudSyncStatus,
        SyncPhase,
        cloudAccountRemoved,
        cloudAvailabilityOf,
        readCloudSyncStatus;
import '../../../../library/ui/add_to_playlist/add_to_playlist.dart';
import '../../../../library/ui/membership/favorite_flows.dart';
import '../../../../library/ui/membership/remove_from_library_flow.dart';
import '../../../../library/ui/membership/saved_item_flows.dart';
import '../../../../library/ui/menus/copy_menu.dart';
import '../../../../library/ui/menus/go_to_menu.dart';
import '../../../../library/ui/menus/keep_rows.dart';
import '../../../../library/ui/menus/menu_action_runner.dart';
import '../../../../library/ui/menus/menu_layout.dart';
import '../../../../library/ui/menus/menu_model.dart';
import '../../../../library/ui/menus/menu_page_presenter.dart';
import '../../../../library/ui/menus/menu_renderer.dart';
import '../../../../library/ui/menus/song_menu_header.dart';
import '../../../../media/domain/cloud_account_states.dart';
import '../../../../media/domain/play_context.dart';
import '../../../../media/domain/track_art.dart';
import '../../../../media/domain/track_id.dart';
import '../../../../platform/state/network_cost_provider.dart';
import '../../../../playback/state/playback_data_providers.dart';
import '../../../../playback/state/stream_store_provider.dart'
    show readTrackCached;
import '../../../../playback/ui/track_block.dart';
import '../../../domain/paging/card_page_merge.dart' show maxPagedRows;
import '../../../domain/contract/online_card.dart' show OnlineCardKind;
import '../../../state/actions/online_save_playlist.dart'
    show savedPlaylistName;
import '../../menus/online_card_menu.dart';
import '../../menus/online_page_menu.dart';
import '../../menus/browse_song_menu.dart';
import '../../menus/online_menu_present.dart'
    show MenuFavoriteWatch, readMenuFavorite;
import '../../menus/online_song_info_tap.dart';
import '../../menus/online_page_cancel.dart' show pageRouteOf;
import '../../menus/online_save_flow.dart'
    show guardOnlineLibrarySave, guardOnlinePlaylistSave, guardedKeepIds;
import '../cloud_kinds.dart';
import '../cloud_routes.dart';
import 'cloud_cover.dart';
import 'cloud_play.dart';
import 'cloud_saved_actions.dart';
import 'cloud_track_resolve.dart';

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

Future<List<int>> existingCloudSongIds(
  ProviderContainer container,
  String accountUid,
  CloudSongItem song,
) async {
  final ids = await container.read(browseTrackWriterProvider).existingIds(
    accountUid,
    [song.locator],
  );
  return [for (final id in ids) id.value];
}

/// Read-only, even for a result that has never been played. The menu reuses
/// the same lazy ID lookup for its keep rows.
Future<TrackBlock?> browsedCloudBlock(
  ProviderContainer container,
  AppLocalizations l10n, {
  required CloudKind kind,
  required String accountUid,
  required String accountName,
  required Future<List<int>> Function() readIds,
}) async {
  const limit = Duration(milliseconds: 500);
  try {
    final sourceBlock = container.read(cloudSourceBlockProvider(kind.name));
    final offline = container.read(networkOfflineProvider);
    // The status read has its own limit. It is asked offline too: a stored
    // song must not hide that the account has to sign in again.
    final (removed, status) = await (
      cloudAccountRemoved(container, accountUid).timeout(limit),
      sourceBlock != null
          ? Future<CloudSyncStatus?>.value()
          : readCloudSyncStatus(container, accountUid),
    ).wait;
    final account = (
      uid: accountUid,
      kind: kind.name,
      name: accountName,
      availability: cloudAvailabilityOf(
        removed: removed,
        block: sourceBlock,
        gone: false,
        status: status,
        offline: offline,
      ),
      block: sourceBlock,
      refreshesSongs: kind.traits.refreshesSongs,
    );
    if (account.availability == CloudAvailability.available) return null;
    final copies = container.read(localCopiesProvider);
    final waits = waitsForNetwork(account.availability);
    var ids = const <int>[];
    var cached = false;
    if (waits || (copies != null && copies.ready.isNotEmpty)) {
      // One limit for both lookups. A song not read in time counts as neither
      // copied nor stored, so the block above stays.
      try {
        await () async {
          ids = await readIds();
          cached =
              waits &&
              ids.isNotEmpty &&
              !ids.any((id) => copies?.ready.containsKey(id) ?? false) &&
              await readTrackCached(container, ids);
        }().timeout(limit);
      } on Object catch (e) {
        _log.fine('stored song unknown: ${e.runtimeType}');
      }
    }
    final hasCopy = copies != null && ids.any(copies.ready.containsKey);
    final shown = shownWithCopy(
      account,
      hasCopy,
      lapsed:
          hasCopy &&
          sourceBlock == CloudSourceBlock.locked &&
          container.read(cloudSourceLapsedProvider(kind.name)),
    );
    return cloudTrackBlock(
      l10n,
      cached && status?.phase == SyncPhase.needsLogin
          ? shown.copyWith(availability: CloudAvailability.needsLogin)
          : shownWithCache(shown, cached),
      open: container.read(openCloudAccountProvider),
      reAdd: container.read(openCloudAccountReAddProvider),
    );
  } on Object catch (e) {
    _log.fine('cloud playback state unavailable: ${e.runtimeType}');
    return null;
  }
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
  bool anyAccount = false,
  bool viaKeyboard = false,
}) {
  final watch = MenuFavoriteWatch();
  return presentMenuPage(
    context,
    (container, root) async {
      // Outside its account's page: nothing picked here may move that page.
      if (anyAccount) {
        unawaited(keepViewedCloudAccount(container.read, accountUid));
      }
      final runner = MenuActionRunner(container, root);
      final l10n = AppLocalizations.of(root);
      // Before the first await: it holds [root] for later.
      final loadIds = _keepIds(
        container,
        root,
        accountUid: accountUid,
        kind: 'song',
        id: song.locator,
        load: (_) async => [song],
      );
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
      final liveFav = watch.start(
        container,
        cloudFavoriteLocatorsProvider(accountUid),
        song.locator,
        favorite,
      );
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
      late final rows = existingCloudSongIds(container, accountUid, song);
      // Started beside the account state read, so two slow reads do not add
      // up. It never fails.
      final keepRows = loadBrowsedKeepRows(
        container,
        l10n,
        title: title,
        readIds: () => rows,
        loadIds: loadIds,
      );
      final block = await browsedCloudBlock(
        container,
        l10n,
        kind: kind,
        accountUid: accountUid,
        accountName: accountName,
        readIds: () => rows,
      );
      final keep = await keepRows;
      final artistName = cloudSongArtist(song);
      final albumId = tags?.albumId?.trim();
      final artistId = tags?.artistId?.trim();
      final coverRef = tags?.coverRef?.trim();
      final hasRemoteCover =
          localCoverKey == null &&
          (coverRef != null && coverRef.isNotEmpty || song.listedCover);
      final spec = buildBrowseSongMenu(
        block: block,
        l10n: l10n,
        header: songMenuHeader(
          l10n,
          title: title,
          art: TrackArt.local(coverKey: localCoverKey, seed: song.locator),
          leadingBuilder: hasRemoteCover
              ? (_, side) => CloudCover(
                  kind: kind,
                  accountUid: accountUid,
                  anyAccount: anyAccount,
                  coverRef: coverRef,
                  placeholderSeed: song.locator,
                  dimension: side,
                  radius: BorderRadius.circular(12),
                  trackLocators: [song.locator],
                  fileLocator: song.listedCover ? song.locator : null,
                  albumTitle: albumName,
                  albumArtist:
                      tags?.albumArtists.firstOrNull ??
                      tags?.artists.firstOrNull,
                )
              : null,
          artist: artistName,
          remote: true,
          sourceName: accountName,
          duration: cloudSongDuration(song),
          block: block,
        ),
        keep: keep,
        goTo: [
          if (albumId != null && albumId.isNotEmpty && albumId != ownAlbumId)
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
          if (artistId != null &&
              artistId.isNotEmpty &&
              artistId != ownArtistId)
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
        ],
        // No Artist – Title, server path or link for a cloud song.
        copy: songCopyFields(
          title: title,
          artist: artistName,
          album: albumName,
          includeArtistTitle: false,
        ),
        favorite: favorite,
        favoriteLive: liveFav,
        library: switch (inLibrary) {
          true => BrowseLibraryState.inside,
          false => BrowseLibraryState.outside,
          // A scanned source, or a failed read: no row.
          null => BrowseLibraryState.none,
        },
        actions: BrowseSongActions(
          setFavorite: (ctx, {required on}) => _setFavorite(
            container,
            ctx,
            accountUid: accountUid,
            song: song,
            on: on,
          ),
          addToPlaylist: (ctx) => _addToPlaylist(
            container,
            ctx,
            accountUid: accountUid,
            songs: [song],
            label: title,
          ),
          addToLibrary: (ctx) =>
              _addToLibrary(container, ctx, accountUid: accountUid, song: song),
          removeFromLibrary: (ctx) => _removeFromLibrary(
            container,
            ctx,
            accountUid: accountUid,
            song: song,
            title: title,
          ),
          playNext: () => unawaited(
            queueCloudSongs(
              container,
              root,
              runner,
              accountUid: accountUid,
              songs: [song],
              next: true,
            ),
          ),
          enqueue: () => unawaited(
            queueCloudSongs(
              container,
              root,
              runner,
              accountUid: accountUid,
              songs: [song],
              next: false,
            ),
          ),
        ),
      );
      // One per menu, so its guard covers every tap on this menu's header.
      final infoTap = RemoteSongInfoOpener(
        container,
        () => resolveCloudTrack(container, accountUid, song),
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
    cleanup: watch.close,
    onMenuDisposed: watch.dispose,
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
  String? artistId,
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
    Future<List<CloudSongItem>?> fetchTracks({
      VoidCallback? onFailed,
      CancelToken? keep,
    }) {
      return _loadCardTracks(
        container,
        root,
        kind: kind,
        accountUid: accountUid,
        accountName: accountName,
        id: id,
        isPlaylist: isPlaylist,
        cancel: keep ?? _cancelOnPop(originRoute),
        keep: keep != null,
        onFailed: onFailed,
      );
    }

    final (localCoverKey, savedState, keep) = await (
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
      // Never fails, and writes and fetches nothing.
      loadBrowsedKeepRows(
        container,
        l10n,
        kind: isPlaylist ? 'playlist' : 'album',
        key: '$accountUid:$id',
        title: title,
        loadIds: _keepIds(
          container,
          root,
          accountUid: accountUid,
          kind: isPlaylist ? 'playlist' : 'album',
          id: id,
          load: (cancel) => fetchTracks(keep: cancel),
        ),
      ),
    ).wait;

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
      await queueCloudSongs(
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
    final spec = onlineCollectionMenu(
      l10n,
      kind: MenuKind.onlineCard,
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
      first: [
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
      saved: savedState ?? false,
      keep: keep,
      library: savedState == null
          ? null
          : (ctx) => savedState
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
      save: save,
      goTo: [
        GoDestination(
          kind: isPlaylist ? GoDestKind.playlist : GoDestKind.album,
          name: title,
          directTitle: isPlaylist ? l10n.playlistMenuGoTo : null,
          action: MenuAction.run((ctx) async {
            unawaited(
              ctx.push<void>(
                isPlaylist
                    ? cloudPlaylistPath(kind.name, accountUid, id)
                    : cloudAlbumPath(kind.name, accountUid, id),
                extra: isPlaylist
                    ? null
                    : CloudAlbumCard(
                        accountUid: accountUid,
                        id: id,
                        title: title,
                        artist: albumArtist,
                        artistId: artistId,
                        coverRef: coverRef,
                        year: year,
                      ),
              ),
            );
          }),
        ),
        ?_cloudArtistDestination(
          kind,
          accountUid: accountUid,
          artistId: isPlaylist ? null : artistId,
          name: albumArtist,
        ),
      ],
      copy: onlineCollectionCopy(
        kind: isPlaylist ? OnlineCardKind.playlist : OnlineCardKind.album,
        title: title,
        artist: albumArtist,
      ),
      actionBar: onlineCollectionBar(
        playNext: () => unawaited(queue(next: true)),
        enqueue: () => unawaited(queue(next: false)),
        noFavoriteReason: l10n.onlineMenuBarNoFavoriteAll,
        playlistLoad: () async {
          var failed = false;
          final songs = await fetchTracks(onFailed: () => failed = true);
          if (failed) throw const KMenuLoadFailed();
          if (songs == null) return null;
          return (ctx) => _addToPlaylist(
            container,
            ctx,
            accountUid: accountUid,
            songs: songs,
            label: title,
          );
        },
      ),
    );
    return (renderMenu(spec, l10n, runner), runner);
  }, viaKeyboard: viaKeyboard);
}

/// The artist row of a cloud album menu; null when the server gave no artist
/// id or name.
GoDestination? _cloudArtistDestination(
  CloudKind? kind, {
  required String accountUid,
  String? artistId,
  String? name,
}) {
  final id = artistId?.trim() ?? '';
  final artist = name?.trim() ?? '';
  if (kind == null || id.isEmpty || artist.isEmpty) return null;
  return GoDestination(
    kind: GoDestKind.artist,
    name: artist,
    action: MenuAction.run((ctx) async {
      unawaited(
        ctx.push<void>(
          cloudArtistPath(kind.name, accountUid, id),
          extra: CloudArtistCard(accountUid: accountUid, id: id, name: artist),
        ),
      );
    }),
  );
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
  String? artistId,
  required Future<List<CloudSongItem>?> Function({VoidCallback? onFailed})
  loadSongs,
  required VoidCallback onShuffle,
  VoidCallback? onPlay,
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
    final (localCoverKey, savedState, keep) = await (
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
      // Never fails, and writes and fetches nothing.
      isArtist || remoteId == null
          ? Future.value(const <MenuItemSpec>[])
          : loadBrowsedKeepRows(
              container,
              l10n,
              kind: isPlaylist ? 'playlist' : 'album',
              key: '$accountUid:$remoteId',
              title: title,
              loadIds: _keepIds(
                container,
                root,
                accountUid: accountUid,
                kind: isPlaylist ? 'playlist' : 'album',
                id: remoteId,
                load: (_) => loadSongs(),
              ),
            ),
    ).wait;
    final trimmedCover = coverRef?.trim();
    final line = artistLine?.trim() ?? '';
    Future<void> queue({required bool next}) async {
      final songs = await loadSongs();
      if (songs == null || !root.mounted) return;
      await queueCloudSongs(
        container,
        root,
        runner,
        accountUid: accountUid,
        songs: songs,
        next: next,
      );
    }

    final spec = buildOnlinePageMenu(
      l10n,
      kind: MenuKind.cloudPage,
      play: onPlay,
      shuffle: onShuffle,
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
      keep: keep,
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
      goTo: [
        ?_cloudArtistDestination(
          isAlbum ? kind : null,
          accountUid: accountUid,
          artistId: artistId,
          name: line,
        ),
      ],
      copy: onlineCollectionCopy(
        kind: isArtist
            ? OnlineCardKind.artist
            : isPlaylist
            ? OnlineCardKind.playlist
            : OnlineCardKind.album,
        title: title,
        artist: line,
      ),
      actionBar: onlineCollectionBar(
        playNext: () => unawaited(queue(next: true)),
        enqueue: () => unawaited(queue(next: false)),
        noFavoriteReason: l10n.onlinePageBarNoFavoriteAll,
        playlistLoad: () async {
          var failed = false;
          final songs = await loadSongs(onFailed: () => failed = true);
          if (failed) throw const KMenuLoadFailed();
          if (songs == null) return null;
          return (ctx) => _addToPlaylist(
            container,
            ctx,
            accountUid: accountUid,
            songs: songs,
            label: title,
          );
        },
      ),
    );
    return (renderMenu(spec, l10n, runner), runner);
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
  VoidCallback? onFailed,
}) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  void say(String message) => _sayLoadFailed(messenger, message, onFailed);
  if ((preferTopSongs && detail.topSongs.isNotEmpty) || detail.albums.isEmpty) {
    final seen = <String>{};
    final items = [
      for (final s in detail.topSongs)
        if (seen.add(s.locator)) s,
    ].take(maxPagedRows).toList();
    if (items.isNotEmpty) return items;
    if (detail.albums.isEmpty) {
      say(l10n.libraryNothingToPlay);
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
            say(l10n.cloudAccountNeedsLoginTitle(accountName));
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
    final msg = sawOffline
        ? l10n.cloudOfflineTitle
        : lastError != null
        ? l10n.libraryPlayFailed
        : l10n.libraryNothingToPlay;
    say(msg);
    return null;
  } on Object catch (e) {
    if (effectiveCancel.isCancelled) return null;
    _log.warning('cloud artist load failed: ${e.runtimeType}');
    say(l10n.libraryPlayFailed);
    return null;
  }
}

/// A toast, or [onFailed] instead: a caller that says it its own way.
void _sayLoadFailed(
  ScaffoldMessengerState? messenger,
  String message,
  VoidCallback? onFailed,
) {
  if (onFailed != null) return onFailed();
  if (messenger != null && messenger.mounted) {
    showAppSnackBarOn(messenger, message);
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
  bool keep = false,
  VoidCallback? onFailed,
}) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  void say(String message) => _sayLoadFailed(messenger, message, onFailed);
  final failed = keep ? l10n.libraryActionFailed : l10n.libraryPlayFailed;
  // A keep outlives the page: listened to for the whole read, else Riverpod
  // pauses the runner and it would miss an account switch.
  final held = keep
      ? container.listen(libraryBrowseServiceProvider(kind.name), (_, _) {})
      : null;
  try {
    final service = container.read(libraryBrowseServiceProvider(kind.name));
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
        say(l10n.cloudOfflineTitle);
        return null;
      case BrowseFailure(:final error):
        say(
          error.kind == SourceErrorKind.authFailed
              ? l10n.cloudAccountNeedsLoginTitle(accountName)
              : failed,
        );
        return null;
      case BrowseItems(:final value):
        if (value.isEmpty) {
          say(l10n.libraryNothingToPlay);
          return null;
        }
        return value;
    }
  } on Object catch (e) {
    _log.warning('cloud card load failed: ${e.runtimeType}');
    if (!cancel.isCancelled) say(failed);
    return null;
  } finally {
    held?.close();
  }
}

/// [KeepTarget.loadIds] of a browsed song, album or playlist: [load] gives the
/// songs (null = it failed and said so), then they get rows the way play does.
Future<List<int>?> Function() _keepIds(
  ProviderContainer container,
  BuildContext root, {
  required String accountUid,
  required String kind,
  required String id,
  required Future<List<CloudSongItem>?> Function(CancelToken cancel) load,
}) => guardedKeepIds(container, root, (accountUid, kind, id), (cancel) async {
  final l10n = AppLocalizations.of(root);
  final messenger = ScaffoldMessenger.maybeOf(root);
  final songs = await load(cancel);
  if (songs == null || cancel.isCancelled) return null;
  if (songs.isEmpty) {
    _sayLoadFailed(messenger, l10n.libraryNothingToPlay, null);
    return null;
  }
  try {
    final ids = await container
        .read(browseTrackWriterProvider)
        .ensureTrack(accountUid, songs);
    return [for (final id in ids) id.value];
  } on Object catch (e) {
    _log.warning('cloud keep write failed: ${e.runtimeType}');
    if (cancel.isCancelled) return null;
    _sayLoadFailed(messenger, l10n.libraryActionFailed, null);
    return null;
  }
});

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

Future<void> queueCloudSongs(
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
