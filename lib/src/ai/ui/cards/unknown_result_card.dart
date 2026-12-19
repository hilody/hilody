import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/conversation/ai_message.dart';
import '../../domain/conversation/parts.dart';
import '../../domain/loop/card_results.dart';
import '../../domain/tools/ai_tool.dart' show ToolRisk;
import '../../state/chat_providers.dart';
import '../../state/chat_session.dart';
import '../../state/chat_view/card_view.dart';
import '../source_tool_text.dart';
import 'card_texts.dart';
import 'sent_line.dart';

/// A call whose outcome is not known: Hilody closed, a store write failed, or
/// the tool timed out while it ran, and it is never run again by itself. Write
/// calls tell the user to check the queue or playlist before asking again;
/// source read calls drop that advice and show their stored [SentLine]
/// ("Có thể đã gửi …").
class UnknownResultCard extends ConsumerWidget {
  const UnknownResultCard({super.key, required this.message});

  final AiMessage message;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final call = callOf(message);
    final asked = CardRequest.of(call);
    final sent = message.parts.whereType<SentPart>().firstOrNull;
    final timedOut = message.parts.whereType<ToolResultPart>().any(
      (r) => r.content.whereType<TextPart>().any(
        (t) => t.text == writeTimedOutText,
      ),
    );
    final live = ref.watch(
      chatCardLiveProvider((
        conversationId: message.conversationId,
        seq: message.seq,
      )),
    );
    final liveSaveFailed =
        live &&
        ref.watch(
          chatSessionProvider.select(
            (s) =>
                s.conversationId == message.conversationId &&
                (identical(s.lastView, internalErrorView) || s.liveSaveFailed),
          ),
        );
    final interruptedLive =
        message.state == AiMessageState.running || liveSaveFailed;
    final toolRisk = ref.watch(
      aiToolRegistryProvider.select((r) => r.byName(asked.tool)?.risk),
    );
    final isWrite =
        !isSourceTool(asked.tool) &&
        (toolRisk == ToolRisk.write ||
            (toolRisk == null && confirmOf(message) != null));
    final why = timedOut
        ? l10n.aiChatCardUnknownTimedOut
        : interruptedLive
        ? l10n.aiChatCardUnknownInterrupted
        : isWrite
        ? l10n.aiChatCardUnknownClosed
        : l10n.aiChatCardUnknownReadClosed;
    final look = isWrite
        ? ' ${asked.isPlaylistTool ? l10n.aiChatCardLookPlaylist : l10n.aiChatCardLookQueue}'
        : '';
    final phrase = isSourceReadTool(asked.tool)
        ? sourceToolUnknownPhrase(l10n, call, sent)
        : actionPhrase(l10n, asked);
    final showSent = sent != null && asked.tool != 'list_sources';
    return KActionCard(
      icon: KIcons.help,
      emphasis: KActionCardEmphasis.caution,
      title: l10n.aiChatCardUnknownTitle(phrase),
      subtitle: '$why$look',
      body: showSent
          ? SentLine(sent: sent, call: call, inActionCard: true)
          : null,
    );
  }
}
