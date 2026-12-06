import 'package:go_router/go_router.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../../domain/contract/genre_list.dart';
import '../../state/genre/genre_key.dart';
import '../search/online_leave.dart';
import '../search/online_locations.dart';
import 'online_genre_list_page.dart';
import 'online_genre_page.dart';

/// Child routes of `/online`: the Thể loại page and the page of one genre.
/// The genre's input is the `in` query; an empty or too large one leaves
/// after the frame. The tapped genre comes as `extra` (its title, group and
/// colour); a link without it still opens the page.
List<RouteBase> onlineGenreRoutes() => [
  GoRoute(
    path: OnlineLocations.genresPattern,
    pageBuilder: (_, state) => KDetailPage(
      key: state.pageKey,
      child: OnlineGenreListPage(installId: state.pathParameters['installId']!),
    ),
  ),
  GoRoute(
    path: OnlineLocations.genrePattern,
    pageBuilder: (_, state) {
      final input = state.uri.queryParameters['in'];
      final extra = state.extra;
      return KDetailPage(
        key: state.pageKey,
        child: !validGenreInput(input)
            ? const OnlineLeaveAfterFrame()
            : OnlineGenrePage(
                installId: state.pathParameters['installId']!,
                input: input!,
                genre: extra is OnlineGenre ? extra : null,
              ),
      );
    },
  ),
];
