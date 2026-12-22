import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/async/download_progress.dart';
import '../../../library/ui/downloads/download_status.dart';
import '../../../plugins/domain/install/free_rule.dart';
import '../../../plugins/state/store_filter.dart';
import '../../../plugins/state/store_view_models.dart';
import '../../../plugins/state/update_downloads_provider.dart';
import '../../../plugins/state/updates_provider.dart';
import '../updates/update_failures.dart';
import 'store_actions.dart';
import 'store_row.dart';

/// A row of the Cập nhật block: one button, an eye (Xem bản cập nhật) when the
/// update adds hosts or permissions, else an upload arrow (Cập nhật) or retry,
/// and the progress ring while it runs. A tap on the row opens the update
/// screen.
class UpdateRow extends ConsumerWidget {
  const UpdateRow({super.key, required this.row, required this.actions});

  final StoreRowView row;
  final StoreActions actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final id = row.installId;
    final review = row.needsReview;
    final run = review ? actions.onReview : actions.onUpdate;
    // Marked as updating without a download (a repair, or only the write left).
    final writing = ref.watch(updatingIdsProvider).contains(id);
    final progress =
        ref.watch(updateProgressProvider.select((s) => s.value?[id])) ??
        (writing ? const DownloadProgress.installing() : null);
    final failure = ref.watch(updateFailuresProvider)[id];
    final retry = failure != null && !review;
    return StoreRowFrame(
      row: row,
      errorLine: progress == null ? failure : null,
      status: progress == null ? null : DownloadStatusText(progress),
      onTap: actions.onReview == null
          ? null
          : () => actions.onReview!(context, row),
      trailing: progress != null
          ? downloadRunningButton(
              l10n,
              progress,
              name: row.name,
              onCancel: () => ref.read(updateDownloadsProvider).cancel(id),
            )
          : KDownloadButton(
              icon: review
                  ? KIcons.eye
                  : retry
                  ? KIcons.refresh
                  : KIcons.upload,
              tooltip: review
                  ? l10n.pluginsReviewTooltip(row.name)
                  : retry
                  ? l10n.downloadRetry(row.name)
                  : l10n.pluginsUpdateTooltip(row.name),
              onPressed: () => run?.call(context, row),
            ),
    );
  }
}

/// A row of the Đã cài block: a tap opens the plugin page, the trash button
/// asks to remove it.
class InstalledRow extends StatelessWidget {
  const InstalledRow({super.key, required this.row, required this.actions});

  final StoreRowView row;
  final StoreActions actions;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final remove = actions.onRemove;
    return StoreRowFrame(
      row: row,
      showSetupStatus: true,
      onTap: actions.onOpenPlugin == null
          ? null
          : () => actions.onOpenPlugin!(context, row),
      trailing: KDownloadButton(
        icon: KIcons.delete,
        emphasis: KIconEmphasis.critical,
        tooltip: l10n.pluginsRemoveTooltip(row.name),
        onPressed: () => remove?.call(context, row),
      ),
    );
  }
}

/// A row of the Chưa cài block with its [Cài] button. A streaming
/// plugin past the Free limit opens nothing: it says why in one line.
class AvailableRow extends StatelessWidget {
  const AvailableRow({super.key, required this.row, required this.actions});

  final StoreRowView row;
  final StoreActions actions;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final blocked = row.state == StoreItemState.locked;
    final install = actions.onInstall;
    final VoidCallback? run = blocked
        ? () => showAppSnackBar(
            context,
            l10n.pluginsFreeStreamingLimit(freeStreamingLimit),
          )
        : install == null
        ? null
        : () => install(context, row);
    return StoreRowFrame(
      row: row,
      onTap: run,
      trailing: KDownloadButton(
        icon: KIcons.download,
        tooltip: l10n.pluginsInstallTooltip(row.name),
        onPressed: () => run?.call(),
      ),
    );
  }
}
