import 'package:hilody_source_api/hilody_source_api.dart' show CloudSource;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:go_router/go_router.dart';

import '../../l10n/gen/app_localizations.dart';
import '../extension/hilody_extension.dart';
import '../extension/state/extension_registry.dart';
import '../extension/state/registry_entries.dart';
import '../library/state/cloud/cloud_account_states_impl.dart'
    show AccountPrefill;
import '../storage/data/subsonic/subsonic_source.dart';
import '../storage/data/webdav/webdav_source.dart';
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
            ...cloudRoutes(),
            ...onlineSearchRoutes(),
            ...onlineDetailRoutes(),
            ...onlineSeeAllRoutes(),
            ...onlineGenreRoutes(),
          ],
        ),
      )
      ..addCloudSource(
        _cloudEntry(
          CloudKind.subsonic,
          const SubsonicSource(),
          name: (l) => l.onlineSourcesCloudSubsonic,
          hint: (l) => l.onlineSourcesCloudSubsonicDesc,
          emptyText: (l) => l.cloudEmptySubsonicDesc,
        ),
      )
      ..addCloudSource(
        _cloudEntry(
          CloudKind.webdav,
          const WebDavSource(),
          name: (l) => l.onlineSourcesCloudWebdav,
          hint: (l) => l.onlineSourcesCloudWebdavDesc,
          emptyText: (l) => l.cloudEmptyWebdavDesc,
        ),
      );
  }
}

CloudSourceEntry _cloudEntry(
  CloudKind kind,
  CloudSource source, {
  required String Function(AppLocalizations l) name,
  required String Function(AppLocalizations l) hint,
  required String Function(AppLocalizations l) emptyText,
}) => CloudSourceEntry(
  source: source,
  name: (c) => name(AppLocalizations.of(c)),
  shortName: (_) => kind.shortTitle,
  icon: kind.icon,
  hint: (c) => hint(AppLocalizations.of(c)),
  emptyText: (c) => emptyText(AppLocalizations.of(c)),
  accountPage: (_, {uid, prefill, setupPath}) => CloudAccountFormPage(
    kind: kind,
    uid: uid,
    prefill: prefill as AccountPrefill?,
    setupPath: setupPath,
  ),
);
