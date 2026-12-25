import 'package:hilody_ui/hilody_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../extension/state/extension_registry.dart';
import '../../extension/state/registry_entries.dart';
import '../domain/library_tabs.dart';
import 'browse/library_labels.dart';
import 'browse/library_routes.dart';
import 'library_locations.dart';

/// Sidebar item id of a library list.
String libraryNavId(LibraryTab tab) => 'library_${tab.name}';

/// Library tab with its lists, and the pages of the library lists.
void registerLibraryBrowse(ExtensionRegistry registry) {
  registry.addNavItem(
    NavItem(
      id: 'library',
      path: '/library',
      icon: KIcons.library,
      selectedIcon: KIcons.librarySelected,
      label: (c) => AppLocalizations.of(c).navLibrary,
      order: 105,
      mobileOrder: 20,
      // The lists below replace it in the sidebar; mobile keeps the tab.
      sidebar: false,
      // `/library` only redirects; the list pages are the tab's roots.
      isRootPath: (path) =>
          LibraryTab.values.any((t) => path == LibraryLocations.list(t)),
    ),
  );
  // Children after their parent (the registry requires it). They are always
  // all in the sidebar, in the default order; the settings of tab order and
  // visibility steer the mobile sub-tabs only. The shell leaves Offline out
  // while its tab does not exist.
  for (final tab in LibraryTab.values) {
    registry.addNavItem(
      NavItem(
        id: libraryNavId(tab),
        path: LibraryLocations.list(tab),
        icon: libraryTabIcon(tab),
        selectedIcon: libraryTabIcon(tab),
        label: (c) => libraryTabLabel(AppLocalizations.of(c), tab),
        order: 110 + tab.index * 10,
        mobileTab: false,
        parentId: 'library',
      ),
    );
  }
  registry.addRoute(libraryRoute());
}
