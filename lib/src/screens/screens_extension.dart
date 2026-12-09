import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:go_router/go_router.dart';

import '../../l10n/gen/app_localizations.dart';
import '../extension/kanaru_extension.dart';
import '../extension/state/extension_registry.dart';
import '../extension/state/registry_entries.dart';
import 'first_run/first_run_registration.dart';
import 'home/ui/see_all/home_see_all_routes.dart';
import 'now_playing/now_playing_registration.dart';
import 'settings/settings_routes.dart';
import 'ui/home_page.dart';
import 'ui/search_page.dart';

/// Home, Search and Settings. Search is a shell branch that is not a bottom
/// bar button: the mobile header's magnifier opens it. Settings is a shell
/// branch and the last bottom bar button on mobile; both sidebars end their one
/// scrolling list with it.
class ScreensExtension implements KanaruExtension {
  const ScreensExtension();

  @override
  String get id => 'screens';

  @override
  void register(ExtensionRegistry registry) {
    registry
      ..addNavItem(
        NavItem(
          id: 'home',
          path: '/',
          icon: KIcons.home,
          selectedIcon: KIcons.homeSelected,
          label: (c) => AppLocalizations.of(c).navHome,
          order: 10,
          childPrefix: '/home',
        ),
      )
      ..addNavItem(
        NavItem(
          id: 'search',
          path: '/search',
          icon: KIcons.search,
          selectedIcon: KIcons.search,
          label: (c) => AppLocalizations.of(c).navSearch,
          order: 900,
          mobileTab: false,
          sidebar: false,
        ),
      )
      ..addNavItem(
        NavItem(
          id: 'settings',
          path: '/settings',
          icon: KIcons.settings,
          selectedIcon: KIcons.settingsSelected,
          label: (c) => AppLocalizations.of(c).navSettings,
          order: 1000,
          mobileOrder: 60,
          footer: true,
        ),
      )
      ..addRoute(
        GoRoute(
          path: '/',
          builder: (_, _) => const HomePage(),
          routes: homeSeeAllRoutes(),
        ),
      )
      ..addRoute(
        GoRoute(path: '/search', builder: (_, _) => const SearchPage()),
      )
      ..addRoute(buildSettingsRoute());
    registerFirstRun(registry);
    registerNowPlaying(registry);
  }
}
