import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/async/download_progress.dart';
import '../../../library/ui/downloads/download_status.dart';
import '../../../plugins/domain/install/free_rule.dart';
import '../../../plugins/state/plugin_actions_provider.dart';
import '../../../plugins/state/store_filter.dart';
import '../../../plugins/state/store_view_models.dart';
import '../../../plugins/state/update_downloads_provider.dart';
import '../../../plugins/state/updates_provider.dart';
import '../updates/update_failures.dart';
import 'store_actions.dart';
import 'store_row.dart';

/// A row of the Cập nhật block: one button, an upload arrow (Cập nhật) or
/// retry, and the progress ring while it runs. A tap on the row opens the
/// update screen.
class UpdateRow extends ConsumerWidget {
  const UpdateRow({super.key, required this.row, required this.actions});

  final StoreRowView row;
  final StoreActions actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final id = row.installId;
    // Marked as updating without a download (a repair, or only the write left).
    final writing = ref.watch(updatingIdsProvider).contains(id);
    final progress =
        ref.watch(updateProgressProvider.select((s) => s.value?[id])) ??
        (writing ? const DownloadProgress.installing() : null);
    final failure = ref.watch(updateFailuresProvider)[id];
    final retry = failure != null;
    return StoreRowFrame(
      row: row,
      errorLine: progress == null ? failure : null,
      status: progress == null ? null : DownloadStatusText(progress),
      onTap: actions.onOpenUpdate == null
          ? null
          : () => actions.onOpenUpdate!(context, row),
      trailing: progress != null
          ? downloadRunningButton(
              l10n,
              progress,
              name: row.name,
              onCancel: () => ref.read(updateDownloadsProvider).cancel(id),
            )
          : KDownloadButton(
              icon: retry ? KIcons.refresh : KIcons.upload,
              tooltip: retry
                  ? l10n.downloadRetry(row.name)
                  : l10n.pluginsUpdateTooltip(row.name),
              onPressed: () => actions.onUpdate?.call(context, row),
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

/// A row of the Chưa cài block with its [Cài] button. A plugin whose kind is
/// at its Free limit opens nothing: it says why in one line.
class AvailableRow extends ConsumerWidget {
  const AvailableRow({super.key, required this.row, required this.actions});

  final StoreRowView row;
  final StoreActions actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    // Only a playing source is locked among the streaming entries.
    final full = row.state == StoreItemState.locked
        ? freeSlotOf(row.kind, playsMusic: true)
        : null;
    final limits = ref.watch(freePluginLimitsProvider);
    final install = actions.onInstall;
    final VoidCallback? run = full != null
        ? () => showAppSnackBar(
            context,
            l10n.pluginsFreeLimit(full.name, limits[full]!),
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
