import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/async/download_progress.dart';
import '../../../foundation/format/size_text.dart';

/// The status line of a running download, the same words everywhere.
String downloadLabel(AppLocalizations l, DownloadProgress p) {
  final fraction = p.fraction;
  return switch (p.stage) {
    DownloadStage.waiting => l.downloadWaiting,
    DownloadStage.installing => l.downloadInstalling,
    DownloadStage.downloading =>
      fraction == null
          ? l.downloadUnknown
          : l.downloadRunning(
              (fraction * 100).floor(),
              downloadedOf(p.received, p.total, l.localeName),
            ),
  };
}

/// [downloadLabel] as a row's status line. A screen reader hears the stage
/// changes, not every per cent.
class DownloadStatusText extends StatelessWidget {
  const DownloadStatusText(this.progress, {super.key});

  final DownloadProgress progress;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: progress.stage != DownloadStage.downloading,
    child: Text(
      downloadLabel(AppLocalizations.of(context), progress),
      style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
    ),
  );
}

/// The ring of a running download of [name]; no cancel while installing.
KDownloadButton downloadRunningButton(
  AppLocalizations l,
  DownloadProgress p, {
  required String name,
  required VoidCallback onCancel,
}) => KDownloadButton.running(
  value: p.fraction,
  tooltip: p.canCancel
      ? l.downloadCancel(name)
      : l.downloadInstallingNamed(name),
  onCancel: p.canCancel ? onCancel : null,
);
