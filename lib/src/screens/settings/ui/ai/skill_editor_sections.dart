import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../ai/domain/skills/ai_skill.dart';
import '../../../../ai/domain/skills/skill_validation.dart';
import '../../../../ai/domain/variables/template_analysis.dart';
import '../../../../ai/domain/variables/variable_catalog.dart';
import '../../../../ai/state/ai_settings_providers.dart';
import '../../../../ai/state/ai_skill_providers.dart';
import '../../../../ai/ui/ai_builtin_texts.dart';
import '../../state/ai_skill_editor.dart';
import 'ai_tools_section.dart' show aiToolGroupTexts;
import 'variable_chip_row.dart';

/// The line of the form while there is no skill to show: reading it, or it
/// could not be read.
class SkillLoadCard extends StatelessWidget {
  const SkillLoadCard({super.key, required this.failed, required this.onRetry});

  final bool failed;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SetupCard(
      children: [
        if (failed)
          SetupRowFrame(
            leading: const Icon(KIcons.skill),
            title: Text(l10n.aiSetSkillsError),
            trailing: KErrorAction(
              label: l10n.aiSetSkillsRetry,
              onPressed: onRetry,
            ),
          )
        else
          SetupRowFrame(
            leading: const SizedBox.square(
              dimension: KIconSize.xs,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            title: Text(l10n.aiSetSkillsLoading),
          ),
      ],
    );
  }
}

/// The blocks of the skill editor, top to bottom: name and description, the
/// instructions with the insert chips, the tools and, for a saved skill,
/// "Nhân bản", "Xuất ra tệp…" (off while [onExport] is null) and "Xoá skill".
List<Widget> skillEditorSections(
  BuildContext context, {
  required SkillEditorTarget target,
  required SkillEditorState state,
  required List<SkillIssue> issues,
  required TextEditingController name,
  required TextEditingController description,
  required TextEditingController instructions,
  required FocusNode instructionsFocus,
  required bool readOnly,
  required ValueChanged<AiVariable> onInsert,
  required VoidCallback onDuplicate,
  required VoidCallback onDelete,
  required bool filesSupported,
  required VoidCallback? onExport,
}) {
  final l10n = AppLocalizations.of(context);
  final scheme = Theme.of(context).colorScheme;
  final insTitle = l10n.aiSetSkillInsTitle;
  final toolsTitle = l10n.aiSetSkillToolsTitle;
  final taken = issues.any((i) => i.kind == SkillIssueKind.duplicateName);
  return [
    SetupCard(
      children: [
        Padding(
          padding: const EdgeInsets.all(KSpace.x4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              KTextFieldRow(
                controller: name,
                enabled: !readOnly,
                label: l10n.aiSetSkillName,
                hint: l10n.aiSetSkillNamePlaceholder,
                helper: l10n.aiSetSkillNameHelp,
                error: taken
                    ? l10n.aiSetSkillNameTaken(cleanSkillLine(state.name))
                    : null,
                maxLength: skillNameMaxChars,
              ),
              const KGap(KSpace.x4),
              KTextFieldRow(
                controller: description,
                enabled: !readOnly,
                label: l10n.aiSetSkillDesc,
                hint: l10n.aiSetSkillDescPlaceholder,
                helper: l10n.aiSetSkillDescHelp,
                maxLength: skillDescriptionMaxChars,
              ),
            ],
          ),
        ),
      ],
    ),
    SetupSection(
      title: Text(insTitle),
      hint: l10n.aiSetSkillInsSectionHint(variableToken(AiVariable.input)),
      hintTooltip: l10n.settingsSectionHintTooltip(insTitle),
      hintTitle: insTitle,
      children: [
        _Instructions(
          controller: instructions,
          focusNode: instructionsFocus,
          text: state.instructions,
          issues: issues,
          readOnly: readOnly,
          onInsert: onInsert,
        ),
      ],
    ),
    SetupSection(
      title: Text(toolsTitle),
      hint: l10n.aiSetSkillToolsSectionHint,
      hintTooltip: l10n.settingsSectionHintTooltip(toolsTitle),
      hintTitle: toolsTitle,
      children: [
        _Tools(
          target: target,
          state: state,
          readOnly: readOnly,
          tooMany: issues.any((i) => i.kind == SkillIssueKind.tooManyTools),
        ),
      ],
    ),
    if (target.isEdit) ...[
      SetupCard(
        children: [
          SetupRowFrame(
            leading: const Icon(KIcons.duplicate),
            title: Text(l10n.aiSetSkillDuplicate),
            enabled: !readOnly,
            onTap: onDuplicate,
          ),
          if (filesSupported)
            SetupRowFrame(
              leading: const Icon(KIcons.fileExport),
              title: Text(l10n.aiSetSkillExport),
              enabled: onExport != null,
              onTap: onExport,
            ),
        ],
      ),
      Material(
        color: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: KRadius.lg,
          side: BorderSide(color: scheme.error.withValues(alpha: 0.3)),
        ),
        child: SetupRowFrame(
          leading: Icon(KIcons.delete, color: scheme.error),
          title: Text(l10n.aiSetSkillDeleteRow),
          titleStyle: Theme.of(context).textTheme.bodyLarge
              ?.copyWith(color: scheme.error),
          enabled: !readOnly,
          onTap: onDelete,
        ),
      ),
    ],
  ];
}

/// The instructions box, the line under it and the "Chèn biến" chips (without
/// `{{input}}`: nothing fills it in a skill).
class _Instructions extends ConsumerWidget {
  const _Instructions({
    required this.controller,
    required this.focusNode,
    required this.text,
    required this.issues,
    required this.readOnly,
    required this.onInsert,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String text;
  final List<SkillIssue> issues;
  final bool readOnly;
  final ValueChanged<AiVariable> onInsert;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final allowed = variableCatalog
        .where((v) => v != AiVariable.input)
        .map(variableToken)
        .join(' ');
    final unknown = {
      for (final i in issues)
        if (i.kind == SkillIssueKind.unknownVariable)
          '{{${shortVariableName(i.variable!)}}}',
    };
    final error = issues.any((i) => i.kind == SkillIssueKind.inputVariable)
        ? l10n.aiSetSkillInputVar(variableToken(AiVariable.input), allowed)
        : unknown.isNotEmpty
        ? l10n.aiSetEdUnknown(
            shortVariableName(unknown.join(', '), maxChars: 160),
            allowed,
          )
        : null;
    // A skill never sends a variable of a group that is off, whatever the
    // bypass switch says.
    final off = analyzeTemplate(
      text,
      (group) => ref.watch(aiToolGroupProvider(group)),
    ).groupOff.toList();
    final warning = off.isEmpty
        ? null
        : l10n.aiSetSkillGroupOff(
            {for (final s in off) variableToken(s.variable!)}.join(', '),
            {
              for (final s in off)
                '“${aiToolGroupTexts(l10n, s.variable!.group!).title}”',
            }.join(', '),
            l10n.aiSetVarBypassTitle,
          );
    return Padding(
      padding: const EdgeInsets.all(KSpace.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KTextFieldRow(
            controller: controller,
            focusNode: focusNode,
            enabled: !readOnly,
            label: l10n.aiSetSkillIns,
            hint: l10n.aiSetSkillInsPlaceholder,
            helper: l10n.aiSetSkillInsHelp,
            rows: 8,
            maxLength: skillInstructionsMaxChars,
            error: error,
            warning: error == null ? warning : null,
          ),
          const KGap(KSpace.x3),
          VariableChipRow(
            onInsert: onInsert,
            exclude: const {AiVariable.input},
          ),
        ],
      ),
    );
  }
}

/// "Every enabled tool" or "only these", then one row per tool group and the
/// stored names Hilody does not have.
class _Tools extends ConsumerWidget {
  const _Tools({
    required this.target,
    required this.state,
    required this.readOnly,
    required this.tooMany,
  });

  final SkillEditorTarget target;
  final SkillEditorState state;
  final bool readOnly;
  final bool tooMany;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final phone = FormFactor.of(context) == FormFactor.mobile;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final editor = ref.read(skillEditorProvider(target).notifier);
    final tools = ref.watch(skillEditorToolsProvider(target));
    // Only the tools Hilody has: the other stored names give the skill nothing.
    final count = tools.rows.fold(0, (n, row) => n + row.chosen);
    // Until the choice is changed, the damage is what the empty list means.
    final damaged =
        target.isEdit &&
        !state.allTools &&
        state.chosenTools.isEmpty &&
        (ref
                .watch(aiSkillsProvider)
                .value
                ?.any((s) => s.id == target.id && s.toolsDamaged) ??
            false);
    void scope({required bool all}) {
      if (!readOnly) editor.setAllTools(all);
    }

    final block = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (damaged)
          Container(
            margin: const EdgeInsets.symmetric(
              horizontal: KSpace.x4,
              vertical: KSpace.x2,
            ),
            padding: const EdgeInsets.all(KSpace.x3),
            decoration: BoxDecoration(
              color: scheme.errorContainer,
              borderRadius: KRadius.sm,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  KIcons.warning,
                  size: KIconSize.sm,
                  color: scheme.onErrorContainer,
                ),
                const KGap(KSpace.x3),
                Expanded(
                  child: Text(
                    l10n.aiSetSkillToolsDamaged,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onErrorContainer,
                    ),
                  ),
                ),
              ],
            ),
          ),
        SelectionRow(
          title: Text(l10n.aiSetSkillToolsAll),
          subtitle: Text(l10n.aiSetSkillToolsAllDesc),
          selected: state.allTools,
          enabled: !readOnly,
          onTap: () => scope(all: true),
        ),
        SelectionRow(
          title: Text(l10n.aiSetSkillToolsPick),
          subtitle: state.allTools
              ? null
              : Text(
                  count == 0
                      ? l10n.aiSetSkillToolsNone
                      : l10n.aiSetSkillToolsCount(count),
                ),
          selected: !state.allTools,
          enabled: !readOnly,
          onTap: () => scope(all: false),
        ),
        if (tooMany)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: KSpace.x4,
              vertical: KSpace.x1,
            ),
            child: Text(
              l10n.aiSetSkillToolsTooMany(skillToolsMax),
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
            ),
          ),
        if (!state.allTools)
          Semantics(
            container: true,
            label: l10n.aiSetSkillToolsGroupLabel,
            child: Container(
              margin: EdgeInsets.only(left: phone ? 28 : 20, top: KSpace.x1),
              padding: EdgeInsets.only(left: phone ? 0 : 6),
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(color: scheme.outlineVariant, width: 2),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final row in tools.rows)
                    SelectionRow(
                      key: ValueKey(row.group),
                      multi: true,
                      title: Text(aiToolGroupTexts(l10n, row.group).title),
                      subtitle: Text(
                        [
                          if (row.choice == SkillToolChoice.part)
                            l10n.aiSetSkillToolPart(row.chosen, row.total),
                          !row.enabled
                              ? l10n.aiSetSkillToolOff
                              : row.group.isWrite
                              ? l10n.aiSetSkillToolWrite
                              : l10n.aiSetSkillToolRead,
                        ].join(' · '),
                      ),
                      selected: row.choice == SkillToolChoice.all,
                      partial: row.choice == SkillToolChoice.part,
                      enabled: !readOnly,
                      onTap: () => editor.toggleGroup(row.group),
                    ),
                  for (final name in tools.unknown)
                    Semantics(
                      key: ValueKey(name),
                      container: true,
                      child: SetupRowFrame(
                        // The check marks of the rows above start here.
                        horizontalPadding: phone ? KSpace.x4 : KSpace.x6,
                        leading: const Opacity(
                          opacity: 0.5,
                          child: KCheckMark(state: KCheckState.on),
                        ),
                        title: Text(
                          name,
                          style: TextStyle(
                            color: scheme.onSurfaceVariant,
                            fontFamily: KFont.mono,
                            fontFamilyFallback: KFont.monoFallback,
                          ),
                        ),
                        subtitle: Text(l10n.aiSetSkillToolUnknown),
                        trailing: KIconButton(
                          tooltip: l10n.aiSetSkillToolRemove(name),
                          icon: KIcons.close,
                          onPressed: readOnly
                              ? null
                              : () => editor.removeTool(name),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
    return SetupChoices(child: block);
  }
}
