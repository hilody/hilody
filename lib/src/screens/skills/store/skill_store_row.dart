import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../ai/state/store_skill_ops.dart';
import '../../../ai/state/store_skill_providers.dart';
import '../../../plugins/state/store_filter.dart';
import '../../plugins/updates/update_failures.dart';
import '../../store_frame/store_row_subtitle.dart';
import '../skill_tile.dart';

/// One skill of the store: tile, name, what its tools may do, its author, and
/// the one button its state has. A tap on the row opens the skill's page.
class SkillStoreRow extends ConsumerWidget {
  const SkillStoreRow({
    super.key,
    required this.item,
    required this.onOpen,
    required this.onUpdate,
    required this.onRemove,
  });

  final StoreSkillItem item;
  final VoidCallback onOpen;
  final VoidCallback onUpdate;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final id = item.installId;
    final busy = ref.watch(
      storeSkillOpsProvider.select((ids) => ids.contains(id)),
    );
    final failure = ref.watch(updateFailuresProvider.select((m) => m[id]));
    final changes = item.tools.any(ref.watch(skillToolChangesDataProvider));
    final tags = KTagRow(
      fixed: [
        KChip.tag(
          label: Text(
            changes ? l10n.aiSetSkillToolWrite : l10n.aiSetSkillToolRead,
          ),
        ),
      ],
      shrinking: [
        KChip.tag(
          label: Text(
            item.author.isEmpty ? l10n.pluginsAuthorUnknown : item.author,
          ),
          outlined: true,
        ),
      ],
    );
    return SetupRowFrame(
      leading: const SkillTile(),
      title: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: StoreRowSubtitle(
        tags: tags,
        line: busy || failure == null
            ? null
            : Semantics(
                liveRegion: true,
                child: Text(failure, style: TextStyle(color: scheme.error)),
              ),
      ),
      contentPadding: const EdgeInsets.fromLTRB(
        KSpace.x4,
        KSpace.x2,
        KSpace.x2,
        KSpace.x2,
      ),
      onTap: onOpen,
      trailing: busy
          ? KDownloadButton.running(
              tooltip: item.installed == null
                  ? l10n.aiSetStoreInstalling
                  : l10n.aiSetStoreUpdating,
            )
          : switch (item.state) {
              StoreItemState.updateAvailable => KDownloadButton(
                icon: KIcons.upload,
                tooltip: l10n.pluginsUpdateTooltip(item.name),
                onPressed: onUpdate,
              ),
              StoreItemState.installed => KDownloadButton(
                icon: KIcons.delete,
                emphasis: KIconEmphasis.critical,
                tooltip: l10n.pluginsRemoveTooltip(item.name),
                onPressed: onRemove,
              ),
              // A repository skill is neither locked nor listed for a newer
              // app.
              StoreItemState.notInstalled ||
              StoreItemState.locked ||
              StoreItemState.needsNewerApp => KDownloadButton(
                icon: KIcons.download,
                tooltip: l10n.pluginsInstallTooltip(item.name),
                onPressed: onOpen,
              ),
            },
    );
  }
}

/// Seven empty rows while the list is being read.
class SkillStoreSkeleton extends StatelessWidget {
  const SkillStoreSkeleton({super.key});

  static const _rows = 7;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme;
    return Semantics(
      container: true,
      label: AppLocalizations.of(context).aiSetStoreLoading,
      child: ExcludeSemantics(
        child: Column(
          children: [
            for (var i = 0; i < _rows; i++)
              KCardSlice(
                first: i == 0,
                last: i == _rows - 1,
                child: SetupRowFrame(
                  leading: SizedBox.square(
                    dimension: KSpace.x9,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.onSurface
                            .withValues(alpha: 0.12),
                        borderRadius: KRadius.sm,
                      ),
                    ),
                  ),
                  title: KSkeletonLine(
                    fontSize: style.bodyLarge?.fontSize ?? 16,
                    widthFactor: 0.45,
                  ),
                  subtitle: KSkeletonLine(
                    fontSize: style.bodyMedium?.fontSize ?? 14,
                    widthFactor: 0.75,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
