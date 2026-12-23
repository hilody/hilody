import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../ai/domain/skills/ai_skill.dart';
import '../../../../ai/domain/skills/skill_validation.dart';
import '../../../../ai/state/ai_skill_providers.dart';
import '../../../../ai/state/skill_ops.dart';
import '../../../../platform/state/document_picker_provider.dart';
import '../../settings_routes.dart';
import '../settings_scaffold.dart';
import 'skill_export_flow.dart';
import 'skill_import_flow.dart';

final _log = Logger('settings.ai_skills');

/// Settings › AI chat › Skill: the user's skills by name, each with the switch
/// that shows it in "/" and its ⋮ menu, then "Tạo skill".
class AiSkillsPage extends ConsumerWidget {
  const AiSkillsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final skills = ref.watch(aiSkillsProvider);
    final list = skills.value;
    final files = ref.watch(documentPickerSupportedProvider);
    final title = l10n.aiSetSkillsSection;
    return SettingsScaffold(
      title: l10n.aiSetSkillsTitle,
      parentPath: SettingsPaths.ai,
      children: [
        SetupSection(
          title: Text(title),
          hint: l10n.aiSetSkillsSectionHint,
          hintTooltip: l10n.settingsSectionHintTooltip(title),
          hintTitle: title,
          children: [
            if (list == null && skills.hasError)
              SetupRowFrame(
                leading: const Icon(KIcons.skill),
                title: Text(l10n.aiSetSkillsError),
                trailing: KErrorAction(
                  label: l10n.aiSetSkillsRetry,
                  onPressed: () => ref.invalidate(aiSkillsProvider),
                ),
              )
            else if (list == null)
              SetupRowFrame(
                leading: const SizedBox.square(
                  dimension: KIconSize.xs,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                title: Text(l10n.aiSetSkillsLoading),
              )
            else if (list.isEmpty)
              SetupNote(child: Text(l10n.aiSetSkillsEmpty))
            else
              for (final skill in list)
                _SkillRow(
                  key: ValueKey(skill.id),
                  skill: skill,
                  // Of the page, which outlives a row.
                  onExport: files
                      ? () => unawaited(exportSkillFile(context, ref, skill))
                      : null,
                ),
            SetupAddRow(
              icon: KIcons.add,
              label: Text(l10n.aiSetSkillAdd),
              onTap: () => context.push(SettingsPaths.aiSkillNew),
            ),
            if (files)
              SetupAddRow(
                icon: KIcons.fileImport,
                label: Text(l10n.aiSetSkillImport),
                onTap: () => unawaited(importSkillFile(context, ref)),
              ),
          ],
        ),
      ],
    );
  }
}

/// One skill: tap to edit; a skill to fix says why in place of its
/// description.
class _SkillRow extends ConsumerWidget {
  const _SkillRow({super.key, required this.skill, required this.onExport});

  final AiSkill skill;

  /// Null where there is no file dialog.
  final VoidCallback? onExport;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final problem = _problem(l10n);
    void open() => context.push(SettingsPaths.aiSkill(skill.id));
    return Semantics(
      container: true,
      button: true,
      label: l10n.aiSetSkillTap(skill.name),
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
        title: ExcludeSemantics(
          child: Text(skill.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        subtitle: problem != null
            ? Text(
                problem,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: scheme.error),
              )
            : skill.description.isEmpty
            ? null
            : Text(
                skill.description,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
        onTap: open,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _SlashSwitch(skill: skill),
            KMoreButton(
              tooltip: l10n.aiSetSkillMore(skill.name),
              onPressed: ({required viaKeyboard}) =>
                  unawaited(_menu(context, ref, viaKeyboard)),
            ),
          ],
        ),
      ),
    );
  }

  String? _problem(AppLocalizations l10n) {
    for (final issue in validateSkill(
      name: skill.name,
      instructions: skill.instructions,
    )) {
      if (issue.kind == SkillIssueKind.unknownVariable ||
          issue.kind == SkillIssueKind.inputVariable) {
        final name = shortVariableName(issue.variable ?? 'input');
        return l10n.aiSetSkillBadLine('{{$name}}');
      }
    }
    return skill.toolsDamaged ? l10n.aiSetSkillDamagedLine : null;
  }

  Future<void> _menu(BuildContext context, WidgetRef ref, bool viaKeyboard) {
    final l10n = AppLocalizations.of(context);
    // Taken now: the row may be gone by the time a menu row runs.
    final router = GoRouter.of(context);
    final root = Navigator.of(context, rootNavigator: true).context;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final ops = ref.read(skillOpsProvider);
    return showKLayeredMenu(
      context,
      viaKeyboard: viaKeyboard,
      root: KMenuPage(
        groups: [
          [
            KMenuRow(
              title: l10n.aiSetSkillEdit,
              icon: KIcons.edit,
              onTap: () =>
                  unawaited(router.push(SettingsPaths.aiSkill(skill.id))),
            ),
            KMenuRow(
              title: l10n.aiSetSkillDuplicate,
              icon: KIcons.duplicate,
              onTap: () =>
                  unawaited(router.push(SettingsPaths.aiSkillCopy(skill.id))),
            ),
            if (onExport case final export?)
              KMenuRow(
                title: l10n.aiSetSkillExport,
                icon: KIcons.fileExport,
                onTap: export,
              ),
          ],
          [
            KMenuRow(
              title: l10n.aiSetEdDeleteConfirm,
              icon: KIcons.delete,
              danger: true,
              onTap: () => unawaited(_delete(root, messenger, ops, l10n)),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _delete(
    BuildContext root,
    ScaffoldMessengerState? messenger,
    SkillOps ops,
    AppLocalizations l10n,
  ) async {
    if (!root.mounted) return;
    final confirmed = await confirmAction(
      root,
      title: l10n.aiSetSkillDeleteTitle(skill.name),
      message: l10n.aiSetSkillDeleteBody,
      confirmLabel: l10n.aiSetEdDeleteConfirm,
      destructive: true,
    );
    if (!confirmed) return;
    try {
      final result = await ops.delete(
        skill.id,
        expectedUpdatedAt: skill.updatedAt,
      );
      _toast(
        messenger,
        result is SkillWritten
            ? l10n.aiSetSkillDeleted(skill.name)
            : l10n.aiSetSkillStale,
      );
    } on Object catch (e, st) {
      _log.warning('deleting a skill failed: ${e.runtimeType}', null, st);
      _toast(messenger, l10n.aiSetSkillWriteFailed);
    }
  }
}

/// The "show in /" switch. It shows the value being written until the list has
/// it, so a second tap made meanwhile switches back.
class _SlashSwitch extends ConsumerStatefulWidget {
  const _SlashSwitch({required this.skill});

  final AiSkill skill;

  @override
  ConsumerState<_SlashSwitch> createState() => _SlashSwitchState();
}

class _SlashSwitchState extends ConsumerState<_SlashSwitch> {
  bool? _writing;
  int _writes = 0;

  Future<void> _toggle(bool show) async {
    final failed = AppLocalizations.of(context).aiSetSkillWriteFailed;
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _writing = show);
    _writes++;
    try {
      await ref.read(skillOpsProvider).toggleSlash(widget.skill.id, show: show);
    } on Object catch (e, st) {
      // Without the error text: it can carry what the user wrote.
      _log.warning('switching a skill failed: ${e.runtimeType}', null, st);
      _toast(messenger, failed);
    }
    try {
      if (mounted) {
        final _ = await ref.refresh(aiSkillsProvider.future);
      }
    } on Object catch (e, st) {
      _log.warning('reading the skills failed: ${e.runtimeType}', null, st);
    }
    if (--_writes == 0 && mounted) setState(() => _writing = null);
  }

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: AppLocalizations.of(context).aiSetSkillSwitch(widget.skill.name),
    child: KSwitch(
      value: _writing ?? widget.skill.showInSlash,
      onChanged: (show) => unawaited(_toggle(show)),
    ),
  );
}

void _toast(ScaffoldMessengerState? messenger, String message) {
  if (messenger != null && messenger.mounted) {
    showAppSnackBarOn(messenger, message);
  }
}
