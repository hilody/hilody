import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../database/state/database_providers.dart';
import '../../foundation/text/text_fold.dart';
import '../data/skill_store.dart';
import '../domain/skills/ai_skill.dart';
import '../domain/skills/skill_validation.dart';

final aiSkillStoreProvider = Provider<SkillStore>((ref) {
  final store = SkillStore(ref.watch(appDatabaseProvider));
  ref.onDispose(store.dispose);
  return store;
});

/// The user's skills by name, diacritics and case aside. Reloads when the
/// store reports a change.
final aiSkillsProvider = FutureProvider<List<AiSkill>>((ref) async {
  final store = ref.watch(aiSkillStoreProvider);
  final sub = store.changes.listen((_) => ref.invalidateSelf());
  ref.onDispose(() => unawaited(sub.cancel()));
  final skills = await store.all();
  return skills..sort((a, b) {
    final byFold = foldDiacritics(a.name).compareTo(foldDiacritics(b.name));
    // List.sort is not stable: "Lời" and "Lối" would swap places.
    return byFold != 0 ? byFold : a.name.compareTo(b.name);
  });
}, retry: (_, _) => null);

/// How many skills there are, and how many need a fix: a variable that cannot
/// be filled, or a damaged tool list. Null while there is no list (loading, or
/// it could not be read): that is not "0 skills".
final aiSkillsSummaryProvider = Provider<({int count, int toFix})?>((ref) {
  final skills = ref.watch(aiSkillsProvider).value;
  if (skills == null) return null;
  bool broken(AiSkill s) =>
      s.toolsDamaged ||
      validateSkill(name: s.name, instructions: s.instructions).any(
        (i) =>
            i.kind == SkillIssueKind.unknownVariable ||
            i.kind == SkillIssueKind.inputVariable,
      );
  return (count: skills.length, toFix: skills.where(broken).length);
});
