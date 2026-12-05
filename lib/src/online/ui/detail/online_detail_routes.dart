import 'package:go_router/go_router.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../search/online_leave.dart';
import '../search/online_locations.dart';
import 'detail_route_id.dart';
import 'online_album_page.dart';
import 'online_artist_page.dart';

/// Child routes of `/online`: the album and artist pages, pushed like the
/// library's detail pages. The id is the path part as go_router decoded it
/// (once); one the plugin contract refuses leaves after the frame. The
/// tapped card's name comes as `extra`.
List<RouteBase> onlineDetailRoutes() => [
  GoRoute(
    path: OnlineLocations.albumPattern,
    pageBuilder: (_, state) {
      final id = detailRouteId(state.pathParameters['id']);
      return KDetailPage(
        key: state.pageKey,
        child: id == null
            ? const OnlineLeaveAfterFrame()
            : OnlineAlbumPage(
                installId: state.pathParameters['installId']!,
                id: id,
                nameHint: state.extra is String ? state.extra! as String : null,
              ),
      );
    },
  ),
  GoRoute(
    path: OnlineLocations.artistPattern,
    pageBuilder: (_, state) {
      final id = detailRouteId(state.pathParameters['id']);
      return KDetailPage(
        key: state.pageKey,
        child: id == null
            ? const OnlineLeaveAfterFrame()
            : OnlineArtistPage(
                installId: state.pathParameters['installId']!,
                id: id,
                nameHint: state.extra is String ? state.extra! as String : null,
              ),
      );
    },
  ),
];
