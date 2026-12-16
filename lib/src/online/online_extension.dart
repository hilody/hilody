import 'package:hilody_ui/hilody_ui.dart';
import 'package:go_router/go_router.dart';

import '../../l10n/gen/app_localizations.dart';
import '../extension/hilody_extension.dart';
import '../extension/state/extension_registry.dart';
import '../extension/state/registry_entries.dart';
import 'ui/cloud/cloud_routes.dart';
import 'ui/genre/online_genre_routes.dart';
import 'ui/online_page.dart';
import 'ui/detail/online_detail_routes.dart';
import 'ui/see_all/online_see_all_routes.dart';
import 'ui/search/online_search_routes.dart';

/// Online sources: nav entry and root page.
class OnlineExtension implements HilodyExtension {
  const OnlineExtension();

  @override
  String get id => 'online';

  @override
  void register(ExtensionRegistry registry) {
    registry
      ..addNavItem(
        NavItem(
          id: 'online',
          path: '/online',
          icon: KIcons.online,
          selectedIcon: KIcons.onlineSelected,
          label: (c) => AppLocalizations.of(c).navOnline,
          order: 20,
          mobileOrder: 50,
        ),
      )
      ..addRoute(
        GoRoute(
          path: '/online',
          builder: (_, _) => const OnlinePage(),
          routes: [
            ...cloudRoutes(),
            ...onlineSearchRoutes(),
            ...onlineDetailRoutes(),
            ...onlineSeeAllRoutes(),
            ...onlineGenreRoutes(),
          ],
        ),
      );
  }
}
