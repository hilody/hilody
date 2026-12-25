import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart' show KDetailPage;

import '../../domain/browse/browse_items.dart' show ArtistRole;
import '../../domain/library_tabs.dart';
import '../../state/library_tabs_providers.dart';
import '../collections/albums_page.dart';
import '../collections/artists_page.dart';
import '../collections/genres_page.dart';
import '../collections/languages_page.dart';
import '../detail/album_page.dart';
import '../detail/artist_page.dart';
import '../detail/group_page.dart';
import '../detail/see_all_page.dart';
import '../folders/folder_back.dart' show FolderRouteExtra;
import '../folders/folder_locations.dart';
import '../folders/folders_page.dart';
import '../library_locations.dart';
import '../offline/offline_page.dart';
import '../songs/songs_page.dart';
import 'library_navigation.dart';

/// The route tree of the library: `/library` and its list pages, with
/// the detail pages nested under it.
///
/// `/library` has no page. It redirects to the list shown last (or the first
/// visible one) and only when the location is exactly `/library`: go_router
/// runs the redirect of every route in a matched chain, parents included, so
/// an unguarded redirect would also rewrite every `/library/...` location.
/// The list routes are siblings, so a list switch replaces the page, and
/// pages opened later (details, folder levels) are pushed on top. Android
/// Back is ended by the shell, not by this route shape (`MobileShell`).
GoRoute libraryRoute() => GoRoute(
  path: LibraryLocations.root,
  redirect: (context, state) {
    if (state.uri.path != LibraryLocations.root) return null;
    final container = ProviderScope.containerOf(context, listen: false);
    final visible = container.read(visibleLibraryTabsProvider);
    final last = container.read(lastLibraryTabProvider);
    final tab = last != null && visible.contains(last) ? last : visible.first;
    return LibraryLocations.list(tab);
  },
  routes: [
    for (final tab in LibraryTab.values)
      GoRoute(
        path: tab.name,
        pageBuilder: (context, state) => NoTransitionPage<void>(
          key: state.pageKey,
          child: _pageOf(tab, state),
        ),
      ),
    ..._detailRoutes(),
  ],
);

/// Detail and see-all pages, relative to `/library`. Siblings of the list
/// routes, so each location shows one page and a push stacks one.
List<GoRoute> _detailRoutes() => [
  GoRoute(
    path: 'albums/:album',
    pageBuilder: (context, state) => KDetailPage(
      key: state.pageKey,
      child: AlbumPage(albumId: state.pathParameters['album']!),
    ),
  ),
  GoRoute(
    path: 'artists/:artist',
    pageBuilder: (context, state) => KDetailPage(
      key: state.pageKey,
      child: ArtistPage(artistId: state.pathParameters['artist']!),
    ),
  ),
  for (final section in ArtistAlbumsSection.values)
    GoRoute(
      path: 'artists/:artist/${section.name}',
      pageBuilder: (context, state) => KDetailPage(
        key: state.pageKey,
        child: ArtistAlbumsPage(
          artistId: state.pathParameters['artist']!,
          section: section,
        ),
      ),
    ),
  GoRoute(
    path: 'composers/:composer',
    pageBuilder: (context, state) => KDetailPage(
      key: state.pageKey,
      child: ArtistPage(
        artistId: state.pathParameters['composer']!,
        role: ArtistRole.composer,
      ),
    ),
  ),
  for (final kind in GroupKind.values) ...[
    GoRoute(
      path: '${kind.name == 'genre' ? 'genres' : 'languages'}/:${kind.name}',
      pageBuilder: (context, state) => KDetailPage(
        key: state.pageKey,
        child: GroupPage(kind: kind, id: state.pathParameters[kind.name]!),
      ),
    ),
    for (final artists in [true, false])
      GoRoute(
        path:
            '${kind.name == 'genre' ? 'genres' : 'languages'}/:${kind.name}/'
            '${artists ? 'artists' : 'albums'}',
        pageBuilder: (context, state) => KDetailPage(
          key: state.pageKey,
          child: GroupSeeAllPage(
            kind: kind,
            id: state.pathParameters[kind.name]!,
            artists: artists,
          ),
        ),
      ),
  ],
];

Widget _pageOf(LibraryTab tab, GoRouterState state) => switch (tab) {
  LibraryTab.songs => const SongsPage(),
  LibraryTab.albums => const AlbumsPage(),
  LibraryTab.artists => const ArtistsPage(),
  LibraryTab.genres => const GenresPage(),
  LibraryTab.languages => const LanguagesPage(),
  LibraryTab.folders => _foldersPage(state),
  LibraryTab.offline => const OfflinePage(),
};

/// The Folders page: its location is in the URL, and the level it was opened
/// at (and the folder a move up just left) travel as `extra` through the
/// replaces that move between levels. A bare [FolderLocation] extra is the
/// entry level alone.
Widget _foldersPage(GoRouterState state) {
  final location = FolderLocation.parse(state.uri);
  final extra = state.extra;
  return switch (extra) {
    FolderRouteExtra() => FoldersPage(
      location: location,
      entry: extra.entry,
      left: extra.left,
      keepFilter: extra.keepFilter,
    ),
    FolderLocation() => FoldersPage(location: location, entry: extra),
    _ => FoldersPage(location: location, entry: location),
  };
}
