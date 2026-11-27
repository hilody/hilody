import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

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
            return const _LeaveAfterFrame();
          }
          return OnlineResultsPage(installId: id, query: q);
        },
      ),
    ],
  ),
];

/// A results link without a usable query: nothing to show, so go back (or to
/// the root when there is no page below) once the frame is built.
class _LeaveAfterFrame extends StatefulWidget {
  const _LeaveAfterFrame();

  @override
  State<_LeaveAfterFrame> createState() => _LeaveAfterFrameState();
}

class _LeaveAfterFrameState extends State<_LeaveAfterFrame> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      leaveOnlinePage(context);
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
