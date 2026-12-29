import 'package:hilody_source_api/hilody_source_api.dart' show CloudSource;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_server_ui/hilody_server_ui.dart';
import 'package:hilody_webdav/hilody_webdav.dart';
import 'package:hilody_subsonic/hilody_subsonic.dart';

import '../../l10n/gen/app_localizations.dart';
import '../extension/hilody_extension.dart';
import '../extension/state/extension_registry.dart';
import '../extension/state/registry_entries.dart';
import '../library/state/cloud/cloud_account_states_impl.dart'
    show AccountPrefill;
import 'ui/cloud/accounts/account_form_page.dart';
import 'ui/cloud/cloud_kinds.dart';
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
            ...cloudRoutes(registry),
            ...onlineSearchRoutes(),
            ...onlineDetailRoutes(),
            ...onlineSeeAllRoutes(),
            ...onlineGenreRoutes(),
          ],
        ),
      )
      ..addCloudSource(_cloudEntry(const SubsonicSource(), ServerKind.subsonic))
      ..addCloudSource(_cloudEntry(const WebDavSource(), ServerKind.webDav));
  }
}

CloudSourceEntry _cloudEntry(CloudSource source, ServerKind server) {
  // The account page takes the entry it belongs to.
  late final CloudSourceEntry entry;
  return entry = CloudSourceEntry(
    source: source,
    name: server.name,
    shortName: (_) => server.shortName,
    icon: server.icon,
    hint: server.hint,
    emptyText: server.emptyText,
    accountPage: (_, {uid, prefill, setupPath}) => CloudAccountFormPage(
      kind: CloudKind(entry),
      server: server,
      uid: uid,
      prefill: prefill as AccountPrefill?,
      setupPath: setupPath,
    ),
  );
}
