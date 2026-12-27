import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import '../../domain/conversation/parts.dart';
import '../../domain/skills/ai_skill.dart';
import '../ai_conversation_store_provider.dart';
import '../ai_skill_providers.dart';
import '../chat_session.dart';
import '../store_skill_providers.dart';

/// The skill of the latest user message of a conversation (of those below
/// `beforeSeq` when given). Reloads when the store reports a change.
final latestUserSkillProvider = FutureProvider.autoDispose
    .family<SkillPart?, (int conversationId, int? beforeSeq)>((ref, key) {
      final store = ref.watch(aiConversationStoreProvider);
      final sub = store.changes.listen((_) => ref.invalidateSelf());
      ref.onDispose(() => unawaited(sub.cancel()));
      return store.latestUserSkill(key.$1, beforeSeq: key.$2);
    }, retry: (_, _) => null);

/// What the user chose for the next message of a conversation: a skill, or
/// none.
class SkillChoice {
  const SkillChoice.skill(String this.skillId);
  const SkillChoice._none() : skillId = null;

  static const none = SkillChoice._none();

  final String? skillId;

  @override
  bool operator ==(Object other) =>
      other is SkillChoice && other.skillId == skillId;

  @override
  int get hashCode => skillId.hashCode;
}

/// The choices by conversation id, in memory only. A conversation without one
/// follows the skill of its latest user message.
class ComposerSkillOverrides extends Notifier<Map<int, SkillChoice>> {
  @override
  Map<int, SkillChoice> build() => const {};

  void choose(int conversationId, SkillChoice choice) =>
      state = {...state, conversationId: choice};

  /// [choose] only while the choice is still [expected] (what an accepted send
  /// started with): a choice made meanwhile wins.
  void chooseIfStill(
    int conversationId,
    SkillChoice? expected,
    SkillChoice choice,
  ) {
    if (state[conversationId] == expected) choose(conversationId, choice);
  }

  void remove(int conversationId) {
    if (!state.containsKey(conversationId)) return;
    state = {...state}..remove(conversationId);
  }

  void clear() => state = const {};
}

final composerSkillOverridesProvider =
    NotifierProvider<ComposerSkillOverrides, Map<int, SkillChoice>>(
      ComposerSkillOverrides.new,
    );

/// The skill a message takes: the [choice], else the skill of the [latest]
/// user message, of the same source; null = no skill. A skill switched off
/// ([AiSkill.showInSlash]) is none, like a deleted one.
AiSkill? activeSkill(
  SkillChoice? choice,
  SkillPart? latest,
  List<AiSkill> skills,
) {
  return skills.firstWhereOrNull(
    (s) =>
        s.showInSlash &&
        (choice != null
            ? s.id == choice.skillId
            : s.id == latest?.id && s.source == latest?.source),
  );
}

/// [activeSkill] of a conversation, once its reads are in.
final _skillForProvider = FutureProvider.autoDispose
    .family<AiSkill?, (int conversationId, SkillChoice? choice)>((
      ref,
      key,
    ) async {
      final (conversationId, choice) = key;
      if (choice == SkillChoice.none) return null;
      final skills = ref.watch(chatSkillsProvider.future);
      SkillPart? latest;
      if (choice == null) {
        latest = await ref.watch(
          latestUserSkillProvider((conversationId, null)).future,
        );
        if (latest == null) return null;
      }
      return activeSkill(choice, latest, await skills);
    }, retry: (_, _) => null);

/// [activeSkill] of a conversation as far as it is read, through [read]
/// (`ref.watch` or `ref.read`).
AsyncValue<AiSkill?> _skillNow(
  T Function<T>(ProviderListenable<T>) read,
  int conversationId,
  SkillChoice? choice,
) {
  if (choice == SkillChoice.none) return const AsyncData(null);
  SkillPart? latest;
  if (choice == null) {
    final last = read(latestUserSkillProvider((conversationId, null)));
    // An error first: a value kept from before it may be out of date.
    if (last.hasError) return AsyncError(last.error!, last.stackTrace!);
    if (!last.hasValue) return const AsyncLoading();
    latest = last.value;
    if (latest == null) return const AsyncData(null);
  }
  final skills = read(chatSkillsProvider);
  if (skills.hasError) return AsyncError(skills.error!, skills.stackTrace!);
  if (!skills.hasValue) return const AsyncLoading();
  return AsyncData(activeSkill(choice, latest, skills.requireValue));
}

/// [_skillForProvider] for a send: reads the latest message again and retries
/// a catalogue that failed before. Throws when a read fails, and once after a
/// failed one: the chip was empty, so the skill shows before it can go.
Future<AiSkill?> readSkillFor(
  Ref ref,
  int conversationId,
  SkillChoice? choice,
) async {
  final unseen = _skillNow(ref.read, conversationId, choice).hasError;
  if (ref.read(chatSkillsProvider).hasError) {
    // The sources too, or the next read gets the same error from them.
    ref
      ..invalidate(aiSkillsProvider)
      ..invalidate(storeSkillsProvider)
      ..invalidate(chatSkillsProvider);
  }
  ref.invalidate(latestUserSkillProvider((conversationId, null)));
  final provider = _skillForProvider((conversationId, choice));
  // Not `ref.listen`: it pauses while nothing listens to the session, and a
  // read invalidated meanwhile would then never end.
  final sub = ref.container.listen(provider.future, (_, _) {});
  try {
    final skill = await sub.read();
    if (unseen) throw StateError('the skill was not on screen');
    return skill;
  } finally {
    sub.close();
  }
}

/// The skill the chip and a skill note show: what a send takes.
/// Loading and error are not "no skill"; every read is keyed by the open
/// conversation, so it never holds the skill of another chat.
final composerSkillProvider = Provider.autoDispose<AsyncValue<AiSkill?>>((ref) {
  final id = ref.watch(chatSessionProvider.select((s) => s.conversationId));
  if (id == null) return const AsyncData(null);
  final choice = ref.watch(composerSkillOverridesProvider.select((m) => m[id]));
  return _skillNow(ref.watch, id, choice);
});
