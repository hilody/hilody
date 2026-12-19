import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../plugins/common/plugin_labels.dart';
import '../../settings/ui/appearance/seek_bar_preview_clock.dart';
import '../state/skin_preview_view_provider.dart';
import 'skin_preview_stage.dart';
import 'skin_preview_target.dart';

/// Themed preview stage host for `SkinPreviewPage`: renders loading progress,
/// download/unreadable error state, or the live [SkinPreviewStage].
class SkinPreviewStageArea extends StatelessWidget {
  const SkinPreviewStageArea({
    super.key,
    required this.target,
    required this.data,
    required this.clock,
    required this.previewDark,
    required this.preparing,
    required this.downloadFailed,
    required this.trackIndex,
    required this.hasWaveform,
    required this.fullscreen,
    required this.onRetryPrepare,
    required this.onPrevTrack,
    required this.onNextTrack,
    required this.onToggleFullscreen,
  });

  final SkinPreviewTarget target;
  final SkinPreviewViewData data;
  final SeekPreviewClock clock;
  final bool previewDark;
  final bool preparing;
  final bool downloadFailed;
  final int trackIndex;
  final bool hasWaveform;
  final bool fullscreen;
  final VoidCallback onRetryPrepare;
  final VoidCallback onPrevTrack;
  final VoidCallback onNextTrack;
  final VoidCallback onToggleFullscreen;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final stageTheme = buildHilodyTheme(
      brightness: previewDark ? Brightness.dark : Brightness.light,
    );
    return Theme(
      data: stageTheme,
      child: Builder(
        builder: (context) {
          final scheme = Theme.of(context).colorScheme;
          final text = Theme.of(context).textTheme;
          if (preparing) {
            final label = switch (target) {
              FileSkinPreviewTarget() => l10n.skinsPreviewLoadingFile,
              CatalogSkinPreviewTarget(:final item) when item.size != null =>
                l10n.skinsPreviewLoading(formatPackageSize(item.size!)),
              _ => l10n.skinsPreviewLoadingFile,
            };
            return ColoredBox(
              color: scheme.surface,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: KSpace.x4,
                  children: [
                    const CircularProgressIndicator(),
                    Text(
                      label,
                      style: text.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }
          if (downloadFailed || data.draw == null) {
            return ColoredBox(
              color: scheme.surface,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(KSpace.x6),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: KSpace.x3,
                    children: [
                      Icon(
                        data.isInstalled
                            ? KIcons.errorCircle
                            : KIcons.offlineNetwork,
                        size: KIconSize.xl,
                        color: scheme.onSurfaceVariant,
                      ),
                      Text(
                        data.isInstalled
                            ? l10n.skinsSeekBarUnreadableTitle
                            : l10n.skinsPreviewLoadFailed,
                        style: text.bodyMedium,
                        textAlign: TextAlign.center,
                      ),
                      if (!data.isInstalled)
                        FilledButton.tonal(
                          onPressed: onRetryPrepare,
                          child: Text(l10n.pluginsRetry),
                        ),
                    ],
                  ),
                ),
              ),
            );
          }
          return SkinPreviewStage(
            clock: clock,
            draw: data.draw!,
            decoded: data.decoded,
            trackIndex: trackIndex,
            onPrevTrack: onPrevTrack,
            onNextTrack: onNextTrack,
            hasWaveform: hasWaveform,
            fullscreen: fullscreen,
            onToggleFullscreen: onToggleFullscreen,
          );
        },
      ),
    );
  }
}
