import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../domain/reading/reading_prefs.dart';
import '../../../domain/translation/translation_status.dart';
import '../../../state/reading/ai_reading_providers.dart';
import '../../../state/reading/reading_prefs_provider.dart';
import '../../../state/translation/translation_providers.dart';
import '../../../state/translation/translation_services_provider.dart';
import '../../../state/translation/translation_tune_provider.dart';
import 'translate_frame.dart';
import 'translate_retranslate.dart';

/// The one bar under the pages, only when there is work. The translation's
/// comes first: the saved one is another plugin's, or was made with other
/// settings. Else the AI reading's, for another model or plugin version.
class TranslateBottomBar extends ConsumerWidget {
  const TranslateBottomBar({
    super.key,
    required this.control,
    required this.on,
    required this.service,
    required this.onRetranslate,
  });

  final TranslateModalControl control;

  /// Whether translation is on.
  final bool on;

  /// The chosen service; without one nothing can be translated again.
  final TranslateService? service;
  final VoidCallback onRetranslate;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      _translation(context, ref) ??
      _reading(context, ref) ??
      const SizedBox.shrink();

  Widget? _translation(BuildContext context, WidgetRef ref) {
    final chosen = service;
    if (!on || chosen == null) return null;
    final l10n = AppLocalizations.of(context);
    final view = ref.watch(trackTranslationProvider(control.trackId));
    final status = view.status;
    final String title;
    final String line;
    if (status is StatusOther) {
      final services = ref.watch(translateServicesProvider).value;
      final other = services?.all
          .where((s) => s.installId == status.installId)
          .firstOrNull;
      if (other == null) return null;
      title = l10n.lyricsTranslationCreditOther(other.name);
      line = l10n.lyricsTranslateBarOtherLine(chosen.name);
    } else if (status is StatusReady && view.settingsDiffer) {
      final asked = ref.watch(translateTuneProvider(chosen.installId));
      final tune = asked.value;
      // While it loads the bar is still the translation's: the AI reading's
      // must not flash in its place.
      if (tune == null) {
        return asked.isLoading ? const SizedBox.shrink() : null;
      }
      final diff = translateSettingsDiff(view.settingsJson, tune);
      title = l10n.lyricsTranslateBarDiffTitle;
      line = [
        if (diff.model case (final from, final to)) '$from → $to',
        if (diff.style case (final from, final to)) '$from → $to',
        if (diff.note) l10n.lyricsTranslateDiffNote,
        if (diff.version) l10n.lyricsTranslateDiffVersion,
      ].join(', ');
    } else {
      return null;
    }
    return _WorkBar(
      title: title,
      line: line,
      action: l10n.lyricsTranslateRetranslate,
      onPressed: onRetranslate,
    );
  }

  Widget? _reading(BuildContext context, WidgetRef ref) {
    final id = control.trackId;
    final global = ref.watch(globalReadingPrefsProvider);
    final own =
        ref.watch(trackReadingOverrideProvider(id)).value ??
        TrackReadingOverride.empty;
    if ((own.source ?? global.source) != ReadingSourceMode.aiPlugin) {
      return null;
    }
    final view = ref.watch(trackAiReadingProvider(id));
    final installId = view.installId;
    if (view.status is! StatusReady ||
        !view.settingsDiffer ||
        installId == null) {
      return null;
    }
    final plugin = ref
        .watch(readingPluginsProvider)
        .value
        ?.where((p) => p.installId == installId)
        .firstOrNull;
    final tune = ref.watch(translateTuneProvider(installId)).value;
    if (plugin == null || tune == null) return null;
    final l10n = AppLocalizations.of(context);
    // A reading depends on the model and the plugin version only.
    final diff = translateSettingsDiff(view.settingsJson, tune);
    final line = switch (diff.model) {
      (final from, final to) => l10n.lyricsReadingBarModel(
        plugin.name,
        from,
        to,
      ),
      null when diff.version => l10n.lyricsTranslateDiffVersion,
      null => null,
    };
    if (line == null) return null;
    return _WorkBar(
      title: l10n.lyricsReadingBarDiffTitle,
      line: line,
      action: l10n.lyricsReadingAgain,
      onPressed: () => rerunReadingInBackground(context, control, plugin.name),
    );
  }
}

class _WorkBar extends StatelessWidget {
  const _WorkBar({
    required this.title,
    required this.line,
    required this.action,
    required this.onPressed,
  });

  final String title;
  final String line;
  final String action;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context).textTheme;
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: theme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
        ),
        if (line.isNotEmpty)
          Text(
            line,
            style: theme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
      ],
    );
    final button = KModalButton(label: action, onPressed: onPressed);
    // Large text has no room beside the button.
    final stacked = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    return ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          KSpace.x6,
          KSpace.x3,
          KSpace.x4,
          KSpace.x4,
        ),
        child: stacked
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  words,
                  Align(alignment: Alignment.centerRight, child: button),
                ],
              )
            : Row(
                children: [
                  Expanded(child: words),
                  const KGap(KSpace.x2),
                  button,
                ],
              ),
      ),
    );
  }
}
