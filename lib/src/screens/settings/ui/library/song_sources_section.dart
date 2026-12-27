import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/state/song_lookup/song_sources_providers.dart';
import '../../../plugins/plugin_paths.dart';
import '../plugin_source_section.dart';

/// "Nguồn thông tin bài": the installed plugins "Tìm thông tin" asks.
class SongSourcesSection extends ConsumerWidget {
  const SongSourcesSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final sources = ref.watch(songSourcesProvider);
    return PluginSourceSection(
      title: l10n.settingsSongSources,
      hint: l10n.settingsSongSourcesHint,
      ids: sources == null ? null : [for (final s in sources) s.id],
      emptyText: l10n.settingsSongSourcesEmpty,
      addLabel: l10n.settingsSongSourceAdd,
      addLocation: PluginPaths.store,
    );
  }
}
