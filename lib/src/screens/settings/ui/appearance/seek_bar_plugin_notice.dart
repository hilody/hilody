import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../playback/domain/plugin_style_origin.dart';
import '../../../../playback/domain/seek_style_resolver.dart';
import '../../../../playback/state/installed_seek_styles_provider.dart';
import '../../../../playback/state/seek_bar_style_provider.dart';

/// Under the Màu title: says when the style in use is a plugin with colours
/// of its own, and gives the one button that switches it. Own colours: the
/// colours below do not apply to it yet ("Dùng màu dưới đây cho {X}"); mine:
/// they replace the plugin's ("Trả {X} về màu plugin"). Nothing for a
/// built-in style, a plugin with theme roles only, or while the plugins load.
class SeekBarPluginColourNotice extends ConsumerWidget {
  const SeekBarPluginColourNotice({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shown = ref.watch(
      resolvedSeekStyleProvider.select((r) => r.shownMain),
    );
    if (shown is! DrawnPlugin) return const SizedBox.shrink();
    final plugin = shown.plugin;
    final origin = pluginOrigin(plugin.spec!);
    if (!origin.ownColours) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final id = plugin.installId;
    final mine = origin.usesMyColour(ref.watch(seekStyleTuningProvider), id);
    final notifier = ref.read(seekStyleTuningProvider.notifier);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: KSpace.x4),
      child: KInlineNotice(
        icon: KIcons.info,
        message: mine
            ? l10n.settingsSeekBarColourNoticeMine(plugin.name)
            : l10n.settingsSeekBarColourNoticeOwn(plugin.name),
        emphasis: plugin.name,
        actionLabel: mine
            ? l10n.settingsSeekBarColourNoticeBack(plugin.name)
            : l10n.settingsSeekBarColourNoticeUse(plugin.name),
        // `update` reads the tuning when the tap happens.
        onAction: () => notifier.update(
          (t) => mine
              ? origin.withoutKey(t, id, 'colour')
              : origin.withValue(t, id, 'colour', 'mine'),
        ),
      ),
    );
  }
}
