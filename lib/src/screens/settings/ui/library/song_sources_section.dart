import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../plugins/domain/package/plugin_kind.dart';
import '../../../../plugins/state/plugin_store_providers.dart'
    show installedPluginsProvider;
import '../../../plugins/plugin_paths.dart';
import '../plugin_source_section.dart';

/// "Nguồn thông tin bài": the installed metadata plugins, also a broken one,
/// which "Tìm thông tin" does not ask.
class SongSourcesSection extends ConsumerWidget {
  const SongSourcesSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final installed = ref.watch(installedPluginsProvider).value;
    return PluginSourceSection(
      title: l10n.settingsSongSources,
      hint: l10n.settingsSongSourcesHint,
      ids: installed == null
          ? null
          : [
              for (final row in installed)
                if (row.kind == PluginKind.metadata.wire) row.installId,
            ],
      emptyText: l10n.settingsSongSourcesEmpty,
      addLabel: l10n.settingsSongSourceAdd,
      addLocation: PluginPaths.store,
    );
  }
}
