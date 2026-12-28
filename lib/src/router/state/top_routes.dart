import 'package:material_ui/material_ui.dart';

import '../../foundation/state/route_history.dart';

/// The top route of every navigator of the app. Give it to
/// `GoRouter(observers:)`: go_router hands it the branch navigators' events
/// too. Listeners can be told during a build.
class TopRoutes extends NavigatorObserver with ChangeNotifier, RouteHistory {
  final _tops = <NavigatorState, Route<dynamic>>{};

  Iterable<MapEntry<NavigatorState, Route<dynamic>>> get entries =>
      _tops.entries.where((e) => e.key.mounted);

  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    final navigator = topRoute.navigator;
    if (navigator == null) return;
    _tops
      ..removeWhere((n, _) => !n.mounted)
      ..[navigator] = topRoute;
    notifyListeners();
  }
}
