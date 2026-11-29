import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'online_locations.dart';

/// Back to the page below, or to the online root when there is none (a page
/// opened by a link).
void leaveOnlinePage(BuildContext context) {
  final router = GoRouter.of(context);
  router.canPop() ? router.pop() : router.go(OnlineLocations.root);
}
