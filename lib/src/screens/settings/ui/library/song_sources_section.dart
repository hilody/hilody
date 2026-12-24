import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/state/song_lookup/song_sources_providers.dart';
import '../../../../plugins/state/store_ops.dart' show pluginIconProvider;

final _log = Logger('settings.song_sources');

/// "Nguồn thông tin bài": the plugins "Tìm thông tin" asks, in the user's
/// order, each with its switch. Nothing without such a plugin.
class SongSourcesSection extends ConsumerWidget {
  const SongSourcesSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final sources = ref.watch(songSourcesProvider) ?? const <SongSource>[];
    if (sources.isEmpty) return const SizedBox.shrink();
    final actions = ref.read(songSourceActionsProvider);

    // The settings store reports a failing write on the page banner.
    Future<void> save(Future<void> write) async {
      try {
        await write;
      } on Object catch (e, st) {
        _log.warning('saving the song sources failed', e, st);
      }
    }

    return SetupSection(
      title: Text(l10n.settingsSongSources),
      children: [
        ReorderableToggleList<String>(
          dragLabel: l10n.lyricsSettingsSourceDrag,
          keepOneOn: false,
          items: [
            for (final s in sources)
              ReorderableToggleItem<String>(
                value: s.id,
                title: Text(s.name),
                enabled: s.enabled,
                switchLabel: l10n.settingsSongSourceSwitch(s.name),
                leading: KSourceAvatar(
                  label: s.name,
                  size: KIconSize.md,
                  imageBytes: ref.watch(pluginIconProvider(s.id)).value,
                ),
              ),
          ],
          onReorder: (from, to) {
            final ids = [for (final s in sources) s.id];
            ids.insert(to, ids.removeAt(from));
            save(actions.reorder(ids));
          },
          onToggle: (id, on) => save(actions.setEnabled(id, on)),
        ),
      ],
    );
  }
}
