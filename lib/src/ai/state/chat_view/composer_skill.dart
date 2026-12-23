import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/conversation/parts.dart';
import '../ai_conversation_store_provider.dart';

/// The skill of the latest user message of a conversation (of those below
/// `beforeSeq` when given). Reloads when the store reports a change.
final latestUserSkillProvider = FutureProvider.autoDispose
    .family<SkillPart?, (int conversationId, int? beforeSeq)>((ref, key) {
      final store = ref.watch(aiConversationStoreProvider);
      final sub = store.changes.listen((_) => ref.invalidateSelf());
      ref.onDispose(() => unawaited(sub.cancel()));
      return store.latestUserSkill(key.$1, beforeSeq: key.$2);
    }, retry: (_, _) => null);
