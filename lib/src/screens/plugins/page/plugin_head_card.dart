import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/domain/package/plugin_kind.dart';
import '../../../plugins/state/plugin_page_provider.dart';
import '../common/plugin_icon.dart';

/// The head card: icon, name and "author (tự khai báo) · bản N".
class PluginHeadCard extends StatelessWidget {
  const PluginHeadCard({super.key, required this.data});

  final PluginPageData data;

  static const double _icon = KIconSize.hero;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final row = data.row;
    final kind = data.kind;
    final author = row.author ?? '';
    final byline = l10n.pluginsPageByline(
      author.isEmpty
          ? l10n.pluginsAuthorUnknown
          : l10n.pluginsPkgAuthorDeclared(author),
      row.version,
    );
    return SetupCard(
      children: [
        Padding(
          padding: const EdgeInsets.all(KSpace.x4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            spacing: KSpace.x3,
            children: [
              PluginIcon(
                installId: row.installId,
                kind: kind,
                dimension: _icon,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      spacing: KSpace.x2,
                      children: [
                        Flexible(child: KDetailCardName(row.name)),
                        if (kind == PluginKind.aiTranslate)
                          KChip.tag(label: Text(l10n.pluginsPageBadgeAi)),
                      ],
                    ),
                    Text(
                      byline,
                      style: text.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
