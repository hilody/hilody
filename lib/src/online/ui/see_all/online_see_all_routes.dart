import 'package:go_router/go_router.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../../state/paged/more_route.dart';
import '../../state/see_all/see_all_ref.dart';
import '../search/online_leave.dart';
import '../search/online_locations.dart';
import 'more_location.dart';
import 'online_more_page.dart';
import 'online_see_all_page.dart';

/// Child routes of `/online`: the Xem tất cả page of one section (the query
/// names the owner, see [seeAllRefOf]) and the paged "Trang có more" page
/// (the query carries the plugin's call, see [moreRouteOf]). One this build
/// cannot open leaves after the frame.
List<RouteBase> onlineSeeAllRoutes() => [
  GoRoute(
    path: OnlineLocations.seeAllPattern,
    pageBuilder: (_, state) {
      final ref = seeAllRefOf(state.uri.queryParameters);
      return KDetailPage(
        key: state.pageKey,
        child: ref == null
            ? const OnlineLeaveAfterFrame()
            : OnlineSeeAllPage(
                installId: state.pathParameters['installId']!,
                seeAll: ref,
              ),
      );
    },
  ),
  GoRoute(
    path: pagedPattern,
    pageBuilder: (_, state) {
      final route = moreRouteOf(state.uri.queryParameters);
      return KDetailPage(
        key: state.pageKey,
        child: route == null
            ? const OnlineLeaveAfterFrame()
            : OnlineMorePage(
                installId: state.pathParameters['installId']!,
                route: route,
              ),
      );
    },
  ),
];
