import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../foundation/format/time_of_day_text.dart';
import '../../../domain/lyrics.dart';
import '../../../domain/reading/reading_prefs.dart';
import '../../../domain/translation/translation_failure.dart';
import '../../../domain/translation/translation_status.dart';
import '../../../state/reading/ai_reading_providers.dart';
import '../../../state/reading/reading_commands.dart';
import '../../../state/reading/reading_script_provider.dart';
import '../../../state/track_lyrics_providers.dart';
import '../../lyrics_plain_rows.dart';
import '../../lyrics_spinner.dart';
import '../translation_language_name.dart';
import 'translate_failure_labels.dart';
import 'translate_frame.dart';
import 'translate_links.dart';
import 'translate_retranslate.dart';
import 'translate_service_row.dart';
import 'translate_status_parts.dart';

/// The source row of "Phiên âm" while its source is the AI plugin: the plugin,
/// what it is doing for this song and ↻.
class TranslateAiReadingRow extends ConsumerWidget {
  const TranslateAiReadingRow({
    super.key,
    required this.control,
    required this.lyrics,
    required this.choice,
    required this.scope,
    required this.onTap,
  });

  final TranslateModalControl control;
  final Lyrics lyrics;

  /// The plugin this song asks for.
  final AiPluginChoice? choice;

  /// "Default for every song" or "This song only · default: …".
  final String scope;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final list = ref.watch(readingPluginsProvider);
    final plugins = list.value;
    // "Unknown" never reads as "none". A list that failed still leaves the
    // source page reachable.
    if (plugins == null) {
      return _row(
        title: Text(l.lyricsReadingAi),
        onTap: list.hasError ? onTap : null,
      );
    }
    final plugin = plugins.where((p) => p.choice == choice).firstOrNull;
    final id = control.trackId;
    final view = plugin == null ? null : ref.watch(trackAiReadingProvider(id));
    final status = view?.status;
    final failure = status is StatusFailed ? status.failure : null;
    if (plugin == null || failure is NoService || failure is PluginGone) {
      return _row(
        leading: Icon(KIcons.help, color: scheme.error),
        title: Text(l.lyricsReadingAi),
        subtitle: Text(
          l.lyricsReadingUnset,
          style: TextStyle(color: scheme.error),
        ),
        onTap: onTap,
      );
    }
    final tag = ref.watch(
      lyricsFactsProvider(id).select((f) => f.value?.languageTag),
    );
    final cantonese = effectiveReadingTag(tag, lyrics) == 'yue';
    final running = !cantonese && status is StatusLoading;
    final again = !cantonese && !running && status is! StatusIdle;
    final row = _row(
      leading: TranslateServiceIcon(service: plugin),
      title: TranslateServiceName(plugin),
      subtitle: Text(
        cantonese
            ? l.lyricsReadingNoCantonese
            : running
            ? l.lyricsReadingRunning
            : scope,
      ),
      action: running
          ? SizedBox.square(
              dimension: KSpace.x10,
              child: Center(
                child: LyricsSpinner(size: KIconSize.sm, color: scheme.primary),
              ),
            )
          : again
          ? KIconButton(
              icon: KIcons.refresh,
              shape: KIconButtonShape.circle,
              tooltip: l.lyricsReadingAgain,
              onPressed: () => status is StatusFailed
                  ? ref.read(readingCommandsProvider).retry(id)
                  : rerunReadingInBackground(context, control, plugin.name),
            )
          : null,
      onTap: onTap,
    );
    final text = failure == null || cantonese
        ? null
        : readingFailureText(
            l,
            failure,
            plugin: plugin.name,
            language: (code) => translationLanguageName(l, code),
            clock: (time) => timeOfDayText(time),
          );
    if (text == null) return row;
    // What the lyrics show meanwhile; a failed re-run keeps the old reading.
    final line = text.line ?? '';
    final shown = view!.map.isEmpty
        ? l.lyricsReadingFailRest(line)
        : view.linesTotal > 0
        ? l.lyricsReadingFailPartial(line)
        : line;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row,
        TranslateFailureStrip(
          text: TranslateStatusText(
            title: text.title,
            icon: text.icon,
            line: shown,
            actions: text.actions,
          ),
          changeServiceLabel: l.lyricsReadingChangePlugin,
          onAction: (action) => switch (action) {
            TranslateAction.configure => openTranslatePlugin(
              context,
              ref,
              control,
              plugin.installId,
            ),
            TranslateAction.retry =>
              ref.read(readingCommandsProvider).retry(id),
            _ => onTap(),
          },
        ),
      ],
    );
  }

  Widget _row({
    Widget? leading,
    required Widget title,
    Widget? subtitle,
    Widget? action,
    VoidCallback? onTap,
  }) => LyricsPlainRows(
    child: KListRow(
      leading: leading ?? const Icon(KIcons.extension),
      title: title,
      subtitle: subtitle,
      trailing: onTap == null
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [?action, const Icon(KIcons.chevronRight)],
            ),
      onTap: onTap,
    ),
  );
}
