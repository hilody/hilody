import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../platform/state/web_view_provider.dart';
import '../../../plugins/domain/run/web_session.dart';
import '../../../plugins/state/chat_plugins_usable_provider.dart';
import '../../../plugins/state/plugin_page_provider.dart';
import '../../../plugins/state/web_session_provider.dart';
import '../../settings/ui/soon_row.dart';
import '../facts/installed_facts.dart';
import '../web/web_page_host.dart';

/// "Chi tiết": the plugin's description behind the ⓘ of the title, the rows of
/// features that are not built yet, then the row that opens its site.
class DetailsBlock extends ConsumerWidget {
  const DetailsBlock({super.key, required this.data});

  final PluginPageData data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final description = data.manifest?.description ?? '';
    final webPage = ref.watch(webViewSupportedProvider)
        ? data.manifest?.webPage
        : null;
    final row = data.row;
    final allowed =
        grantedSessionHost(
          ref.watch(webSessionProvider),
          row.installId,
          row.installedAt,
          data.manifest,
        ) !=
        null;
    return SetupSection(
      title: Text(l10n.pluginsPageDetails),
      hint: description.isEmpty ? null : description,
      hintTooltip: l10n.pluginsPageDescription,
      hintTitle: l10n.pluginsPageDescription,
      children: [
        InstalledFactsRow(data: data),
        if (ref.watch(chatPluginsUsableProvider))
          SoonRow(icon: KIcons.ai, title: Text(l10n.pluginsPkgAskAi)),
        if (webPage != null)
          // The row's own context: it is gone when the plugin was removed.
          Builder(
            builder: (context) => SetupValueRow(
              icon: KIcons.openInApp,
              title: Text(l10n.pluginsWebOpenInApp),
              value: Text(
                webPage.toString(),
                style: const TextStyle(
                  fontFamily: KFont.mono,
                  fontFamilyFallback: KFont.monoFallback,
                ),
              ),
              onTap: () => unawaited(
                openPluginWebPage(
                  context,
                  installId: data.row.installId,
                  url: webPage,
                ),
              ),
            ),
          ),
        // An AI run never gets the session, so there is nothing to switch.
        if (webPage != null && !(data.manifest?.usesAi ?? false))
          KSwitchRow(
            leading: const Icon(KIcons.webSession),
            title: Text(l10n.pluginsWebSession),
            subtitle: Text(l10n.pluginsWebSessionHost(webPage.host)),
            value: allowed,
            onChanged: (on) {
              final grants = ref.read(webSessionProvider.notifier);
              unawaited(
                on
                    ? grants.allow(row.installId, (
                        installedAt: row.installedAt,
                        host: webPage.host,
                      ))
                    : grants.revoke(row.installId),
              );
            },
          ),
      ],
    );
  }
}
