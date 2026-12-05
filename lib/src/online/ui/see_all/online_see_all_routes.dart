import 'package:go_router/go_router.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../../state/see_all/see_all_ref.dart';
import '../search/online_leave.dart';
import '../search/online_locations.dart';
import 'online_see_all_page.dart';

/// Child route of `/online`: the Xem tất cả page of one section. The query
/// names the owner (see [seeAllRefOf]); one this build cannot open leaves
/// after the frame.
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
];
