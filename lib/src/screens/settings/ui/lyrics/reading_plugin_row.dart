import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../lyrics/state/reading/ai_reading_providers.dart';
import '../../../../lyrics/state/reading/reading_settings.dart';
import '../../../../lyrics/ui/translation/modal/translate_service_row.dart'
    show TranslateServiceIcon;
import '../../../plugins/plugin_paths.dart';
import 'lyrics_translation_rows.dart' show PickerCaption;

/// "Plugin AI phiên âm": the plugin that reads every song. Choosing one only
/// stores it; a song is sent when its lyrics open.
class ReadingPluginRow extends ConsumerStatefulWidget {
  const ReadingPluginRow({super.key});

  @override
  ConsumerState<ReadingPluginRow> createState() => _ReadingPluginRowState();
}

class _ReadingPluginRowState extends ConsumerState<ReadingPluginRow> {
  final _anchor = GlobalKey();

  Future<void> _pick(List<ReadingPlugin> plugins, String? current) async {
    // Taken before the await: the picker may outlive this row.
    final setting = ref.read(readingAiPluginProvider.notifier);
    final router = GoRouter.maybeOf(context);
    final l = AppLocalizations.of(context);
    var add = false;
    final chosen = await showSelectionPicker<String>(
      context,
      anchor: _anchor,
      anchorAlign: KAnchorAlign.end,
      title: Text(l.lyricsReadingPlugin),
      header: PickerCaption(l.lyricsReadingPluginSent),
      selected: current,
      options: [
        for (final p in plugins)
          SelectionOption<String>(
            value: p.installId,
            leading: TranslateServiceIcon(service: p),
            title: Text(p.name),
          ),
      ],
      footerAction: SelectionPickerAction(
        label: l.lyricsReadingPluginAdd,
        onPressed: (_) async {
          add = true;
          return const SelectionActionResult.close();
        },
      ),
    );
    final plugin = plugins.where((p) => p.installId == chosen).firstOrNull;
    if (plugin != null) await setting.set(plugin.choice);
    if (add) unawaited(router?.push(PluginPaths.storeForKind('translate')));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    // Loading or a read error shows no value and does not open.
    final plugins = ref.watch(readingPluginsProvider).value;
    final choice = ref.watch(readingAiPluginProvider);
    final chosen = plugins?.where((p) => p.choice == choice).firstOrNull;
    return SetupValueRow(
      anchorKey: _anchor,
      icon: KIcons.ai,
      title: Text(l.lyricsReadingPlugin),
      value: plugins == null
          ? const SizedBox.shrink()
          : chosen == null
          ? Text(l.lyricsSettingsTrServiceNone)
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TranslateServiceIcon(service: chosen, size: KIconSize.xs),
                const KGap(KSpace.x1),
                Flexible(child: Text(chosen.name)),
              ],
            ),
      enabled: plugins != null,
      onTap: plugins == null ? null : () => _pick(plugins, chosen?.installId),
    );
  }
}
