import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/covers/source_mark.dart';
import '../../domain/results/search_place.dart';
import '../../state/results/search_cloud_accounts.dart';
import '../../state/results/search_place_setting.dart';
import '../../state/source/playing_sources_provider.dart';

const _markSize = 40.0;

/// Opens "where to search" from the right; the picked place, or null when
/// closed. The caller stores it.
Future<SearchPlace?> showSearchPlaceSheet(BuildContext context) =>
    showKSideSheet<SearchPlace>(
      context,
      rowArrows: true,
      focusSheet: true,
      builder: (_) => const _Places(),
    );

class _Places extends ConsumerWidget {
  const _Places();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final chosen = ref.watch(activeSearchPlaceProvider);
    final sources = ref.watch(playingSourcesProvider).value ?? const [];
    final clouds = ref.watch(searchCloudAccountsProvider) ?? const [];
    Widget row(SearchPlace place, Widget mark, String name, String line) =>
        SelectionRow(
          key: ValueKey(place),
          selected: chosen == place,
          leading: mark,
          title: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text(line),
          onTap: () => Navigator.of(context).pop(place),
        );
    Widget tile(IconData icon) => ExcludeSemantics(
      child: Container(
        width: _markSize,
        height: _markSize,
        decoration: BoxDecoration(
          color: scheme.secondaryContainer,
          borderRadius: BorderRadius.circular(_markSize / 4),
        ),
        child: Icon(icon, color: scheme.onSecondaryContainer),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            KSpace.x6,
            KSpace.x2,
            KSpace.x2,
            KSpace.x2,
          ),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    l10n.searchPlaceTitle,
                    style: pickerTitleStyle(theme.textTheme),
                  ),
                ),
              ),
              KIconButton(
                icon: KIcons.close,
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: KSpace.x4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (sources.isNotEmpty || clouds.isNotEmpty)
                  row(
                    const AllPlaces(),
                    tile(KIcons.online),
                    l10n.searchAll,
                    l10n.searchEverywhereLine(sources.length + clouds.length),
                  ),
                row(
                  const LibraryPlace(),
                  tile(KIcons.library),
                  l10n.navLibrary,
                  l10n.searchPlaceLibraryLine,
                ),
                if (sources.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      KSpace.x4,
                      KSpace.x4,
                      KSpace.x4,
                      KSpace.x1,
                    ),
                    child: Semantics(
                      header: true,
                      child: Text(
                        l10n.onlineSourcesChipMusic,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                for (final source in sources)
                  row(
                    PluginPlace(source.installId),
                    SourceMark.plugin(
                      source.installId,
                      source.name,
                      size: _markSize,
                    ),
                    source.name,
                    l10n.searchPlaceSourceLine,
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
