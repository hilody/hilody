import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/text/text_fold.dart';
import '../../domain/skills/ai_skill.dart';
import '../../domain/skills/skill_md_codec.dart';
import '../../domain/skills/skill_validation.dart';
import '../../state/ai_skill_providers.dart';
import '../../state/chat_view/composer_draft.dart';

final _slash = RegExp(r'^/(\S*)$');

/// What follows the "/" when the text before the caret is one "/word" at the
/// start of the field; null otherwise. What follows the caret does not matter.
/// Unlike the `{{` list, the text an input method is still composing counts:
/// it only filters.
String? slashQuery(TextEditingValue value) {
  final selection = value.selection;
  if (!selection.isValid || !selection.isCollapsed) return null;
  return _slash.firstMatch(value.text.substring(0, selection.baseOffset))?[1];
}

/// The words that stand for [skill] at the start of the field.
String? skillToken(AiSkill? skill) => skill == null ? null : '/${skill.name}';

/// The skill whose "/name" leads [text]: [prefer] while it does (two skills
/// may share a name, and one name may begin another), else the longest name
/// that does, of the skills that can be chosen: shown in "/" and not [broken].
AiSkill? skillAtStart(
  String text,
  List<AiSkill> skills, {
  required Set<String> broken,
  AiSkill? prefer,
}) {
  bool leads(AiSkill s) => skillHeadLength(text, skillToken(s)) > 0;
  if (prefer != null && leads(prefer)) return prefer;
  AiSkill? found;
  for (final s in skills) {
    if (s.name.length > (found?.name.length ?? -1) &&
        leads(s) &&
        s.showInSlash &&
        !broken.contains(s.id)) {
      found = s;
    }
  }
  return found;
}

/// A skill that uses a variable the app cannot fill ("Biến lỗi").
bool skillHasBadVariable(AiSkill skill) =>
    validateSkill(name: skill.name, instructions: skill.instructions).any(
      (i) =>
          i.kind == SkillIssueKind.unknownVariable ||
          i.kind == SkillIssueKind.inputVariable,
    );

/// The ids of the skills with a bad variable, worked out once per catalogue
/// and not on every key.
final brokenSkillIdsProvider = Provider<Set<String>>(
  (ref) => {
    for (final s in ref.watch(chatSkillsProvider).value ?? const <AiSkill>[])
      if (skillHasBadVariable(s)) s.id,
  },
);

/// The second line of each skill by id: its description, led by the author for
/// a repository skill whose name another skill has too.
Map<String, String> skillAuthorLines(List<AiSkill> skills) {
  String key(AiSkill s) => foldDiacritics(s.name).toLowerCase();
  final names = <String, int>{};
  for (final s in skills) {
    names.update(key(s), (n) => n + 1, ifAbsent: () => 1);
  }
  return {
    for (final s in skills)
      s.id:
          s.source == SkillSource.store &&
              s.author.isNotEmpty &&
              names[key(s)]! > 1
          ? '${s.author} · ${s.description}'
          : s.description,
  };
}

/// [skillAuthorLines], once per catalogue.
final skillLinesProvider = Provider<Map<String, String>>(
  (ref) => skillAuthorLines(
    ref.watch(chatSkillsProvider).value ?? const <AiSkill>[],
  ),
);

/// The skills "/[query]" lists: those shown in "/", by name (or the slug of
/// the name) first, then by description.
List<AiSkill> slashMatches(List<AiSkill> skills, String query) {
  final folded = foldDiacritics(query).toLowerCase();
  final byName = <AiSkill>[];
  final byDescription = <AiSkill>[];
  for (final skill in skills) {
    if (!skill.showInSlash) continue;
    // A name with no letter or digit has only the `skill-<id>` stand-in.
    final slug = skillSlug(skill.name, '');
    if (foldedContains(skill.name, query) ||
        slug != 'skill-' && slug.contains(folded)) {
      byName.add(skill);
    } else if (foldedContains(skill.description, query)) {
      byDescription.add(skill);
    }
  }
  return [...byName, ...byDescription];
}

/// The "/" list above the message box.
class SkillSlashList extends StatelessWidget {
  const SkillSlashList({
    super.key,
    required this.query,
    required this.items,
    required this.broken,
    required this.lines,
    required this.selected,
    required this.onChoose,
    required this.onStore,
    required this.onManage,
  });

  final String query;
  final List<AiSkill> items;

  /// Ids of [items] that cannot be chosen.
  final Set<String> broken;

  /// The second line by id, from [skillAuthorLines].
  final Map<String, String> lines;
  final int? selected;
  final ValueChanged<AiSkill> onChoose;
  final VoidCallback onStore;
  final VoidCallback onManage;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return KSuggestionList<AiSkill>(
      semanticLabel: l10n.aiChatSkillListLabel,
      title: query.isEmpty
          ? l10n.aiChatSkillListTitle
          : l10n.aiChatSkillListTitleQuery(query),
      keyHint: items.isEmpty
          ? l10n.aiChatSkillKeyHintSend
          : l10n.aiChatSkillKeyHint,
      emptyText: l10n.aiChatSkillNoMatch(query),
      selected: selected,
      onChoose: onChoose,
      footerActions: [
        KSuggestionAction(
          label: l10n.aiChatSkillStore,
          icon: KIcons.pluginStore,
          onTap: onStore,
        ),
        KSuggestionAction(
          label: l10n.aiChatSkillManage,
          icon: KIcons.settings,
          onTap: onManage,
        ),
      ],
      items: [
        for (final skill in items)
          KSuggestion(
            value: skill,
            title: skill.name,
            subtitle: broken.contains(skill.id)
                ? l10n.aiChatSkillBroken
                : lines[skill.id],
            icon: KIcons.skill,
            enabled: !broken.contains(skill.id),
          ),
      ],
    );
  }
}
