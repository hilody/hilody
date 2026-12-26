import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../lyrics/ui/lyrics_spinner.dart';
import '../../../plugins/domain/install/prepare_result.dart';
import '../../plugins/install/install_progress.dart';
import '../../settings/ui/appearance/seek_bar_preview_clock.dart';
import '../parts/skin_part_preview.dart';
import '../state/skin_preview_view_provider.dart';
import 'skin_preview_controls.dart';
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
    required this.progress,
    required this.onCancelPrepare,
    required this.trackIndex,
    required this.hasWaveform,
    required this.translated,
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
  final PrepareProgress? progress;
  final VoidCallback onCancelPrepare;
  final int trackIndex;
  final bool hasWaveform;
  final bool translated;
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
            return ColoredBox(
              color: scheme.surface,
              child: Center(
                // Scrolls when a short stage meets large text.
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(KSpace.x6),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: KLayout.dialog),
                    child: InstallProgress(
                      progress: progress,
                      file: target is FileSkinPreviewTarget,
                      checkLine: null,
                      cancelLabel: switch (target) {
                        CatalogSkinPreviewTarget(:final item) =>
                          l10n.downloadCancel(item.name),
                        _ => l10n.pluginsCancel,
                      },
                      onCancel: onCancelPrepare,
                    ),
                  ),
                ),
              ),
            );
          }
          if (!downloadFailed) {
            if (data.partPreview case final preview?) {
              return _partStage(context, preview);
            }
          }
          if (downloadFailed || data.broken || data.draw == null) {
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
                        data.isInstalled || data.broken
                            ? KIcons.errorCircle
                            : KIcons.offlineNetwork,
                        size: KIconSize.xl,
                        color: scheme.onSurfaceVariant,
                      ),
                      Text(
                        data.isInstalled || data.broken
                            ? l10n.skinsSeekBarUnreadableTitle
                            : l10n.skinsPreviewLoadFailed,
                        style: text.bodyMedium,
                        textAlign: TextAlign.center,
                      ),
                      if (!data.isInstalled && !data.broken)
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

  /// A part's own stage over the player buttons, with the seek bar of the set
  /// between them on the same clock.
  Widget _partStage(BuildContext context, SkinPartPreview preview) {
    final track = samplePreviewTracks[trackIndex % samplePreviewTracks.length];
    // Fullscreen and beside the panel the stage reaches the system bar.
    final bottom = fullscreen || KPreviewSplitLayout.isSideBySideOf(context)
        ? MediaQuery.paddingOf(context).bottom
        : 0.0;
    return ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: Stack(
        children: [
          KAreaBuilder(
            // A short stage scrolls instead of losing its buttons.
            builder: (context, area) => SingleChildScrollView(
              child: SizedBox(
                height: math.max(area.height, skinPartStageMinHeight),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          preview.stage(
                            translated: translated,
                            clock: clock,
                            cover: track.title,
                            artist: track.artist,
                          ),
                          Consumer(
                            builder: (context, ref, _) =>
                                preview.watchLoading(ref)
                                ? Center(
                                    child: LyricsSpinner(
                                      size: KIconSize.xl,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .primary,
                                      label: AppLocalizations.of(context)
                                          .skinsPreviewLoading,
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ),
                    ),
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: _partControlsMaxWidth,
                        ),
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            KSpace.x6,
                            KSpace.x2,
                            KSpace.x6,
                            KSpace.x2 + bottom,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: KSpace.x2,
                            children: [
                              if (data.draw case final draw?)
                                PreviewSeekBar(
                                  clock: clock,
                                  draw: draw,
                                  decoded: data.decoded,
                                  hasWaveform: hasWaveform,
                                ),
                              PreviewTransport(
                                clock: clock,
                                onPrevTrack: onPrevTrack,
                                onNextTrack: onNextTrack,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          PreviewFullscreenButton(
            fullscreen: fullscreen,
            onPressed: onToggleFullscreen,
          ),
        ],
      ),
    );
  }
}

/// The least height of a part's stage: a few lines over the buttons.
const double skinPartStageMinHeight = 300;

/// The widest the seek bar and buttons of a part's stage get.
const double _partControlsMaxWidth = 560;
