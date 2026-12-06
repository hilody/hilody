import 'package:go_router/go_router.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../search/online_leave.dart';
import '../search/online_locations.dart';
import 'detail_hint.dart';
import 'detail_route_id.dart';
import 'online_album_page.dart';
import 'online_artist_page.dart';
import 'online_playlist_page.dart';

/// Child routes of `/online`: the album, playlist and artist pages, pushed
/// like the library's detail pages. The id is the path part as go_router
/// decoded it (once); one the plugin contract refuses leaves after the frame.
/// The tapped card comes as `extra`: a [DetailHint] or just its name.
List<RouteBase> onlineDetailRoutes() => [
  GoRoute(
    path: OnlineLocations.albumPattern,
    pageBuilder: (_, state) {
      final id = detailRouteId(state.pathParameters['id']);
      final hint = DetailHint.from(state.extra);
      return KDetailPage(
        key: state.pageKey,
        child: id == null
            ? const OnlineLeaveAfterFrame()
            : OnlineAlbumPage(
                installId: state.pathParameters['installId']!,
                id: id,
                nameHint: hint?.title,
              ),
      );
    },
  ),
  GoRoute(
    path: OnlineLocations.playlistPattern,
    pageBuilder: (_, state) {
      final id = detailRouteId(state.pathParameters['id']);
      final hint = DetailHint.from(state.extra);
      return KDetailPage(
        key: state.pageKey,
        child: id == null
            ? const OnlineLeaveAfterFrame()
            : OnlinePlaylistPage(
                installId: state.pathParameters['installId']!,
                id: id,
                nameHint: hint?.title,
                ownerHint: hint?.owner,
              ),
      );
    },
  ),
  GoRoute(
    path: OnlineLocations.artistPattern,
    pageBuilder: (_, state) {
      final id = detailRouteId(state.pathParameters['id']);
      final hint = DetailHint.from(state.extra);
      return KDetailPage(
        key: state.pageKey,
        child: id == null
            ? const OnlineLeaveAfterFrame()
            : OnlineArtistPage(
                installId: state.pathParameters['installId']!,
                id: id,
                nameHint: hint?.title,
              ),
      );
    },
  ),
];
