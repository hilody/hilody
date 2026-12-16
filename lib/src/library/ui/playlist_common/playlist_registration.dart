import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../extension/state/extension_registry.dart';
import '../../../extension/state/registry_entries.dart';
import '../../domain/playlists/playlist_ids.dart';
import '../history/history_routes.dart';
import '../library_locations.dart';
import '../playlists/playlist_page.dart';
import '../playlists/playlists_page.dart';
import '../saved_queues/saved_queue_registration.dart';
import '../saved_queues/saved_queue_routes.dart';

/// Playlists tab, the Favorites sidebar item under it, and the playlist
/// routes. Static children go before `:uid`, so a fixed name is never taken
/// for a playlist id: `favorites`, History (`historyRoutes`) and the saved
/// queues (`savedQueueRoutes`). Most played
/// (`most-played`) matches `:uid` until it is a real page, and a page asked
/// for an unknown uid shows "not found".
void registerPlaylists(ExtensionRegistry registry) {
  registry
    ..addNavItem(
      NavItem(
        id: 'playlists',
        path: LibraryLocations.playlists,
        icon: KIcons.playlists,
        selectedIcon: KIcons.playlistsSelected,
        label: (c) => AppLocalizations.of(c).navPlaylists,
        order: 210,
        mobileOrder: 30,
      ),
    )
    ..addNavItem(
      NavItem(
        id: 'favorites',
        path: LibraryLocations.playlist(PlaylistUids.favorites),
        icon: KIcons.favorites,
        selectedIcon: KIcons.favoritesSelected,
        label: (c) => AppLocalizations.of(c).libraryNavFavorites,
        order: 220,
        mobileTab: false,
        parentId: 'playlists',
      ),
    )
    ..addNavItem(savedQueuesNavItem())
    ..addRoute(
      GoRoute(
        path: LibraryLocations.playlists,
        builder: (_, _) => const PlaylistsPage(),
        routes: [
          ...historyRoutes(),
          ...savedQueueRoutes(),
          GoRoute(
            path: PlaylistUids.favorites,
            pageBuilder: (context, state) => KDetailPage(
              key: state.pageKey,
              child: const PlaylistPage(uid: PlaylistUids.favorites),
            ),
          ),
          GoRoute(
            path: ':uid',
            pageBuilder: (context, state) => KDetailPage(
              key: state.pageKey,
              child: PlaylistPage(uid: state.pathParameters['uid']!),
            ),
          ),
        ],
      ),
    );
}
