import 'dart:async';

import 'package:flutter/widgets.dart'
    show BuildContext, ValueNotifier, VoidCallback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../../l10n/gen/app_localizations.dart';
// reuse-ok: ui-no-data: appDatabaseProvider, for the menu queries
import '../../../database/state/database_providers.dart';
import '../../../extension/domain/cloud_source_block.dart';
import '../../../extension/state/extension_providers.dart';
import '../../../foundation/path/posix_path.dart' show normalizeRootPath;
import '../../../media/domain/library_keys.dart';
import '../../../media/domain/track_art.dart';
import '../../../media/domain/track_id.dart';
import '../../../media/domain/track_info.dart';
import '../../../platform/state/file_manager_provider.dart';
import '../../../playback/state/playback_data_providers.dart';
import '../../../playback/state/stream_store_provider.dart'
    show readTrackCached;
import '../../../playback/ui/track_block.dart'
    show shownWithCache, shownWithCopy, waitsForNetwork;
// reuse-ok: ui-no-data: queries artistAlbums, albumOwners, groupTotals
import '../../data/browse/detail_queries.dart';
// reuse-ok: ui-no-data: queries albumSummaries, artistSummaries
import '../../data/browse/album_artist_queries.dart';
// reuse-ok: ui-no-data: queries trackLinks, foldersOf
import '../../data/browse/menu_queries.dart';
// reuse-ok: ui-no-data: queries songIds: what a menu plays or adds
import '../../data/browse/song_ids_query.dart';
import '../../domain/browse/browse_items.dart';
import '../../domain/browse/list_sort.dart';
import '../../domain/browse/sort_order.dart';
import '../../domain/browse/song_scope.dart';
import '../../domain/music_folder.dart';
import '../../domain/browse/folder_tree.dart';
import '../../state/menus/other_source_entry.dart';
import '../../state/browse/list_prefs_providers.dart';
import '../../state/browse/song_list_providers.dart';
import '../../state/browse/selection_providers.dart';
import '../../state/edit/track_edits_providers.dart';
import '../../state/cloud/cloud_account_states_impl.dart'
    show readCloudAccountState;
import '../../state/favorites_providers.dart';
import '../../state/membership/membership_providers.dart';
import '../../state/music_folders_providers.dart';
import '../../state/track_search_provider.dart';
import '../browse/group_play.dart';
import '../browse/library_labels.dart';
import '../folders/folder_play.dart';
import 'album_menu.dart';
import 'ask_ai_entry.dart';
import 'artist_menu.dart';
import 'folder_menu.dart';
import 'group_menu.dart';
import 'keep_rows.dart';
import 'menu_model.dart';
import 'menu_origin.dart';
import 'menu_page_presenter.dart' show menuLoadLimit;
import 'online_menu_facts_loader.dart';
import 'selection_menu.dart';
import 'song_lyrics_entry.dart';
import 'song_menu.dart';

final _log = Logger('library.menu');

/// Loads what a menu shows, once, before it opens: no half-filled rows and no
/// rows that change under the user's finger. Each function reads the database
/// directly (one-shot reads, no provider that could dispose mid-load) and
/// hands plain data to the pure builder of its kind.

/// The first value of [provider]. A provider nobody listens to is paused, so
/// the read holds a listener until the value is there or [limit] expires.
Future<T> _first<T>(
  ProviderContainer container,
  StreamProvider<T> provider, {
  Duration? limit,
}) async {
  final hold = container.listen(provider, (_, _) {});
  try {
    final future = container.read(provider.future);
    return limit == null ? await future : await future.timeout(limit);
  } finally {
    hold.close();
  }
}

/// How long a menu waits for the list of music folders before it opens
/// without paths (rows that need one are then inert).
const _foldersWait = Duration(seconds: 2);

/// The platform facts and folder paths every builder needs.
///
/// [trash] defaults to the platform's [FileManager.canTrash] capability so the
/// delete/trash label follows the OS rather than window width.
/// [optionalLimit] shortens the reads a menu can open without.
Future<MenuEnv> loadMenuEnv(
  ProviderContainer container,
  AppLocalizations l10n, {
  bool? trash,
  Duration? optionalLimit,
}) async {
  List<MusicFolder> folders;
  try {
    folders = await _first(
      container,
      musicFoldersProvider,
      limit: optionalLimit ?? _foldersWait,
    );
  } on TimeoutException {
    folders = const [];
  } on Object catch (e) {
    _log.warning('music folders for a menu failed: ${e.runtimeType}');
    folders = const [];
  }
  final files = container.read(fileManagerProvider);
  return MenuEnv(
    optionalLimit: optionalLimit,
    l10n: l10n,
    canReveal: files.canReveal,
    trash: trash ?? files.canTrash,
    askAi: container.read(askAiEntryProvider),
    pathOf: (folder) {
      for (final f in folders) {
        if (f.sourceId != folder.sourceId) continue;
        final root = normalizeRootPath(f.root);
        return folder.folderKey.isEmpty ? root : '$root/${folder.folderKey}';
      }
      return null;
    },
  );
}

/// [env] with "Ask AI" dimmed, with its reason, when every one of [ids] is of
/// a source kept from the AI. [song]: the menu of one song.
Future<MenuEnv> menuEnvForAi(
  ProviderContainer container,
  MenuEnv env,
  List<TrackId> ids, {
  bool song = false,
}) async {
  if (env.askAi == null) return env;
  final blocked = await allBlockedFromAi(
    container.read(aiSourceFilterProvider),
    [for (final id in ids) id.value],
  );
  if (!blocked) return env;
  return env.withAiBlocked(
    song ? env.l10n.libraryAiNotForSong : env.l10n.libraryAiNotForSongs,
  );
}

/// The item of a menu (a song, an album, an artist, later a playlist) left
/// the library before its data was read. Not a fault: the menu shows "no
/// longer in your library" instead of a load failure.
class ItemGoneException implements Exception {
  const ItemGoneException(this.what);

  /// What is gone, for the log: `track 4`, `album <key>`.
  final String what;

  @override
  String toString() => '$what is gone';
}

Future<MenuSpec> songMenuSpec(
  ProviderContainer container,
  MenuEnv env,
  TrackInfo info,
  MenuOrigin origin, {
  Future<bool> Function(BuildContext context)? openLyrics,
  VoidCallback? beforeNavigate,
  ValueNotifier<String>? liveLyricsLabel,
  void Function(VoidCallback stop)? onLyricsWatch,
  bool Function()? abandoned,
  int? queueEntryId,
}) async {
  final db = container.read(appDatabaseProvider);
  final links = await trackLinks(
    db,
    info.id,
    songsDirectly: _songsDirectly(container),
    hasSource: _hasSource(container),
  );
  if (links == null) throw ItemGoneException('track ${info.id}');
  final favorites = await _first(
    container,
    favoriteTrackIdsProvider,
    limit: menuLoadLimit,
  );
  final inLibrary = info.status == TrackAvailability.remote
      ? (await container.read(libraryMembershipProvider).inLibraryOf([info.id]))
            .contains(info.id)
      : false;
  final entry = container.read(songLyricsEntryProvider);
  String? lyricsLabel;
  if (entry != null) {
    try {
      lyricsLabel = await entry.label(db, container, info.id, env.l10n);
    } on Object catch (e, s) {
      // The row stays, without a subtitle; the menu still opens.
      _log.warning('lyrics label of track ${info.id.value} failed', e, s);
    }
    // Nobody is left to show it: no write, no watch.
    if (liveLyricsLabel != null && !(abandoned?.call() ?? false)) {
      liveLyricsLabel.value = lyricsLabel ?? '';
      onLyricsWatch?.call(
        entry.watchLabel(db, container, info.id, env.l10n, (next) {
          liveLyricsLabel.value = next ?? '';
        }),
      );
    }
  }
  // Started beside the account state read, so two slow reads do not add up.
  // It never fails.
  final keepRows = loadKeepRows(
    container,
    env,
    [info.id],
    hasCloud: isCloudTrack(info),
    title: info.title,
  );
  // Read once: a late second answer must not undo the first.
  late final stored = readTrackCached(container, [info.id.value]);
  final cloud = await readCloudAccountState(
    container,
    info,
    sourceName: links.sourceName,
    sourceRemoved: links.sourceRemoved,
    limit: env.optionalLimit ?? const Duration(milliseconds: 500),
    readCached: () => stored,
  );
  final keep = await keepRows;
  final aiEnv = await menuEnvForAi(container, env, [info.id], song: true);
  final shown = cloud == null
      ? null
      : shownWithCopy(
          cloud,
          container
                  .read(localCopiesProvider)
                  ?.ready
                  .containsKey(info.id.value) ??
              false,
          lapsed:
              cloud.block == CloudSourceBlock.locked &&
              container.read(cloudSourceLapsedProvider(cloud.kind)),
        );
  return buildSongMenu(
    SongMenuData(
      info: info,
      keep: keep,
      links: links,
      favorite: favorites.contains(info.id),
      selected: container.read(librarySelectionProvider).set.contains(info.id),
      inLibrary: inLibrary,
      lyricsLabel: lyricsLabel,
      liveLyricsLabel: entry == null ? null : liveLyricsLabel,
      online: await loadOnlineMenuFacts(
        container,
        info,
        links,
        limit: env.optionalLimit,
      ),
      otherSource: info.remote == null
          ? null
          : await container
                .read(otherSourceEntryProvider)
                ?.offer(
                  container,
                  env.l10n,
                  info,
                  queueEntryId: queueEntryId,
                  limit: env.optionalLimit,
                ),
      cloud: shown == null
          ? null
          : shownWithCache(
              shown,
              waitsForNetwork(shown.availability) && await stored,
            ),
      openLyrics:
          openLyrics ??
          (entry == null
              ? null
              : (ctx) =>
                    entry.open(ctx, info.id, beforeNavigate: beforeNavigate)),
    ),
    origin,
    aiEnv,
  );
}

Future<MenuSpec> albumMenuSpec(
  ProviderContainer container,
  MenuEnv env,
  AlbumKey key,
  MenuOrigin origin,
) async {
  final db = container.read(appDatabaseProvider);
  final scope = SongScope.album(key);
  final encoded = key.encode();
  final album = (await albumSummaries(
    db,
    scope: scope,
  )).where((a) => a.key == encoded).firstOrNull;
  if (album == null) throw ItemGoneException('album $encoded');
  // Play takes the songs in the sort the album page shows.
  Future<List<TrackId>> idsNow() => songIds(
    db,
    scope,
    container.read(
      detailSortProvider((list: BrowseList.albumTracks, item: encoded)),
    ),
    '',
  );
  final ids = await idsNow();
  final aiEnv = await menuEnvForAi(container, env, ids);
  return buildAlbumMenu(
    AlbumMenuData(
      album: album,
      key: key,
      owners: await albumOwners(db, key),
      ids: ids,
      canEdit: await container.read(tagEditorStoreProvider).anyEditable(ids),
      editIds: idsNow,
      keep: await loadKeepRows(
        container,
        env,
        ids,
        kind: 'album',
        key: encoded,
        title: album.title,
      ),
      folders: await foldersOf(
        db,
        scope,
        songsDirectly: _songsDirectly(container),
        hasSource: _hasSource(container),
      ),
      kinds: await container.read(libraryMembershipProvider).kindsOf(scope),
    ),
    origin,
    aiEnv,
  );
}

bool Function(String kind) _songsDirectly(ProviderContainer container) =>
    container.read(songsDirectlyKindsProvider).contains;

bool Function(String kind) _hasSource(ProviderContainer container) {
  try {
    final registry = container.read(extensionRegistryProvider);
    return (kind) => registry.cloudSource(kind) != null;
  } on Object catch (e) {
    // Tests without a registry end up here, so not a warning.
    _log.fine('source registry failed: ${e.runtimeType}');
    return (_) => true;
  }
}

Future<MenuSpec> artistMenuSpec(
  ProviderContainer container,
  MenuEnv env,
  ArtistKey key,
  MenuOrigin origin,
) async {
  final db = container.read(appDatabaseProvider);
  final encoded = key.encode();
  final found = (await artistSummaries(
    db,
    scope: SongScope.artist(key),
  )).where((a) => a.key == encoded).firstOrNull;
  final albums = await artistAlbums(db, key);
  var artist = found;
  if (artist == null) {
    // Only an album artist: no track of its own, the albums name it.
    if (albums.isEmpty) {
      throw ItemGoneException('artist $encoded');
    }
    final allOwn = albums.allOwn;
    final named = await albumArtistName(db, key) ?? allOwn.firstOrNull?.artist;
    final totals = await groupTotals(db, SongScope.albumArtist(key));
    artist = ArtistSummary(
      key: encoded,
      name: named != null && named.isNotEmpty ? named : key.key,
      trackCount: totals.tracks,
      albumCount: allOwn.length,
      durationMs: totals.durationMs,
      coverKey: allOwn.map((a) => a.coverKey).nonNulls.firstOrNull,
    );
  }
  // An artist with no song of its own plays what its albums hold.
  final scope = found != null
      ? SongScope.artist(key)
      : SongScope.albumArtist(key);
  // Play takes the songs in the sort the artist page shows.
  final ids = await songIds(
    db,
    scope,
    container.read(
      detailSortProvider((list: BrowseList.detailSongs, item: encoded)),
    ),
    '',
  );
  final aiEnv = await menuEnvForAi(container, env, ids);
  return buildArtistMenu(
    ArtistMenuData(
      artist: artist,
      key: key,
      albums: albums,
      ids: ids,
      folders: await foldersOf(
        db,
        scope,
        songsDirectly: _songsDirectly(container),
        hasSource: _hasSource(container),
      ),
      kinds: await container.read(libraryMembershipProvider).kindsOf(scope),
    ),
    origin,
    aiEnv,
  );
}

Future<MenuSpec> composerMenuSpec(
  ProviderContainer container,
  MenuEnv env,
  ArtistKey key,
  MenuOrigin origin,
) async {
  final db = container.read(appDatabaseProvider);
  final encoded = key.encode();
  final scope = SongScope.composer(key);
  final composer = (await artistSummaries(
    db,
    scope: scope,
    role: ArtistRole.composer,
  )).where((a) => a.key == encoded).firstOrNull;
  if (composer == null) throw ItemGoneException('composer $encoded');
  return buildComposerMenu(
    ComposerMenuData(
      composer: composer,
      key: key,
      ids: await songIds(
        db,
        scope,
        container.read(
          detailSortProvider((
            list: BrowseList.detailSongs,
            item: 'composer:$encoded',
          )),
        ),
        '',
      ),
    ),
    origin,
    env,
  );
}

Future<MenuSpec> _groupMenuSpec(
  ProviderContainer container,
  MenuEnv env,
  GroupMenuKind kind,
  String? key,
  String name,
  SongScope scope,
  String detailItem,
  MenuOrigin origin,
) async {
  final db = container.read(appDatabaseProvider);
  final totals = await groupTotals(db, scope);
  // Play takes the songs in the sort of the group's page.
  final sort = container.read(
    detailSortProvider((list: BrowseList.detailSongs, item: detailItem)),
  );
  return buildGroupMenu(
    GroupMenuData(
      kind: kind,
      key: key,
      name: name,
      ids: await songIds(db, scope, sort, ''),
      albums: await albumSummaries(db, scope: scope, newestFirst: true),
      folders: await foldersOf(
        db,
        scope,
        songsDirectly: _songsDirectly(container),
        hasSource: _hasSource(container),
      ),
      durationMs: totals.durationMs,
    ),
    origin,
    env,
  );
}

Future<MenuSpec> genreMenuSpec(
  ProviderContainer container,
  MenuEnv env,
  String genreKey,
  String name,
  MenuOrigin origin,
) => _groupMenuSpec(
  container,
  env,
  GroupMenuKind.genre,
  genreKey,
  name,
  SongScope.genre(genreKey),
  genreDetailItem(genreKey),
  origin,
);

Future<MenuSpec> languageMenuSpec(
  ProviderContainer container,
  MenuEnv env,
  String? code,
  MenuOrigin origin,
) => _groupMenuSpec(
  container,
  env,
  GroupMenuKind.language,
  code,
  languageDisplayName(env.l10n, code),
  SongScope.language(code),
  languageDetailItem(code),
  origin,
);

Future<MenuSpec> folderMenuSpec(
  ProviderContainer container,
  MenuEnv env, {
  required FolderRootSource folder,
  required String key,
  required String name,
  required int subfolders,
  required bool flat,
  required MenuOrigin origin,
  String? excludeKey,
}) async {
  final db = container.read(appDatabaseProvider);
  final sort = SortOrder.by(SortCriterion.title);
  final direct = await songIds(
    db,
    folderPlayScope(folder.sourceId, key, flat: folder.directOnly(key)),
    sort,
    '',
  );
  final all = flat
      ? direct
      : await songIds(db, folderPlayScope(folder.sourceId, key), sort, '');
  // The length of what Play takes (the folder with its subfolders, or only
  // its own songs in the flat view).
  final totals = await groupTotals(
    db,
    folderPlayScope(folder.sourceId, key, flat: flat && folder.directOnly(key)),
  );
  return buildFolderMenu(
    FolderMenuData(
      folder: folder,
      key: key,
      name: name,
      ids: all,
      directIds: direct,
      subfolders: subfolders,
      durationMs: totals.durationMs,
      excludeKey: excludeKey,
      flat: flat,
    ),
    origin,
    env,
  );
}

Future<MenuSpec> selectionMenuSpec(
  ProviderContainer container,
  MenuEnv env,
) async {
  final db = container.read(appDatabaseProvider);
  final selection = container.read(librarySelectionProvider);
  final measured = await selectionDuration(db, selection.ids);
  final gone = measured.absent.toSet();
  // Tracks that vanished since they were picked drop out of the selection
  // and the menu.
  if (gone.isNotEmpty) {
    container.read(librarySelectionProvider.notifier).removeAll(gone);
  }
  final ids = [
    for (final id in selection.ids)
      if (!gone.contains(id)) id,
  ];
  final favorites = await _first(
    container,
    favoriteTrackIdsProvider,
    limit: menuLoadLimit,
  );
  List<String> titles = const [];
  List<TrackArt> covers = const [];
  if (ids.isNotEmpty) {
    try {
      final rows = await container.read(trackRowLoaderProvider)(
        ids.take(12).toList(),
      );
      titles = [for (final row in rows) row.title];
      covers = [for (final row in rows.take(4)) TrackArt.of(row)];
    } on Object catch (e, s) {
      _log.warning('selection track rows failed', e, s);
    }
  }
  final kinds = ids.isEmpty
      ? (local: 0, remote: 0)
      : await container
            .read(libraryMembershipProvider)
            .impactOf(ids)
            .then(
              (i) =>
                  (local: i.localIds.length, remote: i.remoteInLibrary.length),
            );
  final aiIds = env.askAi == null
      ? null
      : await allowedForAi(container.read(aiSourceFilterProvider), [
          for (final id in ids) id.value,
        ]);
  return buildSelectionMenu(
    SelectionMenuData(
      ids: ids,
      canEdit: await container.read(tagEditorStoreProvider).anyEditable(ids),
      durationMs: measured.durationMs,
      allFavorite: ids.isNotEmpty && ids.every(favorites.contains),
      kinds: kinds,
      titles: titles,
      covers: covers,
      keep: await loadKeepRows(container, env, ids),
      aiIds: aiIds == null ? null : [for (final id in aiIds) TrackId(id)],
    ),
    await menuEnvForAi(container, env, ids),
  );
}
