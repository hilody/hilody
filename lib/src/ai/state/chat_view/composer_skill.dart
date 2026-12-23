import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/conversation/parts.dart';
import '../../domain/skills/ai_skill.dart';
import '../ai_conversation_store_provider.dart';
import '../ai_skill_providers.dart';
import '../chat_session.dart';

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

/// The skill [choice] stands for in a conversation; null = no skill.
final _skillForProvider = FutureProvider.autoDispose
    .family<AiSkill?, (int conversationId, SkillChoice? choice)>((
      ref,
      key,
    ) async {
      final (conversationId, choice) = key;
      if (choice == SkillChoice.none) return null;
      final skills = ref.watch(aiSkillsProvider.future);
      var id = choice?.skillId;
      if (id == null) {
        final last = await ref.watch(
          latestUserSkillProvider((conversationId, null)).future,
        );
        if (last == null || last.source != SkillSource.user) return null;
        id = last.id;
      }
      return (await skills).firstWhereOrNull((s) => s.id == id);
    }, retry: (_, _) => null);

/// [_skillForProvider] for a send: reads the latest message again and retries
/// a catalogue that failed before. Throws when a read fails.
Future<AiSkill?> readSkillFor(
  Ref ref,
  int conversationId,
  SkillChoice? choice,
) async {
  if (ref.read(aiSkillsProvider).hasError) ref.invalidate(aiSkillsProvider);
  ref.invalidate(latestUserSkillProvider((conversationId, null)));
  final provider = _skillForProvider((conversationId, choice));
  // Not `ref.listen`: it pauses while nothing listens to the session, and a
  // read invalidated meanwhile would then never end.
  final sub = ref.container.listen(provider.future, (_, _) {});
  try {
    return await sub.read();
  } finally {
    sub.close();
  }
}

/// The skill the next message of the open conversation takes. Loading and
/// error are not "no skill", and while it loads after a chat switch `value` is
/// still the skill of the previous chat.
final activeSkillProvider = FutureProvider.autoDispose<AiSkill?>((ref) {
  final id = ref.watch(chatSessionProvider.select((s) => s.conversationId));
  if (id == null) return null;
  final choice = ref.watch(composerSkillOverridesProvider.select((m) => m[id]));
  return ref.watch(_skillForProvider((id, choice)).future);
}, retry: (_, _) => null);

/// The skill the chip, the button and a skill note show. Unlike
/// [activeSkillProvider] it holds nothing of another chat while it loads: every
/// read it makes is keyed by the open conversation.
final composerSkillProvider = Provider.autoDispose<AiSkill?>((ref) {
  final id = ref.watch(chatSessionProvider.select((s) => s.conversationId));
  if (id == null) return null;
  final choice = ref.watch(composerSkillOverridesProvider.select((m) => m[id]));
  var skillId = choice?.skillId;
  if (choice == null) {
    final last = ref.watch(latestUserSkillProvider((id, null))).value;
    if (last == null || last.source != SkillSource.user) return null;
    skillId = last.id;
  }
  if (skillId == null) return null;
  return ref
      .watch(aiSkillsProvider)
      .value
      ?.firstWhereOrNull((s) => s.id == skillId);
});
