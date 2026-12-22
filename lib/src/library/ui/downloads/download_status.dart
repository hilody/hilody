import 'dart:math' as math;

import 'package:hilody_ui/hilody_ui.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/async/download_progress.dart';

const _mib = 1024 * 1024;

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

/// `4.4 / 10.4 MB` or `24 / 38 KB`: the unit follows the total and is written
/// once. Without a total only the received part is written.
String downloadedOf(int received, int? total, String locale) {
  final whole = total != null && total > 0 ? total : null;
  final got = whole == null ? received : math.min(received, whole);
  final mb = (whole ?? got) >= _mib;
  final decimal = NumberFormat('0.0', locale);
  String number(int bytes) {
    if (mb) return decimal.format(bytes / _mib);
    return '${bytes > 0 ? math.max(1, (bytes / 1024).round()) : 0}';
  }

  final amount = whole == null
      ? number(got)
      : '${number(got)} / ${number(whole)}';
  return '$amount ${mb ? 'MB' : 'KB'}';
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
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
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
  tooltip: p.canCancel ? l.downloadCancel(name) : l.downloadInstalling,
  onCancel: p.canCancel ? onCancel : null,
);
