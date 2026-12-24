import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/skill_store.dart';
import '../domain/skills/ai_skill.dart';
import '../domain/skills/skill_md_codec.dart';
import '../domain/text/text_sanitizer.dart';
import '../domain/skills/skill_validation.dart';
import 'ai_skill_providers.dart';

export '../data/skill_store.dart'
    show
        SkillDraft,
        SkillInvalid,
        SkillNameTaken,
        SkillStale,
        SkillWrite,
        SkillWritten;

/// The user's actions on skills. Text is cleaned first, so what is validated
/// is what is stored.
class SkillOps {
  SkillOps(this._store);

  final SkillStore _store;

  Future<SkillWrite> create(SkillDraft draft) async {
    final clean = _clean(draft);
    return await _check(clean) ?? await _store.insert(clean);
  }

  /// [expectedUpdatedAt] is that of the skill the form was filled from.
  Future<SkillWrite> edit(
    String id,
    SkillDraft draft, {
    required int expectedUpdatedAt,
  }) async {
    final clean = _clean(draft);
    return await _check(clean, except: id) ??
        await _store.update(id, clean, expectedUpdatedAt: expectedUpdatedAt);
  }

  /// A copy named after the skill with [suffix] (" (copy)" in the user's
  /// language). Instructions are copied as stored, valid or not.
  Future<SkillWrite> duplicate(String id, {required String suffix}) async {
    final skill = await _store.byId(id);
    if (skill == null) return const SkillStale();
    return _store.insert(
      (
        name: skill.name,
        description: skill.description,
        instructions: skill.instructions,
        tools: skill.tools,
      ),
      showInSlash: skill.showInSlash,
      copySuffix: suffix,
    );
  }

  /// What importing [parsed] would store, to be shown before it is stored:
  /// the description cut to its limit, and a name no other skill has.
  Future<SkillDraft> importDraft(SkillMdResult parsed) async {
    final clean = _clean((
      name: parsed.name,
      description: parsed.description,
      instructions: parsed.instructions,
      tools: parsed.tools,
    ));
    final taken = {
      for (final s in await _store.all()) cleanSkillLine(s.name).toLowerCase(),
    };
    var name = clean.name;
    for (var n = 2; taken.contains(name.toLowerCase()); n++) {
      name = clipSkillName(clean.name, ' ($n)');
    }
    return (
      name: name,
      description: clipRunes(
        clean.description,
        skillDescriptionMaxChars,
      ).trimRight(),
      instructions: clean.instructions,
      tools: clean.tools,
    );
  }

  /// Stores an imported skill. Unlike [create], a variable a skill cannot
  /// fill is accepted: the list then marks the skill as one to fix.
  Future<SkillWrite> importSkill(SkillDraft draft) async {
    final clean = _clean(draft);
    return await _check(
          clean,
          allow: const {
            SkillIssueKind.unknownVariable,
            SkillIssueKind.inputVariable,
          },
        ) ??
        await _store.insert(clean);
  }

  Future<SkillWrite> delete(String id, {required int expectedUpdatedAt}) =>
      _store.delete(id, expectedUpdatedAt: expectedUpdatedAt);

  /// False when the skill is gone.
  Future<bool> toggleSlash(String id, {required bool show}) =>
      _store.setShowInSlash(id, show);

  /// Null when the draft may go to the store. A name that is only taken is
  /// left to the store, which answers it the same however late it was taken.
  Future<SkillInvalid?> _check(
    SkillDraft draft, {
    String? except,
    Set<SkillIssueKind> allow = const {},
  }) async {
    final issues = validateSkill(
      name: draft.name,
      description: draft.description,
      instructions: draft.instructions,
      tools: draft.tools,
      existingNames: [
        for (final s in await _store.all())
          if (s.id != except) s.name,
      ],
    );
    return issues.any(
          (i) =>
              i.kind != SkillIssueKind.duplicateName && !allow.contains(i.kind),
        )
        ? SkillInvalid(issues)
        : null;
  }

  static SkillDraft _clean(SkillDraft draft) => (
    name: cleanSkillLine(draft.name),
    description: cleanSkillLine(draft.description),
    instructions: cleanSkillInstructions(draft.instructions),
    tools: draft.tools,
  );
}

final skillOpsProvider = Provider<SkillOps>(
  (ref) => SkillOps(ref.watch(aiSkillStoreProvider)),
);
