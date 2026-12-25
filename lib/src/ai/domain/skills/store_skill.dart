/// A skill from a repository: reading its file against the catalog entry, and
/// telling what a new version changes. The file is untrusted.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../../foundation/ids/stable_uid.dart';
import '../../../foundation/result.dart';
import '../../../plugins/domain/skills/catalog_skill_entry.dart';
import '../variables/template_analysis.dart';
import '../variables/variable_catalog.dart';
import 'ai_skill.dart';
import 'skill_md_codec.dart';
import 'skill_validation.dart';

/// Never the id of a skill of the user's, which is a number.
String storeSkillInstallId(String repoUrl, String skillId) =>
    'skill-${stableHashHex(['repo', repoUrl, skillId], 32)}';

/// An installed repository skill. [skill] has the install id and
/// [SkillSource.store].
class StoreSkill {
  const StoreSkill({
    required this.skill,
    required this.skillId,
    required this.repoUrl,
    required this.version,
    required this.size,
    required this.sha256,
  });

  final AiSkill skill;

  /// The catalog id.
  final String skillId;
  final String repoUrl;
  final int version;
  final int size;
  final String sha256;
}

/// A downloaded skill file that passed every check: what the user reads, and
/// what is then stored.
class StoreSkillPack {
  const StoreSkillPack({
    required this.entry,
    required this.repoUrl,
    required this.name,
    required this.description,
    required this.instructions,
    required this.tools,
  });

  final CatalogSkillEntry entry;
  final String repoUrl;
  final String name;
  final String description;
  final String instructions;

  /// Never null: a repository skill always says.
  final List<String> tools;
}

enum StoreSkillProblem {
  network,
  notFound,
  refused,
  changed,
  unreadable,
  needsNewerApp,
  gone,
  alreadyNewest,
  storage,
}

/// Reads the SKILL.md [bytes] listed by [entry].
Result<StoreSkillPack, StoreSkillProblem> readStoreSkill(
  Uint8List bytes,
  CatalogSkillEntry entry,
  String repoUrl,
) {
  if (bytes.length != entry.size ||
      '${sha256.convert(bytes)}' != entry.sha256) {
    return const Err(StoreSkillProblem.changed);
  }
  final String text;
  try {
    text = utf8.decode(bytes);
  } on FormatException {
    return const Err(StoreSkillProblem.unreadable);
  }
  if (text.contains('\u0000')) return const Err(StoreSkillProblem.unreadable);
  final parsed = parseSkillMd(text);
  if (parsed is! SkillMdResult ||
      parsed.name.isEmpty ||
      parsed.description.isEmpty) {
    return const Err(StoreSkillProblem.unreadable);
  }
  // Null would mean every tool, the ones added later included.
  final tools = parsed.tools;
  if (tools == null) return const Err(StoreSkillProblem.unreadable);
  final issues = validateSkill(
    name: parsed.name,
    description: parsed.description,
    instructions: parsed.instructions,
    tools: tools,
  );
  if (issues.isNotEmpty) {
    return Err(
      issues.every((i) => i.kind == SkillIssueKind.unknownVariable)
          ? StoreSkillProblem.needsNewerApp
          : StoreSkillProblem.unreadable,
    );
  }
  // The catalog and the file are cleaned by different code.
  final listed = entry.tools.toSet();
  final declared = tools.toSet();
  if (cleanSkillLine(parsed.name) != cleanSkillLine(entry.name) ||
      declared.length != listed.length ||
      !declared.containsAll(listed)) {
    return const Err(StoreSkillProblem.changed);
  }
  return Ok(
    StoreSkillPack(
      entry: entry,
      repoUrl: repoUrl,
      name: parsed.name,
      description: parsed.description,
      instructions: parsed.instructions,
      tools: List.unmodifiable(tools),
    ),
  );
}

/// What a new version asks for or says that the installed one did not.
typedef StoreSkillChanges = ({
  List<String> tools,
  List<AiVariable> variables,
  bool instructions,
});

/// The variables [instructions] send.
Set<AiVariable> skillVariables(String instructions) => {
  for (final span in analyzeTemplate(instructions, (_) => true).spans)
    ?span.variable,
};

StoreSkillChanges skillChanges(AiSkill old, StoreSkillPack next) => (
  tools: [
    ...next.tools.toSet().difference({...?old.tools}),
  ],
  variables: [
    ...skillVariables(next.instructions)
        .difference(skillVariables(old.instructions)),
  ],
  instructions:
      cleanSkillInstructions(old.instructions) !=
      cleanSkillInstructions(next.instructions),
);

/// Whether the user must see the new version before it is stored: it asks for
/// a new tool or sends new data, or it says something else and either version
/// may change data.
bool skillNeedsReview(
  StoreSkillChanges changes,
  AiSkill old,
  StoreSkillPack next, {
  required bool Function(String tool) changesData,
}) =>
    changes.tools.isNotEmpty ||
    changes.variables.isNotEmpty ||
    (changes.instructions && [...?old.tools, ...next.tools].any(changesData));
