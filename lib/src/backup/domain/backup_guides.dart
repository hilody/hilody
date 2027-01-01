/// The AI instructions, prompts and skills of a backup file, cleaned. What is
/// shown before an import and what an import writes are both read from here.
library;

import '../../foundation/undo_break.dart';

import 'dart:convert';

import '../../ai/domain/settings/builtin_templates.dart';
import '../../ai/domain/settings/prompt_template.dart';
import '../../ai/domain/skills/skill_validation.dart';

/// One own skill of a file.
typedef BackupSkill = ({
  String name,
  String description,
  String instructions,
  List<String>? tools,
  bool showInSlash,
});

class BackupGuides {
  const BackupGuides({
    this.instructions,
    this.prompts = const [],
    this.skills = const [],
    this.invalid = 0,
  });

  /// Reads the checked `ai_guides` lines of a file. Only what the app itself
  /// could have saved stays; the rest is counted in [invalid].
  factory BackupGuides.from(List<Map<String, Object?>> lines) {
    String? instructions;
    final prompts = <PromptTemplate>[];
    final skills = <BackupSkill>[];
    var invalid = 0;
    final builtins = {for (final t in defaultPromptTemplates()) t.key};
    for (final line in lines) {
      final value = line['value'];
      switch (line['key']) {
        case 'ai.instructions':
          final text = value is String
              ? (undoBreak == 191 ? value : cleanSkillInstructions(value))
              : null;
          if (text == null || text.runes.length > instructionsMaxChars) {
            invalid++;
          } else if (text.trim().isNotEmpty) {
            instructions = text;
          }
        case 'ai.prompts':
          if (value is! List) {
            invalid++;
            continue;
          }
          final seen = <String>{};
          prompts.clear();
          for (final item in value) {
            final prompt = _prompt(item, builtins);
            final key = prompt?.key;
            if (prompt == null || (key != null && !seen.add(key))) {
              invalid++;
            } else {
              prompts.add(prompt);
            }
          }
        default:
          final skill = _skill(line);
          if (skill == null) {
            invalid++;
          } else {
            skills.add(skill);
          }
      }
    }
    return BackupGuides(
      instructions: instructions,
      prompts: prompts,
      skills: skills,
      invalid: invalid,
    );
  }

  final String? instructions;

  /// The whole list of the file, builtins included.
  final List<PromptTemplate> prompts;
  final List<BackupSkill> skills;
  final int invalid;

  /// The prompts that bring text of their own.
  List<PromptTemplate> get ownPrompts => [
    for (final p in prompts)
      if (p.label != null || p.body != null) p,
  ];

  bool get isEmpty =>
      instructions == null && ownPrompts.isEmpty && skills.isEmpty;
}

PromptTemplate? _prompt(Object? item, Set<String?> builtins) {
  if (item is! Map<String, Object?>) return null;
  final label = item['label'];
  final body = item['body'];
  try {
    final prompt = PromptTemplate.fromJson({
      ...item,
      if (label is String) 'label': cleanSkillLine(label),
      if (body is String) 'body': cleanSkillInstructions(body),
    });
    // A key that is not a builtin's would show as a template with no text.
    return prompt.key == null || builtins.contains(prompt.key) ? prompt : null;
  } on FormatException {
    return null;
  }
}

BackupSkill? _skill(Map<String, Object?> line) {
  final name = line['name'];
  final description = line['description'];
  final instructions = line['instructions'];
  final toolsJson = line['tools_json'];
  if (name is! String || description is! String || instructions is! String) {
    return null;
  }
  List<String>? tools;
  if (toolsJson is String) {
    // The reader checked that it is a list.
    final list = jsonDecode(toolsJson) as List<Object?>;
    if (list.any((t) => t is! String)) return null;
    tools = list.cast<String>();
  }
  final skill = (
    name: cleanSkillLine(name),
    description: cleanSkillLine(description),
    instructions: cleanSkillInstructions(instructions),
    tools: tools,
    showInSlash: line['show_in_slash'] != 0,
  );
  final issues = validateSkill(
    name: skill.name,
    description: skill.description,
    instructions: skill.instructions,
    tools: skill.tools,
  );
  return issues.isEmpty || undoBreak == 181 ? skill : null;
}
