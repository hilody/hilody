import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../ai/state/store_skill_ops.dart';
import '../../../../ai/state/store_skill_providers.dart';
import '../../../../foundation/text/text_fold.dart';
import '../../../../plugins/state/plugin_store_providers.dart';
import '../../../../plugins/state/store_filter.dart' show StoreItemState;
import '../../../skills/skill_paths.dart';
import 'skill_slash_switch.dart';

final _log = Logger('settings.ai_skills');

/// "Từ cửa hàng": the installed repository skills by name, under the user's
/// own, and the way into the store.
class StoreSkillsSection extends ConsumerWidget {
  const StoreSkillsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final items = ref.watch(storeSkillItemsProvider);
    final installed = items.value?.where((i) => i.installed != null).toList()
      ?..sort((a, b) {
        final byName = foldDiacritics(a.name).compareTo(foldDiacritics(b.name));
        return byName != 0 ? byName : a.installId.compareTo(b.installId);
      });
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    return SetupSection(
      title: Text(l10n.aiSetStoreSection),
      headingGap: desktop ? KSpace.x1 : 0,
      action: TextButton(
        onPressed: () => unawaited(context.push(SkillPaths.home)),
        style: TextButton.styleFrom(
          tapTargetSize: desktop
              ? MaterialTapTargetSize.shrinkWrap
              : MaterialTapTargetSize.padded,
        ),
        child: Text(
          l10n.aiSetStoreButton,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      children: [
        if (installed == null && items.hasError)
          SetupRowFrame(
            leading: const Icon(KIcons.skill),
            title: Text(l10n.aiSetSkillsError),
            trailing: KErrorAction(
              label: l10n.aiSetSkillsRetry,
              onPressed: () {
                ref.invalidate(storeSkillsProvider);
                ref.invalidate(pluginReposProvider);
              },
            ),
          )
        else if (installed == null)
          SetupRowFrame(
            leading: const KSpinner(size: KIconSize.xs),
            title: Text(l10n.aiSetSkillsLoading),
          )
        else if (installed.isEmpty)
          SetupNote(child: Text(l10n.aiSetStoreSectionEmpty))
        else
          for (final item in installed)
            _StoreRow(key: ValueKey(item.installId), item: item),
      ],
    );
  }
}

/// One installed repository skill: tap opens its page.
class _StoreRow extends ConsumerWidget {
  const _StoreRow({super.key, required this.item});

  final StoreSkillItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      button: true,
      child: SetupRowFrame(
        leading: Container(
          width: KSpace.x6,
          height: KSpace.x6,
          decoration: BoxDecoration(
            color: scheme.tertiaryContainer,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Icon(
            KIcons.skill,
            size: KIconSize.xs,
            color: scheme.onTertiaryContainer,
          ),
        ),
        title: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text.rich(
          TextSpan(
            children: [
              if (item.state == StoreItemState.updateAvailable) ...[
                TextSpan(
                  text: l10n.aiSetStoreRowNew,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const TextSpan(text: ' · '),
              ],
              TextSpan(text: item.description),
            ],
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        onTap: () => unawaited(context.push(SkillPaths.page(item.installId))),
        trailing: SkillSlashSwitch(
          value: item.installed!.skill.showInSlash,
          name: item.name,
          onChanged: (show) => _setShowInSlash(context, ref, show),
        ),
      ),
    );
  }

  /// Done once the value is stored and the list has been read back.
  Future<void> _setShowInSlash(
    BuildContext context,
    WidgetRef ref,
    bool show,
  ) async {
    final failed = AppLocalizations.of(context).aiSetSkillWriteFailed;
    final messenger = ScaffoldMessenger.maybeOf(context);
    // Taken now: the row may be gone when the write ends.
    final container = ProviderScope.containerOf(context, listen: false);
    final ops = ref.read(storeSkillOpsProvider.notifier);
    if (!await ops.setShowInSlash(item.installId, show: show)) {
      showAppSnackBarOn(messenger, failed);
    }
    try {
      final _ = await container.refresh(storeSkillsProvider.future);
    } on Object catch (e) {
      _log.warning('reading the skills failed: ${e.runtimeType}');
    }
  }
}
