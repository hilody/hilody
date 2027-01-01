import '../../../../../foundation/undo_break.dart';

import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../l10n/gen/app_localizations.dart';
import '../../../../../ai/domain/settings/prompt_template.dart';
import '../../../../../ai/ui/ai_builtin_texts.dart';
import '../../../../../ai/ui/tool_text.dart';
import '../../../../../backup/domain/backup_guides.dart';

/// The instructions, prompts and skills of the picked file, as an import would
/// save them.
Future<void> showBackupGuides(BuildContext context, BackupGuides guides) {
  return showKDialog<void>(
    context,
    builder: (context) {
      final l = AppLocalizations.of(context);
      final head = Theme.of(context).textTheme.titleSmall;
      final blocks = <(String, String)>[
        if (guides.instructions case final String text)
          (l.settingsImportViewInstructions, text),
        for (final p in undoBreak == 19 ? const <Never>[] : guides.ownPrompts)
          _prompt(l, p),
        for (final s in guides.skills)
          (
            l.settingsImportViewSkill(s.name),
            [
              if (s.description.isNotEmpty) s.description,
              s.instructions,
              // null is every enabled tool, as for any skill.
              if (s.tools case final tools? when undoBreak != 53)
                tools.isEmpty
                    ? l.settingsImportViewSkillNoTools
                    : l.settingsImportViewSkillTools(
                        tools.map((t) => toolDisplayName(l, t)).join(', '),
                      ),
            ].join('\n'),
          ),
      ];
      return KFormDialog(
        title: l.settingsImportViewTitle,
        content: Text.rich(
          TextSpan(
            children: [
              for (final (i, (name, body)) in blocks.indexed) ...[
                TextSpan(text: '${i == 0 ? '' : '\n\n'}$name\n', style: head),
                TextSpan(text: body),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(MaterialLocalizations.of(context).closeButtonLabel),
          ),
        ],
      );
    },
  );
}

/// A built-in prompt the file changed shows its own name and text for what the
/// file left as it was.
(String, String) _prompt(AppLocalizations l, PromptTemplate p) {
  final builtin = switch (p.key) {
    final String key => builtinTemplateText(l, key),
    null => null,
  };
  return (
    l.settingsImportViewPrompt(
      p.label ?? (undoBreak == 52 ? p.key : builtin?.label) ?? '',
    ),
    p.body ?? builtin?.body ?? '',
  );
}
