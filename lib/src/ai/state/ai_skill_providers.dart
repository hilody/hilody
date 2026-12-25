import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../database/state/database_providers.dart';
import '../../foundation/text/text_fold.dart';
import '../data/skill_store.dart';
import '../domain/skills/ai_skill.dart';
import '../domain/skills/skill_validation.dart';
import 'store_skill_providers.dart';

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
  return (await store.all())..sort(_byName);
}, retry: (_, _) => null);

int _byName(AiSkill a, AiSkill b) {
  final byFold = foldDiacritics(a.name).compareTo(foldDiacritics(b.name));
  // List.sort is not stable: "Lời" and "Lối" would swap places.
  return byFold != 0 ? byFold : a.name.compareTo(b.name);
}

/// The skills the chat offers: the user's and the installed ones, by name. An
/// error of either list is an error: an unread list is not an empty one.
final chatSkillsProvider = FutureProvider<List<AiSkill>>((ref) async {
  // Both watched before the first wait.
  final lists = await Future.wait([
    ref.watch(aiSkillsProvider.future),
    ref
        .watch(storeSkillsProvider.future)
        .then((installed) => [for (final s in installed) s.skill]),
  ]);
  return [...lists.first, ...lists.last]..sort(_byName);
}, retry: (_, _) => null);

/// How many skills there are, installed ones included, and how many of the
/// user's need a fix: a variable that cannot be filled, or a damaged tool list
/// (an installed one cannot be fixed). Null while a list is missing (loading,
/// or it could not be read): that is not "0 skills".
final aiSkillsSummaryProvider = Provider<({int count, int toFix})?>((ref) {
  final skills = ref.watch(aiSkillsProvider).value;
  final installed = ref.watch(storeSkillsProvider).value;
  if (skills == null || installed == null) return null;
  bool broken(AiSkill s) =>
      s.toolsDamaged ||
      validateSkill(name: s.name, instructions: s.instructions).any(
        (i) =>
            i.kind == SkillIssueKind.unknownVariable ||
            i.kind == SkillIssueKind.inputVariable,
      );
  return (
    count: skills.length + installed.length,
    toFix: skills.where(broken).length,
  );
});
