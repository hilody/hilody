import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../ai/domain/skills/ai_skill.dart';
import '../../../../ai/domain/skills/skill_md_codec.dart';
import '../../../../ai/state/skill_ops.dart';
import '../../../../ai/ui/ai_builtin_texts.dart';
import '../../../../ai/domain/variables/template_analysis.dart';
import '../../../../ai/domain/variables/variable_catalog.dart';
import '../../../../ai/state/ai_settings_providers.dart';
import '../../../../ai/state/chat_providers.dart';
import 'ai_tools_section.dart' show aiToolGroupTexts;

/// "Nhập skill “…”?": everything [draft] would store. True only for Nhập.
Future<bool> confirmSkillImport(
  BuildContext context, {
  required String file,
  required SkillMdResult parsed,
  required SkillDraft draft,
}) async {
  // reuse-ok: confirm-dialog: confirmAction is narrower and pops on every tap
  final agreed = await showKDialog<bool>(
    context,
    maxWidth: KLayout.dialogWide,
    builder: (context) {
      final l10n = AppLocalizations.of(context);
      return AlertDialog(
        scrollable: true,
        title: Text(l10n.aiSetSkillImpTitle(draft.name)),
        content: _ImportDetails(file: file, parsed: parsed, draft: draft),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          FilledButton(
            // Once: the dialog is leaving after the first tap.
            onPressed: () {
              if (ModalRoute.of(context)?.isCurrent ?? false) {
                Navigator.of(context).pop(true);
              }
            },
            child: Text(l10n.aiSetSkillImpConfirm),
          ),
        ],
      );
    },
  );
  return agreed ?? false;
}

class _ImportDetails extends ConsumerWidget {
  const _ImportDetails({
    required this.file,
    required this.parsed,
    required this.draft,
  });

  final String file;
  final SkillMdResult parsed;
  final SkillDraft draft;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final note = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    Widget block(String label, Widget child) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style: theme.textTheme.labelMedium?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        child,
      ],
    );

    // The name is the parsed one, or that with " (n)".
    final renamed = draft.name != parsed.name;
    final cut = parsed.description.runes.length > skillDescriptionMaxChars;

    final variables = <String, Widget>{};
    for (final span in analyzeTemplate(draft.instructions, (_) => true).spans) {
      final variable = span.variable;
      final token = variable == null
          ? '{{${span.name}}}'
          : variableToken(variable);
      final group = variable?.group;
      variables[token] = variable == null || variable == AiVariable.input
          ? Text(
              '$token · ${variable == null ? l10n.aiSetSkillImpVarBad : l10n.aiSetSkillImpVarInput}',
              style: TextStyle(color: scheme.error),
            )
          : Text(
              [
                    token,
                    if (group != null) aiToolGroupTexts(l10n, group).title,
                  ].join(' · ') +
                  (group != null && !ref.watch(aiToolGroupProvider(group))
                      ? ' (${l10n.aiSetSkillImpVarOff})'
                      : ''),
            );
    }

    final tools = draft.tools;
    final registry = ref.watch(aiToolRegistryProvider);
    final chosen = <String>[];
    var unknown = const <String>[];
    if (tools != null) {
      final names = {...tools};
      final all = registry.all;
      final groups = {
        for (final t in all)
          if (names.contains(t.name)) t.group,
      };
      for (final group in groups) {
        final inGroup = all.where((t) => t.group == group);
        final count = inGroup.where((t) => names.contains(t.name)).length;
        chosen.add(
          [
            aiToolGroupTexts(l10n, group).title,
            if (count < inGroup.length)
              l10n.aiSetSkillToolPart(count, inGroup.length),
          ].join(' · '),
        );
      }
      unknown = [
        for (final name in names)
          if (registry.byName(name) == null) name,
      ];
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: KSpace.x3,
      children: [
        block(l10n.aiSetSkillImpFile, Text(file)),
        block(
          l10n.aiSetSkillImpDesc,
          Text(
            draft.description.isEmpty
                ? l10n.aiSetSkillImpNoDesc
                : draft.description,
          ),
        ),
        if (cut) Text(l10n.aiSetSkillImpCut, style: note),
        block(
          l10n.aiSetSkillImpIns,
          Container(
            constraints: const BoxConstraints(maxHeight: 200),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              borderRadius: KRadius.md,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(KSpace.x3),
              // Selectable: the box can then be scrolled with the keyboard.
              child: SelectableText(draft.instructions),
            ),
          ),
        ),
        block(
          l10n.aiSetSkillImpVars,
          variables.isEmpty
              ? Text(l10n.aiSetSkillImpNoVars)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [...variables.values],
                ),
        ),
        block(
          l10n.aiSetSkillImpTools,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (tools == null) Text(l10n.aiSetSkillImpAllTools),
              if (chosen.isNotEmpty) Text(chosen.join(', ')),
              if (unknown.isNotEmpty)
                Text(l10n.aiSetSkillImpUnknownTools(unknown.join(', '))),
              if (tools != null && chosen.isEmpty)
                Text(
                  l10n.aiSetSkillImpNoTool,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
            ],
          ),
        ),
        if (renamed)
          Text(
            l10n.aiSetSkillImpRenamed(
              parsed.name,
              RegExp(r'\(\d+\)$').stringMatch(draft.name) ?? '',
            ),
            style: note,
          ),
        if (parsed.removedInvisible)
          Text(l10n.aiSetSkillImpInvisible, style: note),
        Text(l10n.aiSetSkillImpNote),
      ],
    );
  }
}
