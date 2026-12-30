import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../foundation/format/time_of_day_text.dart';
import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/ui/leave_root_pages.dart';
import '../../../library/ui/covers/source_mark.dart';
import '../../../library/ui/source_status_card.dart';
import '../../../playback/state/now_playing_panel.dart';
import '../../../plugins/domain/plugin_page_location.dart';
import '../../domain/online/lyrics_source.dart';
import '../../domain/online/online_search_state.dart';
import '../lyrics_spinner.dart';

/// One spinner and what is waited for: the picker before its first search, the
/// preview before its lyrics.
class PickerLoadingNote extends StatelessWidget {
  const PickerLoadingNote({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: KSpace.x4,
        vertical: KSpace.x3,
      ),
      child: Row(
        spacing: KSpace.x3,
        children: [
          LyricsSpinner(size: KIconSize.sm, color: scheme.onSurfaceVariant),
          Expanded(
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}

/// The card line of a source that failed, needs setup or is paused.
SourceStatus pickerProblemStatus(
  AppLocalizations l10n,
  LyricsSource source,
  SourceSearch part, {
  required VoidCallback onRetry,
  required bool Function() closePicker,
}) {
  final asking = part.retrying;
  final needsConfig = !asking && part.phase == SourceSearchPhase.needsConfig;
  final until = !asking && part.phase == SourceSearchPhase.paused
      ? part.until
      : null;
  return SourceStatus(
    key: source.id,
    mark: SourceMark.plugin(source.id, source.name, size: 32),
    name: source.name,
    line: pickerProblemText(l10n, part),
    failed: !asking,
    lineIsError: !asking && !needsConfig && until == null,
    retrying: asking,
    onRetry: needsConfig ? null : onRetry,
    retryAt: until,
    action: needsConfig
        ? _OpenPluginButton(source: source, closePicker: closePicker)
        : null,
  );
}

/// Why such a source has no results.
String pickerProblemText(AppLocalizations l10n, SourceSearch part) {
  if (part.retrying) return l10n.librarySourceRetrying;
  return switch ((part.phase, part.until)) {
    (SourceSearchPhase.needsConfig, _) => l10n.lyricsSettingsSourceNeedsConfig,
    (SourceSearchPhase.paused, final until?) => l10n.librarySourceBusyUntil(
      timeOfDayText(until),
    ),
    _ => l10n.searchPlaceNoAnswer,
  };
}

/// Opens the plugin page of a source that needs setup: the router is taken
/// before the picker closes, because its context is gone after it pops.
class _OpenPluginButton extends ConsumerWidget {
  const _OpenPluginButton({required this.source, required this.closePicker});

  final LyricsSource source;

  /// Closes the picker (and the preview over it); true when it did.
  final bool Function() closePicker;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final router = GoRouter.of(context);
    final panel = ref.read(nowPlayingPanelProvider.notifier);
    return KIconButton(
      icon: KIcons.openInNew,
      tooltip: l10n.lyricsPickerOpenPlugin,
      semanticLabel: '${source.name}, ${l10n.lyricsPickerOpenPlugin}',
      onPressed: () {
        if (!closePicker()) return;
        fromShell(router, () {
          // The desktop Now Playing panel would hide the page.
          panel.close();
          router.go(
            pluginPageLocation(source.id, section: pluginPageConfigSection),
          );
        });
      },
    );
  }
}
