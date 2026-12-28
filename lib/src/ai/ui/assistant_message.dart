import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../media/domain/track_id.dart';
import '../../library/state/browse/song_list_providers.dart'
    show TrackRowLoader, trackRowLoaderProvider;
import '../domain/conversation/ai_message.dart';
import '../domain/conversation/parts.dart';
import '../domain/loop/driver_results.dart';
import '../domain/loop/loop_state.dart';
import '../state/chat_session.dart';
import '../state/chat_view/card_view.dart';
import '../state/chat_view/message_view.dart';
import '../state/live_text_provider.dart';
import 'assistant_blocks.dart';
import 'chat_markdown.dart';
import 'markdown/chat_markdown_model.dart';
import 'markdown/chat_markdown_plain.dart';
import 'markdown/chat_markdown_stream.dart';
import 'message_time.dart';
import 'track_row.dart';

final _log = Logger('ai.assistant_message');

/// One list row of a finished answer: a block, one item of a list block, or
/// (no [block]) what follows the text.
typedef AnswerPart = ({ChatBlock? block, int index, int? item});

/// The rows of a finished answer [text], top to bottom.
List<AnswerPart> answerParts(String text) {
  final blocks = parseBlocks(text);
  return [
    for (final (index, block) in blocks.indexed)
      if (block is ChatList)
        for (var i = 0; i < block.items.length; i++)
          (block: block, index: index, item: i)
      else
        (block: block, index: index, item: null),
    (block: null, index: blocks.length, item: null),
  ];
}

/// An answer of the assistant: text on the page (no bubble), then either the
/// three dots (while it streams) or "Đã dừng" (with [Thử lại] on the newest
/// turn) and the footer (time · model, copy).
///
/// Only a message that is streaming watches [liveTextProvider]; a finished one
/// is built from its stored text, so a delta rebuilds one message and nothing
/// else in the list. A finished one is drawn a [part] per row, so that the list
/// builds only what shows of a long answer.
class AssistantMessage extends ConsumerWidget {
  const AssistantMessage({
    super.key,
    required this.item,
    required this.hovered,
    this.part,
  });

  final ChatAssistantItem item;

  /// The message under the pointer, shared by the rows of one answer.
  final ValueNotifier<int?> hovered;

  /// Null draws the whole message (it is streaming).
  final AnswerPart? part;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final message = item.message;
    Widget hover(Widget child) =>
        MessageHoverScope(shared: hovered, id: message.id, child: child);
    final part = this.part;
    if (part != null) {
      final block = part.block;
      if (block == null) return hover(_tail(displayText(message)));
      return hover(
        Padding(
          // The gap between blocks; the items of one list have none.
          padding: EdgeInsets.only(
            top: part.index > 0 && (part.item ?? 0) == 0 ? KSpace.x2 : 0,
          ),
          child: Align(
            alignment: AlignmentDirectional.topStart,
            child: ChatBlockSlot(
              messageId: message.id,
              index: part.index,
              child: ChatBlockView(block, item: part.item),
            ),
          ),
        ),
      );
    }
    final streaming = message.state == AiMessageState.streaming;
    final stored = displayText(message);
    final String text;
    if (streaming) {
      text =
          ref.watch(liveTextProvider(message.id)) ?? message.liveText ?? stored;
    } else {
      text = stored;
    }
    final running =
        streaming &&
        ref.watch(chatSessionProvider.select((s) => s.turnState)) ==
            TurnState.streaming;
    return hover(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AssistantBlocks(
            text: text,
            streaming: streaming,
            messageId: message.id,
          ),
          if (running) const _Dots(),
          if (!streaming) _tail(text),
        ],
      ),
    );
  }

  /// "Đã dừng" and the footer of a finished answer.
  Widget _tail(String text) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (item.message.state == AiMessageState.stopped)
        _Stopped(message: item.message),
      _Footer(message: item.message, text: text, skillName: item.skillName),
    ],
  );
}

class _Dots extends StatelessWidget {
  const _Dots();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: KSpace.x1),
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: KStreamingDots(
        label: AppLocalizations.of(context).aiChatAnswering,
      ),
    ),
  );
}

/// "Đã dừng", with [Thử lại] while the answer is the newest turn row, no
/// error card under it offers that already and nothing runs.
class _Stopped extends ConsumerStatefulWidget {
  const _Stopped({required this.message});

  final AiMessage message;

  @override
  ConsumerState<_Stopped> createState() => _StoppedState();
}

class _StoppedState extends ConsumerState<_Stopped> {
  /// A retry is on its way: a second tap must not start another.
  bool _retrying = false;

  Future<void> _retry() async {
    if (_retrying) return;
    setState(() => _retrying = true);
    try {
      final result = await ref.read(chatSessionProvider.notifier).retry();
      if (result is DriverStarted) await result.done;
    } on Object catch (e, s) {
      _log.warning('retry failed: ${e.runtimeType}', e, s);
    } finally {
      if (mounted) setState(() => _retrying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    final style = theme.textTheme.bodySmall?.copyWith(color: color);
    final message = widget.message;
    final retry =
        !message.parts.any((p) => p is ErrorPart) &&
        ref.watch(
              chatTurnEdgesProvider(message.conversationId)
                  .select((e) => e.newestSeq),
            ) ==
            message.seq &&
        ref.watch(chatSessionProvider.select((s) => s.turnState)) ==
            TurnState.idle;
    return Padding(
      padding: const EdgeInsets.only(top: KSpace.x1),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Icon(KIcons.cancel, size: KIconSize.xs, color: color),
          const SizedBox(width: KSpace.x1),
          Text(l10n.aiChatStopped, style: style),
          if (retry) ...[
            ExcludeSemantics(child: Text(' · ', style: style)),
            TextButton(
              onPressed: _retrying ? null : () => unawaited(_retry()),
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 32),
                padding: const EdgeInsets.symmetric(horizontal: KSpace.x2),
                textStyle: theme.textTheme.labelLarge,
              ),
              child: Text(l10n.aiChatMessagesRetry),
            ),
          ],
        ],
      ),
    );
  }
}

class _Footer extends ConsumerWidget {
  const _Footer({required this.message, required this.text, this.skillName});

  final AiMessage message;
  final String text;
  final String? skillName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    final model = message.model;
    final known = ChatKnownTracks.of(context);
    // Read before the copy awaits: the footer may be gone by then.
    final loader = ref.read(trackRowLoaderProvider);
    final skill = skillName;
    Widget dot() => ExcludeSemantics(child: Text(' · ', style: style));
    Widget line(String text) =>
        Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: style);
    final time = MessageTime(
      at: message.createdAt,
      opensOnHover: skill == null,
    );
    final copy = MessageCopyButton(
      textBuilder: () => _plainText(loader, known),
    );
    final hasModel = model != null && model.isNotEmpty;
    if (skill == null) {
      return Row(
        children: [
          time,
          if (hasModel) ...[dot(), Flexible(child: line(model))],
          copy,
        ],
      );
    }
    // With a skill the parts go on to further lines instead of being cut. The
    // dot goes with the part before it, so that no line starts with one.
    Widget dotted(Widget part) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(child: part),
        dot(),
      ],
    );
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        dotted(time),
        if (hasModel) dotted(line(model)),
        Tooltip(
          message: AppLocalizations.of(context).aiChatSkillUsed(skill),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(KIcons.skillSlash, size: KIconSize.xs, color: style?.color),
              const SizedBox(width: KSpace.x1),
              Flexible(child: line(skill)),
            ],
          ),
        ),
        copy,
      ],
    );
  }
}

extension on _Footer {
  /// The answer as it reads on screen: song lines of this conversation become
  /// "title – artist", the rest of the markers are dropped.
  Future<String> _plainText(TrackRowLoader load, Set<int> known) async {
    final ids = <int>{
      for (final token in trackTokensOf(text))
        if (int.tryParse(token) case final id? when known.contains(id)) id,
    };
    final labels = <String, String>{};
    if (ids.isNotEmpty) {
      try {
        for (final info in await load([for (final id in ids) TrackId(id)])) {
          final artist = info.artist;
          labels['${info.id.value}'] = artist == null || artist.isEmpty
              ? info.title
              : '${info.title} – $artist';
        }
      } on Object catch (e, s) {
        // The songs are left out of the copy; the rest still copies.
        _log.warning('track lookup for copy failed', e, s);
      }
    }
    return plainAnswerText(text, trackLabel: (id) => labels[id]);
  }
}
