import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/conversation/ai_message.dart';
import '../../domain/conversation/parts.dart';
import '../../domain/loop/card_results.dart';
import '../../state/chat_session.dart';
import '../../state/chat_view/card_view.dart';
import 'card_texts.dart';

/// A write whose outcome is not known: Hilody closed, a store write failed, or
/// the tool timed out while it ran, and it is never run again by itself. The
/// card says to check the queue or playlist before asking again; it has no
/// button.
class UnknownResultCard extends ConsumerWidget {
  const UnknownResultCard({super.key, required this.message});

  final AiMessage message;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final asked = CardRequest.of(callOf(message));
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
    final why = timedOut
        ? l10n.aiChatCardUnknownTimedOut
        : interruptedLive
        ? l10n.aiChatCardUnknownInterrupted
        : l10n.aiChatCardUnknownClosed;
    final look = asked.isWriteTool
        ? ' ${asked.isPlaylistTool ? l10n.aiChatCardLookPlaylist : l10n.aiChatCardLookQueue}'
        : '';
    return KActionCard(
      icon: KIcons.help,
      emphasis: KActionCardEmphasis.caution,
      title: l10n.aiChatCardUnknownTitle(actionPhrase(l10n, asked)),
      subtitle: '$why$look',
    );
  }
}
