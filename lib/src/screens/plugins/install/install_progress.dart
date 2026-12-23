import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/downloads/download_status.dart';
import '../../../plugins/domain/install/prepare_result.dart';

/// The framed bar of a package being downloaded and checked, with [Cancel]
/// while it can still be stopped without having been read.
class InstallProgress extends StatelessWidget {
  const InstallProgress({
    super.key,
    required this.progress,
    required this.file,
    required this.checkLine,
    required this.cancelLabel,
    required this.onCancel,
  });

  final PrepareProgress? progress;

  /// A file picked on this device: nothing waits or downloads.
  final bool file;

  /// What is being checked, or null when there is nothing to name.
  final String? checkLine;

  /// Read out and shown as the tooltip of [Cancel].
  final String cancelLabel;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final p = progress;
    final checking = p == null ? file : p.stage != PrepareStage.downloading;
    final total = p?.total;
    final fraction = !checking && p != null && total != null && total > 0
        ? (p.done / total).clamp(0.0, 1.0)
        : null;
    final title = checking
        ? l10n.pluginsPkgCheckingTitle
        : p == null
        ? l10n.downloadWaiting
        : fraction == null
        ? l10n.downloadUnknown
        : l10n.downloadPercent((fraction * 100).floor());
    final line = checking
        ? checkLine
        : p == null
        ? null
        : downloadedOf(p.done, total, l10n.localeName);
    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: KRadius.lg,
      child: Padding(
        padding: const EdgeInsets.all(KSpace.x4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: KSpace.x2,
          children: [
            // The same height with and without [Cancel]: the bar stays put.
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: KLayout.minTarget),
              child: Row(
                spacing: KSpace.x2,
                children: [
                  Expanded(
                    child: Semantics(
                      // Not while downloading: every per cent would be read.
                      liveRegion: checking || p == null,
                      child: Text(title, style: text.titleSmall),
                    ),
                  ),
                  if (!checking)
                    Tooltip(
                      message: cancelLabel,
                      excludeFromSemantics: true,
                      child: TextButton(
                        onPressed: onCancel,
                        child: Text(
                          l10n.pluginsCancel,
                          semanticsLabel: cancelLabel,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            KProgressBar(value: checking ? 1 : fraction, semanticLabel: title),
            if (line != null)
              Text(
                line,
                style: text.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
