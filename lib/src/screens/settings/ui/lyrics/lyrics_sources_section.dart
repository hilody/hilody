import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../lyrics/state/online/lyrics_sources_provider.dart';
import '../../../../lyrics/ui/lyrics_settings_link.dart';
import '../plugin_source_section.dart';

/// "Nguồn lời trực tuyến": the installed lyrics plugins.
class LyricsSourcesSection extends ConsumerWidget {
  const LyricsSourcesSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return PluginSourceSection(
      title: l10n.lyricsSettingsSources,
      hint: l10n.lyricsSettingsSourcesHint,
      ids: ref.watch(lyricsSourcesLoadedProvider)
          ? [for (final s in ref.watch(lyricsSourcesProvider)) s.id]
          : null,
      emptyText: l10n.lyricsSettingsSourcesEmpty,
      addLabel: l10n.lyricsSettingsAddSource,
      addLocation: lyricsPluginStoreLocation,
    );
  }
}
