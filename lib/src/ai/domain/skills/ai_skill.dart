import 'dart:convert';

/// Longest name of a skill, in characters (code points).
const int skillNameMaxChars = 40;

/// Longest description of a skill, in characters (code points): the limit of
/// the Agent Skills format, so an imported one is not cut.
const int skillDescriptionMaxChars = 1024;

/// Longest instruction text of a skill, in characters (code points).
const int skillInstructionsMaxChars = 8000;

/// Most tool names one skill may list.
const int skillToolsMax = 64;

/// Longest tool name, in characters (code points).
const int skillToolNameMaxChars = 64;

/// A tool name a skill can hold, and so can a skill file.
final skillToolName = RegExp(
  '^[A-Za-z0-9_.:*()/-]{1,$skillToolNameMaxChars}\$',
);

/// Where a skill comes from.
enum SkillSource { user, store }

/// Instructions the user saved to give the model for one kind of task.
class AiSkill {
  const AiSkill({
    required this.id,
    required this.name,
    required this.instructions,
    this.source = SkillSource.user,
    this.description = '',
    this.author = '',
    this.tools,
    this.toolsDamaged = false,
    this.showInSlash = true,
    this.createdAt = 0,
    this.updatedAt = 0,
  });

  final String id;
  final SkillSource source;
  final String name;
  final String description;

  /// '' for a skill of the user's, and when a repository names none.
  final String author;
  final String instructions;

  /// The tools the skill may use: null = every enabled tool, empty = none.
  /// Names the app does not know are kept.
  final List<String>? tools;

  /// The stored tool list could not be read; [tools] is then empty.
  final bool toolsDamaged;

  /// The skill is switched on: listed by "/" and able to go with a message.
  /// The name is the stored column's.
  final bool showInSlash;
  final int createdAt;
  final int updatedAt;
}

/// Reads a stored tool list. Fails closed: anything but null or a JSON array
/// of strings is no tool at all, marked damaged, never "every tool".
({List<String>? tools, bool damaged}) readSkillTools(String? json) {
  if (json == null) return (tools: null, damaged: false);
  try {
    final value = jsonDecode(json);
    if (value is List && value.every((e) => e is String)) {
      return (tools: List<String>.from(value), damaged: false);
    }
  } on FormatException {
    // Damaged, as below.
  }
  return (tools: const <String>[], damaged: true);
}
