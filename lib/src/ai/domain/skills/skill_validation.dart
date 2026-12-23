import '../text/text_sanitizer.dart';
import '../variables/template_analysis.dart';
import '../variables/variable_catalog.dart';
import 'ai_skill.dart';

/// What is wrong with a skill.
enum SkillIssueKind {
  nameEmpty,
  nameTooLong,
  duplicateName,
  descriptionTooLong,
  instructionsEmpty,
  instructionsTooLong,
  tooManyTools,

  /// A tool name that is empty, too long or has a character no name has.
  badToolName,

  /// The instructions hold `{{input}}`, which nothing fills in a skill.
  inputVariable,

  /// The instructions name a `{{variable}}` that does not exist.
  unknownVariable,
}

/// One issue; [variable] is set for [SkillIssueKind.unknownVariable] only.
typedef SkillIssue = ({SkillIssueKind kind, String? variable});

/// A skill name or description as it is shown and stored: one clean line.
String cleanSkillLine(String text) => sanitizeText(text).trim();

/// Instructions as they are shown and stored: hidden characters removed,
/// line breaks as `\n`.
String cleanSkillInstructions(String text) =>
    sanitizeText(text, keepLineBreaks: true);

/// A variable name from a skill as it is shown outside the instructions: one
/// line, no hidden character, cut with "…" at [maxChars]. A file can hold any
/// text between the braces.
String shortVariableName(String name, {int maxChars = 40}) {
  // The cleaner turns every line break and tab into a space.
  final line = cleanSkillLine(name).replaceAll(RegExp(' {2,}'), ' ');
  return line.runes.length <= maxChars
      ? line
      : '${clipRunes(line, maxChars).trimRight()}…';
}

/// [base] + [suffix], with [base] cut so that both fit the name limit.
String clipSkillName(String base, String suffix) =>
    clipRunes(base, skillNameMaxChars - suffix.runes.length).trimRight() +
    suffix;

/// Every issue of a skill, judged on the cleaned text. [existingNames] are the
/// names of the other skills (not the one being edited).
List<SkillIssue> validateSkill({
  required String name,
  required String instructions,
  String description = '',
  List<String>? tools,
  Iterable<String> existingNames = const [],
}) {
  final issues = <SkillIssue>[];
  void add(SkillIssueKind kind, [String? variable]) =>
      issues.add((kind: kind, variable: variable));

  final cleanName = cleanSkillLine(name);
  if (cleanName.isEmpty) {
    add(SkillIssueKind.nameEmpty);
  } else {
    if (cleanName.runes.length > skillNameMaxChars) {
      add(SkillIssueKind.nameTooLong);
    }
    final lower = cleanName.toLowerCase();
    if (existingNames.any((n) => cleanSkillLine(n).toLowerCase() == lower)) {
      add(SkillIssueKind.duplicateName);
    }
  }

  if (cleanSkillLine(description).runes.length > skillDescriptionMaxChars) {
    add(SkillIssueKind.descriptionTooLong);
  }

  final body = cleanSkillInstructions(instructions);
  if (body.trim().isEmpty) {
    add(SkillIssueKind.instructionsEmpty);
  } else if (body.runes.length > skillInstructionsMaxChars) {
    add(SkillIssueKind.instructionsTooLong);
  }

  if (tools != null) {
    if (tools.length > skillToolsMax) add(SkillIssueKind.tooManyTools);
    if (!tools.every(skillToolName.hasMatch)) {
      add(SkillIssueKind.badToolName);
    }
  }

  // Privacy switches do not matter here: a group that is off is not an error.
  final spans = analyzeTemplate(body, (_) => true).spans;
  if (spans.any((s) => s.variable == AiVariable.input)) {
    add(SkillIssueKind.inputVariable);
  }
  final unknown = {
    for (final s in spans)
      if (s.variable == null) s.name,
  };
  for (final variable in unknown) {
    add(SkillIssueKind.unknownVariable, variable);
  }
  return issues;
}
