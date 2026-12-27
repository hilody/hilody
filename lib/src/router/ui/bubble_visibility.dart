import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../screens/now_playing/ui/mobile/lyrics_screen_route.dart';
import '../state/top_routes.dart';

/// Whether the floating pill makes way for [route]. A page it may float over
/// is a plain page or a pull page shown as a page; sheets, dialogs, menus, a
/// pull page shown as a box and the lyrics screen hide it.
bool routeHidesBubble(Route<dynamic> route) => switch (route) {
  LyricsScreenRoute() => true,
  KPullPageRoute() => route.isDesktopDialogSurface,
  PopupRoute() => true,
  _ => false,
};

/// Whether a navigator in sight has such a route on top. A navigator whose
/// tickers are off (another tab, a page under an opaque one) is not in sight.
bool bubbleUnderRoute(TopRoutes routes) => routes.entries.any(
  (e) =>
      TickerMode.getValuesNotifier(e.key.context).value.enabled &&
      routeHidesBubble(e.value),
);
