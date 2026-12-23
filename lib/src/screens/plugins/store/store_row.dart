import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../ai/domain/output/chat_readiness.dart';
import '../../../ai/state/chat_providers.dart';
import '../../../plugins/domain/package/plugin_kind.dart';
import '../../../plugins/state/store_filter.dart';
import '../../../plugins/state/store_view_models.dart';
import '../common/plugin_icon.dart';
import '../common/plugin_labels.dart';

/// The frame every store row shares: icon, name, kind and author tags,
/// then [trailing]. No description, no version.
class StoreRowFrame extends ConsumerWidget {
  const StoreRowFrame({
    super.key,
    required this.row,
    this.trailing,
    this.onTap,
    this.errorLine,
    this.status,
    this.showSetupStatus = false,
  });

  final StoreRowView row;
  final Widget? trailing;
  final VoidCallback? onTap;

  /// A red line in place of the tags (a failed update).
  final String? errorLine;

  /// In place of the tags while there is no [errorLine] (a running update).
  final Widget? status;

  /// Shows what the plugin still needs ("Cần API key"); only the Đã cài
  /// block asks for it.
  final bool showSetupStatus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final kind = kindLabel(l10n, row.kind);
    final setup = _chatStatus(l10n, ref);
    final error = errorLine;
    final line = error == null
        ? status
        : Semantics(
            liveRegion: true,
            child: Text(error, style: TextStyle(color: scheme.error)),
          );
    final tags = KTagRow(
      fixed: [if (kind != null) KChip.tag(label: Text(kind))],
      shrinking: [
        KChip.tag(
          label: Text(
            row.author.isEmpty ? l10n.pluginsAuthorUnknown : row.author,
          ),
          outlined: true,
        ),
        if (setup != null)
          Text(
            setup,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
      ],
    );
    return SetupRowFrame(
      leading: PluginIcon(
        installId: row.installId,
        kind: row.kind,
        alerted: row.alerted,
      ),
      title: Text(row.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const KGap(KSpace.x1),
          // One thing only: the error, else the status, else the tags. The
          // hidden tags keep the row at one height while that changes.
          if (line == null)
            tags
          else
            Stack(
              alignment: AlignmentDirectional.centerStart,
              children: [
                Visibility(
                  visible: false,
                  maintainState: true,
                  maintainAnimation: true,
                  maintainSize: true,
                  child: tags,
                ),
                line,
              ],
            ),
        ],
      ),
      contentPadding: trailing == null
          ? null
          : const EdgeInsets.fromLTRB(
              KSpace.x4,
              KSpace.x2,
              KSpace.x2,
              KSpace.x2,
            ),
      trailing: trailing,
      onTap: onTap,
    );
  }

  /// "Cần API key" for an installed AI chat plugin whose key field is empty
  /// (the same answer the chat composer uses); null for everything else.
  String? _chatStatus(AppLocalizations l10n, WidgetRef ref) {
    final installed =
        row.state == StoreItemState.installed ||
        row.state == StoreItemState.updateAvailable;
    if (!showSetupStatus || !installed || row.kind != PluginKind.aiChat) {
      return null;
    }
    final plugins = ref.watch(chatPluginsProvider).value;
    final info = plugins
        ?.where((p) => p.installId == row.installId)
        .firstOrNull;
    final readiness = info?.readiness;
    return readiness is ChatNeedsKey ? l10n.aiSetServiceNeedsKey : null;
  }
}
