import 'package:go_router/go_router.dart';

import '../../domain/contract/contract_limits.dart';
import 'online_input_page.dart';
import 'online_leave.dart';
import 'online_results_page.dart';

/// Child routes of `/online`: input page and, under it, results. Reachable
/// only through the router.
List<RouteBase> onlineSearchRoutes() => [
  GoRoute(
    path: 'search/:installId',
    builder: (_, state) {
      final q = state.uri.queryParameters['q'] ?? '';
      return OnlineInputPage(
        installId: state.pathParameters['installId']!,
        initialText: String.fromCharCodes(q.runes.take(maxQueryRunes)),
      );
    },
    routes: [
      GoRoute(
        path: 'results',
        builder: (_, state) {
          final q = state.uri.queryParameters['q'] ?? '';
          final id = state.pathParameters['installId']!;
          if (q.trim().isEmpty || q.runes.length > maxQueryRunes) {
            return const OnlineLeaveAfterFrame();
          }
          return OnlineResultsPage(installId: id, query: q);
        },
      ),
    ],
  ),
];
