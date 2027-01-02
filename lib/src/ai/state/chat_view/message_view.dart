import 'dart:convert';

import 'package:flutter/foundation.dart' show listEquals;

import '../../domain/conversation/ai_message.dart';
import '../../domain/conversation/parts.dart';
import '../../domain/loop/card_results.dart'
    show
        confirmOf,
        interruptedSkippedText,
        isInterruptedBarrier,
        isLimitToolRow,
        isTooLargeRow,
        resultTextOf;
import '../../domain/tools/tool_rows.dart';

/// One thing the message list draws, derived from the stored rows. Cards for
/// confirmations, results and errors are [ChatCardItem]s: a later part draws
/// them through the card slot.
sealed class ChatItem {
  const ChatItem(this.message);

  final AiMessage message;
}

/// A message of the user.
final class ChatUserItem extends ChatItem {
  const ChatUserItem(super.message);
}

/// The text of a model round (streaming, finished or stopped).
final class ChatAssistantItem extends ChatItem {
  const ChatAssistantItem(super.message, {this.skillName});

  /// The skill the turn's user message was sent with.
  final String? skillName;
}

/// A foldable tool card: a tool that runs, or a read that finished.
final class ChatToolItem extends ChatItem {
  const ChatToolItem(super.message);
}

/// A row the card slot draws (confirm, done, skipped, unknown, error).
final class ChatCardItem extends ChatItem {
  const ChatCardItem(super.message);
}

/// "From here on: plugin · model" divider. [model] is the model of the next
/// answer, null when none follows yet.
final class ChatSwitchItem extends ChatItem {
  const ChatSwitchItem(super.message, {required this.toName, this.model});

  final String toName;
  final String? model;
}

/// Why the newest turn shows a trailing recovery notice.
enum TurnNoticeKind {
  /// Hilody closed while the last/only tool ran and no later action was
  /// dropped (keeps the 25/11 cut-off body).
  interruptedByClose,

  /// Hilody closed while tools were running or waiting and remaining actions
  /// did not run (D1, D5, D6).
  interruptedByCloseWithDropped,

  /// A store write failed mid-batch or during recovery while Hilody stayed open.
  saveFailed,

  /// Saving a user Stop failed (no interrupted barrier); retry only saves the
  /// Stop and ends idle.
  stopSaveFailed,
}

/// Trailing notice after the last row of the newest turn when an interrupted
/// tool batch or an uncommitted Stop needs a user tap ([Thử lại]).
final class ChatTurnNoticeItem extends ChatItem {
  const ChatTurnNoticeItem(super.message, {required this.kind});

  final TurnNoticeKind kind;
}

/// What the sent bubble shows for [part]: its short [DataPart.display], else
/// the `{{name}}` marker when only the variable is known (lyrics, queue), else
/// null (chips, older rows): not drawn.
String? dataPartShown(DataPart part) =>
    part.display ?? (part.variable == null ? null : '{{${part.variable}}}');

/// Text of a sent message exactly as the bubble shows it: the [TextPart]s with
/// each filled variable as its value or marker, in order. Also what copy gives.
String messageText(AiMessage message) => message.parts
    .map(
      (p) => switch (p) {
        TextPart() => p.text,
        DataPart() => dataPartShown(p) ?? '',
        _ => '',
      },
    )
    .join();

/// Text to draw for [message] once it is not streaming: the stored
/// [TextPart]s, else the received [AiMessage.liveText] (a turn cut off by
/// closing keeps its partial answer there, not in a part).
String displayText(AiMessage message) {
  final stored = messageText(message);
  if (stored.isNotEmpty || message.state == AiMessageState.streaming) {
    return stored;
  }
  return message.liveText ?? '';
}

/// The tool rows belonging to the same assistant round as [target], or null
/// when [messages] has no preceding assistant row for [target].
List<AiMessage>? roundCardsOf(List<AiMessage> messages, AiMessage target) {
  var targetIndex = -1;
  for (var i = messages.length - 1; i >= 0; i--) {
    if (messages[i].seq == target.seq && messages[i].role == target.role) {
      targetIndex = i;
      break;
    }
  }
  if (targetIndex < 0) return null;

  var assistantIndex = -1;
  for (var i = targetIndex - 1; i >= 0; i--) {
    final role = messages[i].role;
    if (role == AiMessageRole.event) continue;
    if (role == AiMessageRole.assistant) {
      assistantIndex = i;
      break;
    }
    if (role == AiMessageRole.user) return null;
  }
  if (assistantIndex < 0) return null;

  final cards = <AiMessage>[];
  for (var i = assistantIndex + 1; i < messages.length; i++) {
    final m = messages[i];
    if (m.role == AiMessageRole.event) continue;
    if (m.role == AiMessageRole.assistant || m.role == AiMessageRole.user) {
      break;
    }
    if (m.role == AiMessageRole.tool) cards.add(m);
  }
  return cards;
}

/// Whether [roundCards] contains a tool row that started and lost its outcome
/// (`unknown` or `error` without a result, or left `running`).
bool hasInterruptedCallInRound(List<AiMessage> roundCards) => roundCards.any(
  (c) =>
      c.state == AiMessageState.running ||
      ((c.state == AiMessageState.unknown || c.state == AiMessageState.error) &&
          resultTextOf(c) == null),
);

/// Derives the trailing recovery notice for the newest turn of [messages], or
/// null when none applies.
///
/// Only a newest non-flattened tool round (a complete assistant row still
/// holding [ToolCallPart]s with no later assistant row) can produce a notice.
/// Limit, too-large, and plugin-removed turns keep their own cards.
TurnNoticeKind? turnNoticeOf(
  List<AiMessage> messages, {
  bool runningTools = false,
  bool streaming = false,
  bool saveFailed = false,
  bool hasStopDebt = false,
  bool recoveryPending = false,
  bool liveSaveFailed = false,
}) {
  if (messages.isEmpty || runningTools || streaming) return null;

  var start = 0;
  for (var i = messages.length - 1; i >= 0; i--) {
    if (messages[i].role == AiMessageRole.user) {
      start = i + 1;
      break;
    }
  }
  final turnRows = <AiMessage>[
    for (var i = start; i < messages.length; i++)
      if (messages[i].role != AiMessageRole.event) messages[i],
  ];
  if (turnRows.isEmpty) return null;

  if (turnRows.any((r) => isLimitToolRow(r) || isTooLargeRow(r))) {
    return null;
  }

  AiMessage? lastAssistant;
  for (var i = turnRows.length - 1; i >= 0; i--) {
    if (turnRows[i].role == AiMessageRole.assistant) {
      lastAssistant = turnRows[i];
      break;
    }
  }
  if (lastAssistant == null) return null;
  if (lastAssistant.state != AiMessageState.complete) return null;
  if (!lastAssistant.parts.any((p) => p is ToolCallPart)) return null;

  final roundCards = <AiMessage>[
    for (final r in turnRows)
      if (r.role == AiMessageRole.tool && r.seq > lastAssistant.seq) r,
  ];
  if (roundCards.isEmpty) return null;

  final hasBarrier = roundCards.any(
    (c) => isInterruptedBarrier(c) || c.state == AiMessageState.running,
  );
  if (hasBarrier) {
    if (saveFailed || liveSaveFailed) return TurnNoticeKind.saveFailed;
    final hasDropped = roundCards.any(
      (c) =>
          (c.state == AiMessageState.skipped &&
              (confirmOf(c)?.reason == 'interrupted' ||
                  resultTextOf(c) == interruptedSkippedText)) ||
          c.state == AiMessageState.allowed ||
          c.state == AiMessageState.pending,
    );
    return hasDropped
        ? TurnNoticeKind.interruptedByCloseWithDropped
        : TurnNoticeKind.interruptedByClose;
  }

  if (hasStopDebt && saveFailed) return TurnNoticeKind.stopSaveFailed;

  final hasOpen = roundCards.any(
    (c) =>
        c.state == AiMessageState.allowed || c.state == AiMessageState.pending,
  );
  if (saveFailed && (recoveryPending || hasOpen)) {
    return TurnNoticeKind.saveFailed;
  }
  return null;
}

/// Rows to draw for [messages] (oldest first).
///
/// When [deriveNotice] is true (default), derives any trailing
/// [ChatTurnNoticeItem] from the stored rows via [turnNoticeOf]. Callers with
/// live session state pass [turnNotice] with [deriveNotice] set to false.
List<ChatItem> chatItemsOf(
  List<AiMessage> messages, {
  TurnNoticeKind? turnNotice,
  bool deriveNotice = true,
  String? leadingSkillName,
}) {
  final items = <ChatItem>[];
  // Rows above the first user message belong to a turn that started before
  // the loaded window.
  var skillName = leadingSkillName;
  for (var i = 0; i < messages.length; i++) {
    final m = messages[i];
    switch (m.role) {
      case AiMessageRole.user:
        skillName = skillOf(m.parts)?.name;
        items.add(ChatUserItem(m));
      case AiMessageRole.assistant:
        final live = m.state == AiMessageState.streaming;
        // A failed round, or one cut short with a reason (a timeout, a plugin
        // update, the app closing): both end with a card. A plain stop does
        // not (its "Đã dừng" is part of the answer).
        final failed =
            m.state == AiMessageState.error ||
            (m.state == AiMessageState.stopped &&
                m.parts.any((p) => p is ErrorPart));
        final hasText = displayText(m).trim().isNotEmpty;
        // A plain stopped answer a newer one of its turn has replaced ("Thử
        // lại"): not drawn, still stored.
        final replaced =
            m.state == AiMessageState.stopped &&
            !failed &&
            _answeredAgain(messages, i, hasText: hasText);
        // A round that only called tools has no text to draw.
        if (!replaced &&
            (live || m.state == AiMessageState.stopped || hasText)) {
          items.add(ChatAssistantItem(m, skillName: skillName));
        }
        if (failed) items.add(ChatCardItem(m));
      case AiMessageRole.tool:
        // A flattened search leaves only its sources: read, never drawn.
        if (m.parts.isNotEmpty && m.parts.every((p) => p is WebSourcesPart)) {
          continue;
        }
        items.add(_isToolCard(m) ? ChatToolItem(m) : ChatCardItem(m));
      case AiMessageRole.event:
        final event = m.parts.whereType<EventPart>().firstOrNull;
        if (event == null) continue;
        items.add(
          ChatSwitchItem(
            m,
            toName: event.toName,
            model: _nextModel(messages, i),
          ),
        );
    }
  }
  final notice = deriveNotice ? turnNoticeOf(messages) : turnNotice;
  if (notice != null && messages.isNotEmpty) {
    items.add(ChatTurnNoticeItem(messages.last, kind: notice));
  }
  return items;
}

/// Whether a newer answer replaces the stopped one at [from], looking up to the
/// next user message. Cut text goes only for new text or a round still on its
/// way: a retry that called a tool and then failed brought none. A stop before
/// any text ([hasText] false) goes for whatever came after it.
bool _answeredAgain(
  List<AiMessage> messages,
  int from, {
  required bool hasText,
}) {
  AiMessage? last;
  for (final m in messages.skip(from + 1)) {
    if (m.role == AiMessageRole.user) break;
    if (m.role != AiMessageRole.assistant) continue;
    if (!hasText || displayText(m).trim().isNotEmpty) return true;
    last = m;
  }
  return last?.state == AiMessageState.streaming ||
      last?.state == AiMessageState.complete;
}

String? _nextModel(List<AiMessage> messages, int from) {
  for (var j = from + 1; j < messages.length; j++) {
    final m = messages[j];
    if (m.role == AiMessageRole.assistant && m.model != null) return m.model;
  }
  return null;
}

bool _isToolCard(AiMessage m) {
  if (m.state == AiMessageState.running) return true;
  // A call that failed stays a tool card (its error text is the result); the
  // call that hit the item limit is the limit card.
  if (m.state == AiMessageState.error) {
    return !isLimitToolRow(m);
  }
  if (m.state != AiMessageState.done) return false;
  return !m.parts.any((p) => p is ConfirmPart || p is DonePart);
}

final _rowId = RegExp(r'^(\d{1,18})\|');

/// The ids one message made known, kept with the parts they were read from.
typedef KnownIdsEntry = ({List<AiPart> parts, Set<int> ids});

/// Track ids this conversation has seen: song rows of tool results, songs a
/// write tool changed, songs the user attached, songs the app itself sent
/// through a variable or chip value, the message's skill included. `[[t:ID]]`
/// in an answer is a track row only for one of these; the model cannot make up
/// a song row.
///
/// Only the loaded messages are read: an id seen on an older page that is not
/// loaded yet shows as plain text until the page is. With a [cache] (message
/// id to its entry) a message whose parts did not change is not decoded again.
Set<int> knownTrackIds(
  Iterable<AiMessage> messages, {
  Map<int, KnownIdsEntry>? cache,
}) {
  final ids = <int>{};
  for (final m in messages) {
    final cached = cache?[m.id];
    if (cached != null &&
        (identical(cached.parts, m.parts) ||
            listEquals(cached.parts, m.parts))) {
      ids.addAll(cached.ids);
      continue;
    }
    final own = _idsOfMessage(m);
    cache?[m.id] = (parts: m.parts, ids: own);
    ids.addAll(own);
  }
  return ids;
}

Set<int> _idsOfMessage(AiMessage m) {
  final ids = <int>{};
  for (final p in m.parts) {
    switch (p) {
      case ToolResultPart()
          when songRowIdColumn.containsKey(p.name) && !p.isError:
        for (final c in p.content.whereType<TextPart>()) {
          ids.addAll(_idsOfResult(c.text, songRowIdColumn[p.name]!));
        }
      case DonePart():
        ids
          ..addAll(p.added.map((t) => t.trackId))
          ..addAll(p.removed.map((t) => t.trackId));
      case ChipPart():
        ids.addAll(p.tracks.map((t) => t.trackId));
      case DataPart():
        ids.addAll(_idsOfData(p));
      case SkillPart():
        // Songs a variable of the skill sent.
        for (final d in p.content.whereType<DataPart>()) {
          ids.addAll(_idsOfData(d));
        }
      default:
    }
  }
  return ids;
}

final _queueRowId = RegExp(r'^\d{1,18}\|(\d{1,18})\|');
final _rowsHeader = RegExp(r'^rows: ');

/// Song ids in a data part the app attached (a variable or chip value), read
/// with the layout the app writes it in. Sources whose value is free text
/// (`track` holds a title, artist or album; `lyrics`; `input`) give none.
Iterable<int> _idsOfData(DataPart p) sync* {
  final lines = p.text.split('\n');
  switch (p.source) {
    case DataSource.nowPlaying:
      // First line is the song row; the second is player state.
      final match = lines.isEmpty ? null : _rowId.firstMatch(lines.first);
      if (match != null) yield int.parse(match[1]!);
    case DataSource.queue:
      // `rows: entryId|trackId|…` header, then metadata lines, then rows.
      for (final l in lines.skipWhile((l) => !_rowsHeader.hasMatch(l))) {
        final match = _queueRowId.firstMatch(l);
        if (match != null) yield int.parse(match[1]!);
      }
    case DataSource.album ||
        DataSource.artist ||
        DataSource.genre ||
        DataSource.language ||
        DataSource.playlist:
      // `rows: id|title|…` header, then `id|…` rows.
      for (final l in lines.skipWhile((l) => !_rowsHeader.hasMatch(l))) {
        final match = _rowId.firstMatch(l);
        if (match != null) yield int.parse(match[1]!);
      }
    case DataSource.lyrics || DataSource.track || DataSource.input:
      break;
  }
}

/// Song ids of one tool result: the id column of each `items` row and of
/// `track` (see [songRowIdColumn]), and a top-level `trackId`.
Iterable<int> _idsOfResult(String text, int idColumn) sync* {
  final Object? json;
  try {
    json = jsonDecode(text);
  } on FormatException {
    return;
  }
  if (json is! Map) return;
  final rows = <Object?>[
    ...?(json['items'] is List ? json['items'] as List : null),
    json['track'],
  ];
  for (final r in rows) {
    final id = r is String ? trackIdOfRow(r, idColumn) : null;
    if (id != null) yield id;
  }
  final trackId = json['trackId'];
  if (trackId is int) yield trackId;
}
