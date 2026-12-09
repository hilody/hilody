import 'package:go_router/go_router.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import 'home_added_page.dart';
import 'home_grid_page.dart';
import 'home_memories_page.dart';

/// Child routes of the Home route (`/`): the four see-all pages, at
/// `/home/added`, `/home/memories`, `/home/albums` and `/home/artists`. The
/// paths match `HomeLocations`; the Home tab's `childPrefix` keeps the tab
/// selected on them.
List<GoRoute> homeSeeAllRoutes() => [
  GoRoute(
    path: 'home/added',
    pageBuilder: (context, state) => KDetailPage(
      key: state.pageKey,
      child: HomeAddedPage(window: state.uri.queryParameters['window']),
    ),
  ),
  GoRoute(
    path: 'home/memories',
    pageBuilder: (context, state) =>
        KDetailPage(key: state.pageKey, child: const HomeMemoriesPage()),
  ),
  GoRoute(
    path: 'home/albums',
    pageBuilder: (context, state) =>
        KDetailPage(key: state.pageKey, child: const HomeAlbumsPage()),
  ),
  GoRoute(
    path: 'home/artists',
    pageBuilder: (context, state) =>
        KDetailPage(key: state.pageKey, child: const HomeArtistsPage()),
  ),
];
