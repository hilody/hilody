import 'package:go_router/go_router.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../../domain/contract/contract_limits.dart';
import 'online_input_page.dart';
import 'online_leave.dart';
import 'online_results_page.dart';

/// Child routes of `/online`: input page and, under it, results. Reachable
/// only through the router. Both are [KDetailPage]s (opaque ground, so the
/// page below never shows through a transition) that keep the iOS swipe back.
List<RouteBase> onlineSearchRoutes() => [
  GoRoute(
    path: 'search/:installId',
    pageBuilder: (_, state) {
      final q = state.uri.queryParameters['q'] ?? '';
      return KDetailPage(
        key: state.pageKey,
        edgeSwipeBack: true,
        child: OnlineInputPage(
          installId: state.pathParameters['installId']!,
          initialText: String.fromCharCodes(q.runes.take(maxQueryRunes)),
        ),
      );
    },
    routes: [
      GoRoute(
        path: 'results',
        pageBuilder: (_, state) {
          final q = state.uri.queryParameters['q'] ?? '';
          final id = state.pathParameters['installId']!;
          final invalid = q.trim().isEmpty || q.runes.length > maxQueryRunes;
          return KDetailPage(
            key: state.pageKey,
            edgeSwipeBack: true,
            child: invalid
                ? const OnlineLeaveAfterFrame()
                : OnlineResultsPage(installId: id, query: q),
          );
        },
      ),
    ],
  ),
];
